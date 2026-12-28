//
//  ScheduleFile.swift
//  OnDeviceTransit
//

import Foundation

/// Saves a schedule, to read the file of the operator only once.
///
/// Reading that file creates millions of short texts. They do not stay, but
/// the holes they leave count as memory of the app. The arrays of a schedule
/// are copied from the disk in one piece each.
extension Schedule {
    enum FileError: Error {
        /// Written by another version of the app, or damaged.
        case unreadable
    }

    /// To change with the fields below, or what they mean, or when LocomoSwift
    /// reads a feed better: files already on phones are then made again.
    static let version: Int32 = 4

    func write(to url: URL) throws {
        var data = Data()
        func add<Value: BitwiseCopyable>(_ values: [Value]) {
            withUnsafeBytes(of: Int64(values.count)) { data.append(contentsOf: $0) }
            values.withUnsafeBytes { data.append(contentsOf: $0) }
        }
        func add(_ texts: PackedStrings) {
            add(texts.bytes)
            add(texts.starts)
        }
        add([Self.version])
        add(Array(timeZoneID.utf8))
        add(stopIDs); add(stopNames); add(stopTimeZoneIDs); add(stopPlatforms)
        add(stopPositions); add(stopParents); add(stopsByID)
        add(tripIDs); add(tripNumbers)
        add(tripServices); add(tripsByID); add(tripsByNumber)
        add(visits); add(firstVisits); add(visitsByStop); add(firstVisitsByStop)
        add(days); add(firstDays)
        add(tripShapes); add(shapePositions); add(firstShapePoints)
        try data.write(to: url, options: .atomic)
    }

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        var position = 0
        func bytes(_ count: Int) throws -> Range<Int> {
            guard count >= 0, count <= data.count - position else { throw FileError.unreadable }
            defer { position += count }
            return position..<position + count
        }
        func read<Value: BitwiseCopyable>() throws -> [Value] {
            let header = try bytes(8)
            let count = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: header.lowerBound, as: Int64.self)) }
            guard (0...data.count).contains(count) else { throw FileError.unreadable }
            let range = try bytes(count * MemoryLayout<Value>.stride)
            return [Value](unsafeUninitializedCapacity: count) { buffer, initialized in
                data.withUnsafeBytes { UnsafeMutableRawBufferPointer(buffer).copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[range])) }
                initialized = count
            }
        }
        func readTexts() throws -> PackedStrings { PackedStrings(bytes: try read(), starts: try read()) }

        guard try read() == [Self.version] else { throw FileError.unreadable }
        timeZoneID = String(decoding: try read() as [UInt8], as: UTF8.self)
        stopIDs = try readTexts(); stopNames = try readTexts(); stopTimeZoneIDs = try readTexts()
        stopPlatforms = try readTexts()
        stopPositions = try read(); stopParents = try read(); stopsByID = try read()
        tripIDs = try readTexts(); tripNumbers = try readTexts()
        tripServices = try read(); tripsByID = try read(); tripsByNumber = try read()
        visits = try read(); firstVisits = try read(); visitsByStop = try read(); firstVisitsByStop = try read()
        days = try read(); firstDays = try read()
        tripShapes = try read(); shapePositions = try read(); firstShapePoints = try read()
        guard position == data.count, isValid else { throw FileError.unreadable }
    }

    /// Whether every number is a position that exists. A damaged file must be
    /// read again from the start, not crash the app at each launch.
    private var isValid: Bool {
        func areStarts(_ starts: [Int32], of count: Int, groups: Int) -> Bool {
            starts.count == groups + 1 && starts.first == 0 && starts.last == Int32(count)
                && zip(starts, starts.dropFirst()).allSatisfy { $0 <= $1 }
        }
        func arePositions(_ values: [Int32], in count: Int, from first: Int32 = 0) -> Bool {
            values.allSatisfy { $0 >= first && $0 < Int32(count) }
        }
        let services = firstDays.count - 1, shapes = firstShapePoints.count - 1
        return [stopIDs, stopNames, stopTimeZoneIDs, stopPlatforms].allSatisfy { areStarts($0.starts, of: $0.bytes.count, groups: stopCount) }
            && [tripIDs, tripNumbers].allSatisfy { areStarts($0.starts, of: $0.bytes.count, groups: tripCount) }
            && stopPositions.count == 2 * stopCount
            && stopParents.count == stopCount && arePositions(stopParents, in: stopCount, from: -1)
            && stopsByID.count == stopCount && arePositions(stopsByID, in: stopCount)
            && tripServices.count == tripCount && arePositions(tripServices, in: services)
            && tripsByID.count == tripCount && arePositions(tripsByID, in: tripCount)
            && arePositions(tripsByNumber, in: tripCount)
            && visits.allSatisfy { $0.stopNumber >= 0 && $0.stopNumber < Int32(stopCount) }
            && areStarts(firstVisits, of: visits.count, groups: tripCount)
            && visitsByStop.count == visits.count && arePositions(visitsByStop, in: visits.count)
            && areStarts(firstVisitsByStop, of: visits.count, groups: stopCount)
            && areStarts(firstDays, of: days.count, groups: services)
            && tripShapes.count == tripCount && arePositions(tripShapes, in: shapes, from: -1)
            && shapePositions.count.isMultiple(of: 2) && areStarts(firstShapePoints, of: shapePositions.count / 2, groups: shapes)
    }
}
