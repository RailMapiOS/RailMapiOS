//
//  RefundFlowView.swift
//  RailMapiOS
//
//  Refund-claim WebView with a paged carousel of copyable info chips.
//  Layout:
//    ┌──────────────────────────────────┐
//    │ Toolbar: Close · OperatorName    │
//    ├──────────────────────────────────┤
//    │ Chips carousel (paged TabView)   │  ← top, ~110pt tall
//    │ • • ●  4/6                       │
//    ├──────────────────────────────────┤
//    │                                  │
//    │ WKWebView (operator claim form)  │  ← fills the rest
//    │                                  │
//    └──────────────────────────────────┘
//

import ComposableArchitecture
import SwiftUI
import WebKit

struct RefundFlowView: View {
    @Bindable var store: StoreOf<RefundFlowFeature>

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.requiresLogin {
                    loginHint
                }
                chipsCarousel
                Divider()
                if store.pageProblem == .refused {
                    refusedHint
                }
                webView
            }
            .navigationTitle(Text(verbatim: store.operatorName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { store.send(.dismissTapped) }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { store.send(.openInSafariTapped) } label: {
                        Label("Open in Safari", systemImage: "safari")
                    }
                }
            }
            .alert("Did you send your claim?", isPresented: $store.isAskingIfSent) {
                Button("Yes") { store.send(.sentAnswered(true)) }
                Button("Not yet") { store.send(.sentAnswered(false)) }
                Button("Back to the form", role: .cancel) {}
            } message: {
                Text("RailMap will list it as claimed, so that you do not claim twice.")
            }
            .bookingReferenceAlert(isPresented: $store.isEditingBookingReference, text: $store.bookingReferenceDraft) {
                store.send(.bookingReferenceSaved)
            }
        }
    }

    // MARK: - Login hint banner

    private var loginHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "person.badge.key.fill")
                .foregroundStyle(.orange)
            Text("Sign in to your operator account first — your session will persist for next time.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1))
    }

    // MARK: - Error page

    private var refusedHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("The site answered with an error.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Open in Safari") { store.send(.openInSafariTapped) }
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.1))
    }

    // MARK: - Chips carousel

    private var chipsCarousel: some View {
        VStack(spacing: 6) {
            TabView(selection: $store.selectedChipIndex) {
                ForEach(Array(chips.enumerated()), id: \.offset) { idx, chip in
                    chipCard(chip)
                        .tag(idx)
                        .padding(.horizontal, 16)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 86)

            // Page indicator + step counter (tighter than the default dots)
            HStack(spacing: 4) {
                ForEach(0..<chips.count, id: \.self) { i in
                    Circle()
                        .fill(i == store.selectedChipIndex ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 6, height: 6)
                }
                Spacer(minLength: 8)
                Text("\(store.selectedChipIndex + 1) / \(chips.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .background(.regularMaterial)
    }

    private func chipCard(_ chip: ChipDescriptor) -> some View {
        Button {
            // No reference yet: there is nothing to copy, ask for it.
            if chip.id == .bookingReference, store.bookingReference == nil {
                store.send(.bookingReferenceTapped)
                return
            }
            UIPasteboard.general.string = chip.value
            store.send(.chipTapped(chip.id, value: chip.value))
        } label: {
            HStack(spacing: 12) {
                Image(systemName: chip.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(chip.color)
                    .frame(width: 32, height: 32)
                    .background(chip.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text(chip.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(verbatim: chip.value)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                Spacer(minLength: 8)

                Image(systemName: store.lastCopiedChipID == chip.id ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.system(size: 18))
                    .foregroundStyle(store.lastCopiedChipID == chip.id ? .green : .secondary)
                    .symbolEffect(.bounce, value: store.lastCopiedChipID == chip.id)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    // MARK: - WebView

    private var webView: some View {
        WebViewContainer(
            url: store.claimURL,
            loadCount: store.loadCount,
            onLoaded: { store.send(.pageLoaded) },
            onFailed: { store.send(.pageFailed($0)) }
        )
        .ignoresSafeArea(edges: .bottom)
        .overlay {
            if store.pageProblem == .notLoaded {
                ContentUnavailableView {
                    Label("The form did not load", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("Check your connection, or open the form in Safari.")
                } actions: {
                    Button("Open in Safari") { store.send(.openInSafariTapped) }
                        .buttonStyle(.borderedProminent)
                    Button("Try again") { store.send(.retryTapped) }
                }
                .background(.background)
            }
        }
    }

    // MARK: - Chip data

    private struct ChipDescriptor: Identifiable {
        let id: RefundFlowFeature.ChipID
        let label: LocalizedStringResource
        let value: String
        let icon: String
        let color: Color
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .long
        f.timeStyle = .short
        return f
    }()

    private var chips: [ChipDescriptor] {
        [
            ChipDescriptor(
                id: .bookingReference,
                label: "Booking reference",
                value: store.bookingReference ?? String(localized: "Tap to add"),
                icon: "ticket.fill",
                color: .pink
            ),
            ChipDescriptor(
                id: .trainNumber,
                label: "Train number",
                value: store.trainNumber,
                icon: "number",
                color: .indigo
            ),
            ChipDescriptor(
                id: .journeyDate,
                label: "Date",
                value: Self.dateFormatter.string(from: store.journeyDate),
                icon: "calendar",
                color: .orange
            ),
            ChipDescriptor(
                id: .departure,
                label: "Departure",
                value: store.departureLabel,
                icon: "tram.tunnel.fill",
                color: .blue
            ),
            ChipDescriptor(
                id: .arrival,
                label: "Arrival",
                value: store.arrivalLabel,
                icon: "mappin.and.ellipse",
                color: .green
            ),
            ChipDescriptor(
                id: .delayMinutes,
                label: "Delay",
                value: "\(store.delayMinutes) min",
                icon: "clock.badge.exclamationmark.fill",
                color: .red
            ),
        ]
    }
}

// MARK: - WKWebView UIViewRepresentable

private struct WebViewContainer: UIViewRepresentable {
    typealias UIViewType = WKWebView

    let url: URL
    let loadCount: Int
    let onLoaded: () -> Void
    let onFailed: (RefundFlowFeature.PageProblem) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: UIViewRepresentableContext<WebViewContainer>) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()  // persists cookies across launches
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: UIViewRepresentableContext<WebViewContainer>) {
        // Future: inject JS bridge here to sync chip carousel with focused field.
        guard context.coordinator.container.loadCount != loadCount else { return }
        context.coordinator.container = self
        uiView.load(URLRequest(url: url))
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var container: WebViewContainer

        init(_ container: WebViewContainer) { self.container = container }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            container.onLoaded()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            report(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            report(error)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
        ) {
            if navigationResponse.isForMainFrame,
               let status = (navigationResponse.response as? HTTPURLResponse)?.statusCode, status >= 400 {
                container.onFailed(.refused)
            }
            decisionHandler(.allow)
        }

        /// A link meant for a new tab does nothing in a web view: open it here.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            webView.load(navigationAction.request)
            return nil
        }

        /// Leaving a page before it has loaded is not a failure.
        private func report(_ error: any Error) {
            let error = error as NSError
            let isInterrupted = error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
                || error.domain == "WebKitErrorDomain" && error.code == 102
            if !isInterrupted { container.onFailed(.notLoaded) }
        }
    }
}
