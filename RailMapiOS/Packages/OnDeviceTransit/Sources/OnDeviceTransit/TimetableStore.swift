//
//  TimetableStore.swift
//  OnDeviceTransit
//

import CryptoKit
import Foundation
import LocomoSwiftGTFS

/// Downloads timetables, and keeps them on disk and in memory.
///
/// The file of the operator is read once, and the timetable saved in a form
/// that opens at once.
///
/// A timetable is checked once a day, over Wi-Fi. After a week without it, the
/// timetable is outdated, and worth some mobile data. The one on disk answers
/// meanwhile, and for as long as the new one cannot be downloaded or read.
public actor TimetableStore {
    /// Downloads a file, and gives where it is.
    public typealias Download = @Sendable (URLRequest) async throws -> (URL, URLResponse)

    public enum StoreError: Error, Equatable {
        case downloadFailed(status: Int)
        /// The file was read, and holds no train.
        case emptyTimetable
    }

    private let folder: URL
    private let download: Download
    private let now: @Sendable () -> Date
    private static let checkInterval: TimeInterval = 86_400
    /// Operators change some trains every day, and publish them weeks ahead.
    private static let outdatedInterval: TimeInterval = 7 * 86_400

    private var loaded: [URL: Timetable] = [:]
    /// The file being read. One at a time: each takes a lot of memory.
    private var reading: Task<Void, Never>?
    private var loading: [URL: Task<Timetable, any Error>] = [:]
    private var refreshing: [URL: Task<Void, Never>] = [:]
    private var nextAttempt: [URL: Date] = [:]

    public init(
        folder: URL = .cachesDirectory.appending(path: "Timetables", directoryHint: .isDirectory),
        now: @escaping @Sendable () -> Date = { Date() },
        download: @escaping Download = { try await URLSession.shared.download(for: $0) }
    ) {
        self.folder = folder
        self.now = now
        self.download = download
    }

    /// The timetable of a network, downloaded the first time.
    public func timetable(for source: TimetableSource) async throws -> Timetable {
        if let timetable = loaded[source.url] {
            refreshIfNeeded(source)
            return timetable
        }
        if let task = loading[source.url] { return try await task.value }

        let task = Task {
            if let timetable = try? await self.open(source) { return timetable }
            return try await self.fetch(source, knownVersion: nil)!
        }
        loading[source.url] = task
        defer { loading[source.url] = nil }
        let timetable = try await task.value
        loaded[source.url] = timetable
        refreshIfNeeded(source)
        return timetable
    }

    /// Frees the memory. Files stay on disk, and are read again when needed.
    public func freeMemory() {
        loaded.removeAll()
    }

    /// Waits for the refreshes under way. For tests.
    func waitForRefreshes() async {
        for task in refreshing.values { await task.value }
    }

    // MARK: - Refresh

    /// What the server said about the file on disk.
    private struct Version: Codable {
        var etag: String?
        var lastModified: String?
        var checkedAt: Date
    }

    private func refreshIfNeeded(_ source: TimetableSource) {
        let version = version(of: source)
        let age = version.map { now().timeIntervalSince($0.checkedAt) } ?? .infinity
        let mayTry = nextAttempt[source.url].map { now() >= $0 } ?? true
        guard age >= Self.checkInterval, mayTry, refreshing[source.url] == nil else { return }

        // After a failure, wait an hour rather than trying at each search.
        nextAttempt[source.url] = now().addingTimeInterval(3600)
        refreshing[source.url] = Task {
            do {
                let timetable = try await self.fetch(source, knownVersion: version, onlyOverWiFi: age < Self.outdatedInterval)
                if let timetable, self.loaded[source.url] != nil { self.loaded[source.url] = timetable }
            } catch let error as URLError where error.networkUnavailableReason != nil {
                // Nothing was sent. Wi-Fi may be back soon.
                self.nextAttempt[source.url] = self.now().addingTimeInterval(300)
            } catch {}
            self.refreshing[source.url] = nil
        }
    }

    /// Downloads a timetable. Nil if the one on disk is still the latest.
    ///
    /// The file on disk is only replaced by one that could be read.
    private func fetch(_ source: TimetableSource, knownVersion: Version?, onlyOverWiFi: Bool = false) async throws -> Timetable? {
        var request = URLRequest(url: source.url, cachePolicy: .reloadIgnoringLocalCacheData)
        // Neither mobile data, nor the hotspot of a phone, nor Low Data Mode.
        // iOS does not call all mobile data expensive: it depends on the plan.
        request.allowsCellularAccess = !onlyOverWiFi
        request.allowsExpensiveNetworkAccess = !onlyOverWiFi
        request.allowsConstrainedNetworkAccess = !onlyOverWiFi
        request.setValue(knownVersion?.etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(knownVersion?.lastModified, forHTTPHeaderField: "If-Modified-Since")

        let (temporary, response) = try await download(request)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0

        if status == 304, var version = knownVersion {
            version.checkedAt = now()
            try save(version, of: source)
            return nil
        }
        guard status == 200 else { throw StoreError.downloadFailed(status: status) }

        let schedule = try await read(temporary)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = file(of: source)
        if FileManager.default.fileExists(atPath: file.path) {
            _ = try FileManager.default.replaceItemAt(file, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: file)
        }
        save(schedule, of: source)
        try save(
            Version(
                etag: http?.value(forHTTPHeaderField: "ETag"),
                lastModified: http?.value(forHTTPHeaderField: "Last-Modified"),
                checkedAt: now()
            ),
            of: source
        )
        return Timetable(schedule, stationTimeZone: source.stationTimeZone)
    }

    /// Opens the timetable on disk.
    private func open(_ source: TimetableSource) async throws -> Timetable {
        let saved = scheduleFile(of: source)
        if let schedule = try? Schedule(contentsOf: saved) {
            return Timetable(schedule, stationTimeZone: source.stationTimeZone)
        }
        // Saved by another version of the app: start from the file of the operator.
        let schedule = try await read(file(of: source))
        save(schedule, of: source)
        return Timetable(schedule, stationTimeZone: source.stationTimeZone)
    }

    /// Reads the file of an operator.
    private func read(_ file: URL) async throws -> Schedule {
        let previous = reading
        let task = Task {
            await previous?.value
            let feed = try await Feed(contentsOfURL: file)
            guard !feed.trips.trips.isEmpty, !feed.stopTimes.stopTimes.isEmpty else { throw StoreError.emptyTimetable }
            return Schedule(feed)
        }
        reading = Task { _ = try? await task.value }
        return try await task.value
    }

    // MARK: - Files

    private func file(of source: TimetableSource) -> URL {
        let name = SHA256.hash(data: Data(source.url.absoluteString.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: name + ".zip")
    }

    private func scheduleFile(of source: TimetableSource) -> URL {
        file(of: source).deletingPathExtension().appendingPathExtension("timetable")
    }

    private func versionFile(of source: TimetableSource) -> URL {
        file(of: source).deletingPathExtension().appendingPathExtension("json")
    }

    private func version(of source: TimetableSource) -> Version? {
        guard let data = try? Data(contentsOf: versionFile(of: source)) else { return nil }
        return try? JSONDecoder().decode(Version.self, from: data)
    }

    /// Without it, the file of the operator is read again.
    private func save(_ schedule: Schedule, of source: TimetableSource) {
        let url = scheduleFile(of: source)
        // Never leave the one of an older file.
        try? FileManager.default.removeItem(at: url)
        try? schedule.write(to: url)
    }

    private func save(_ version: Version, of source: TimetableSource) throws {
        try JSONEncoder().encode(version).write(to: versionFile(of: source), options: .atomic)
    }
}
