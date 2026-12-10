import SwiftUI
import UIKit
import WebKit

struct BrowserView: View {
    @EnvironmentObject private var store: PaneStore
    @ObservedObject var web: WebController

    @State private var address = ""
    @FocusState private var editing: Bool
    @State private var showSettings = false
    @State private var shareURL: IdentifiedURL?
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if web.hasPage {
                    WebViewHost(webView: web.webView)
                        .id(web.generation)
                } else {
                    StartScreen(open: { web.open($0) }, edit: startEditing)
                }
                if let host = web.blockedHost {
                    BlockedScreen(host: host) { web.goBack() }
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.2), value: web.blockedHost)

            bottomBar
        }
        .pageBackground()
        .alert(item: $web.leaveRequest) { request in
            Alert(title: Text("Leave \(request.fromHost)?"),
                  message: Text("This link goes to \(request.toHost). One thing at a time."),
                  primaryButton: .cancel(Text("Stay")),
                  secondaryButton: .default(Text("Go")) { web.confirmLeave(request) })
        }
        .sheet(isPresented: $showSettings) {
            PaneSettingsView(web: web).environmentObject(store)
        }
        .sheet(item: $shareURL) { item in
            ShareSheet(items: [item.url]).ignoresSafeArea()
        }
        .confirmationDialog("Clear history and website data?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { web.clearData { Haptics.success() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Signs you out of sites and closes this page. Places and the blocklist stay.")
        }
        .onChange(of: editing) { isEditing in
            if isEditing {
                address = web.hasPage ? (web.url?.absoluteString ?? "") : ""
            }
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 0) {
            ProgressLine(progress: web.progress)
                .opacity(web.isLoading && web.hasPage ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: web.isLoading)

            HStack(spacing: 10) {
                addressField
                if editing {
                    Button("Cancel") {
                        editing = false
                        address = ""
                    }
                    .font(Typo.semibold(16))
                    .foregroundColor(Ink.primary)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .animation(.easeOut(duration: 0.2), value: editing)

            if !editing {
                HStack(spacing: 0) {
                    BarButton(systemImage: "chevron.left", enabled: web.hasPage || web.blockedHost != nil) {
                        web.goBack()
                    }
                    BarButton(systemImage: "chevron.right", enabled: web.canGoForward && web.blockedHost == nil) {
                        web.goForward()
                    }
                    BarButton(systemImage: "square.and.arrow.up", enabled: web.hasPage && web.url != nil) {
                        if let url = web.url { shareURL = IdentifiedURL(url: url) }
                    }
                    BarButton(systemImage: "xmark", enabled: web.hasPage) {
                        web.closePage()
                    }
                    menu
                }
                .padding(.horizontal, 6)
                .padding(.top, 2)
            }
        }
        .padding(.bottom, 4)
        .background(Ink.bg.ignoresSafeArea(edges: .bottom))
    }

    private var addressField: some View {
        HStack(spacing: 8) {
            Image(systemName: editing || !web.hasPage ? "magnifyingglass" : (web.url?.scheme == "https" ? "lock.fill" : "globe"))
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Ink.secondary)

            TextField("Search or enter address", text: $address)
                .font(Typo.regular(16))
                .foregroundColor(Ink.primary)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.go)
                .focused($editing)
                .onSubmit(go)
                .overlay(hostLabel, alignment: .leading)

            if editing && !address.isEmpty {
                Button { address = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(Ink.tertiary)
                }
                .buttonStyle(.plain)
            } else if !editing && web.hasPage {
                Button {
                    Haptics.tap()
                    if web.isLoading { web.stop() } else { web.reload() }
                } label: {
                    Image(systemName: web.isLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Ink.primary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 46)
        .background(Capsule().fill(Ink.card))
    }

    /// Shows the site's host over the empty field when not editing. Taps fall through to the field.
    @ViewBuilder private var hostLabel: some View {
        if !editing && web.hasPage {
            Text(web.blockedHost ?? Site.display(web.url))
                .font(Typo.semibold(16))
                .foregroundColor(Ink.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Ink.card)
                .allowsHitTesting(false)
        }
    }

    private var menu: some View {
        Menu {
            if web.hasPage, let url = web.url, url.scheme?.hasPrefix("http") == true {
                if store.hasPlace(url) {
                    Label("In Places", systemImage: "checkmark")
                } else {
                    Button {
                        store.addPlace(title: web.title, url: url)
                        Haptics.success()
                    } label: { Label("Add to Places", systemImage: "plus") }
                }
            }
            Section {
                Button { web.setZoom(store.zoom + 0.1) } label: {
                    Label("Larger text", systemImage: "plus.magnifyingglass")
                }
                Button { web.setZoom(store.zoom - 0.1) } label: {
                    Label("Smaller text", systemImage: "minus.magnifyingglass")
                }
                if abs(store.zoom - 1) > 0.01 {
                    Button { web.setZoom(1) } label: {
                        Label("Actual size (\(Int((store.zoom * 100).rounded()))%)", systemImage: "textformat")
                    }
                }
            }
            Section {
                Button(role: .destructive) { confirmClear = true } label: {
                    Label("Clear history & data", systemImage: "trash")
                }
                Button { showSettings = true } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(Ink.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Actions

    private func startEditing() { editing = true }

    private func go() {
        guard let url = store.destination(for: address) else { return }
        editing = false
        address = ""
        web.open(url)
    }
}

// MARK: - Pieces

struct BarButton: View {
    let systemImage: String
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(enabled ? Ink.primary : Ink.tertiary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct ProgressLine: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(Ink.primary)
                .frame(width: geo.size.width * CGFloat(max(0.05, min(1, progress))))
                .animation(.easeOut(duration: 0.25), value: progress)
        }
        .frame(height: 2)
    }
}

/// No page open: the name, a quiet line, and your Places.
struct StartScreen: View {
    @EnvironmentObject private var store: PaneStore
    let open: (URL) -> Void
    let edit: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pane")
                        .font(Typo.display(44))
                        .foregroundColor(Ink.primary)
                    Text("One page at a time. Search or type an address below.")
                        .font(Typo.regular(17))
                        .foregroundColor(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 48)

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Places")
                    if store.places.isEmpty {
                        Text("Pages you come back to on purpose. Add one from the ••• menu while it's open.")
                            .font(Typo.regular(15))
                            .foregroundColor(Ink.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .tile()
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(store.places.enumerated()), id: \.element.id) { i, place in
                                Button {
                                    if let url = URL(string: place.url) { open(url) }
                                } label: {
                                    PlaceRow(place: place)
                                }
                                .buttonStyle(.plain)
                                if i < store.places.count - 1 {
                                    Rectangle().fill(Ink.hairline).frame(height: 1).padding(.leading, 52)
                                }
                            }
                        }
                        .tile(padding: 6)
                    }
                }
            }
            .padding(.horizontal, Metric.gutter)
            .padding(.bottom, 30)
        }
        .contentShape(Rectangle())
    }
}

struct PlaceRow: View {
    let place: Place

    var body: some View {
        HStack(spacing: 12) {
            Text(String(place.title.prefix(1)).uppercased())
                .font(Typo.bold(15))
                .foregroundColor(Ink.inverse)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Ink.primary))
            VStack(alignment: .leading, spacing: 1) {
                Text(place.title)
                    .font(Typo.semibold(16))
                    .foregroundColor(Ink.primary)
                    .lineLimit(1)
                Text(Site.display(URL(string: place.url)))
                    .font(Typo.regular(13))
                    .foregroundColor(Ink.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Ink.tertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// Shown instead of a blocked site. No way around it from here, on purpose.
struct BlockedScreen: View {
    let host: String
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Image(systemName: "moon.zzz")
                .font(.system(size: 34, weight: .bold))
                .foregroundColor(Ink.primary)
            Text("Not now.")
                .font(Typo.display(44))
                .foregroundColor(Ink.primary)
            Text("\(Site.root(host)) is on your blocked list. Close it and get back to the one thing you came for.")
                .font(Typo.regular(17))
                .foregroundColor(Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PillButton(title: "Back", systemImage: "arrow.left", style: .primary, action: back)
                .padding(.top, 6)
            Spacer()
            Text("The list is in Settings. Changing it takes a moment, on purpose.")
                .font(Typo.regular(12))
                .foregroundColor(Ink.tertiary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, Metric.gutter)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.bg)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
