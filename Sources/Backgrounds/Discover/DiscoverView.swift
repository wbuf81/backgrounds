import BackgroundsCore
import SwiftUI
import WebKit

/// themes.omarchy.org inside the app, with a link box and an "Add to Backgrounds" bar.
struct DiscoverView: View {
    @ObservedObject var discover: DiscoverModel
    @State private var link = ""

    var body: some View {
        VStack(spacing: 0) {
            navBar
            WebView(webView: discover.webView)
                .overlay(alignment: .bottom) { addBar.padding(16) }
        }
    }

    private var navBar: some View {
        HStack(spacing: 8) {
            Button { _ = discover.goBack() } label: { Image(systemName: "chevron.left") }
                .buttonStyle(IconButtonStyle()).disabled(!discover.canGoBack).accessibilityLabel("Back")
            Button { discover.goForward() } label: { Image(systemName: "chevron.right") }
                .buttonStyle(IconButtonStyle()).disabled(!discover.canGoForward).accessibilityLabel("Forward")
            Button { discover.isLoading ? discover.webView.stopLoading() : discover.reload() } label: {
                Image(systemName: discover.isLoading ? "xmark" : "arrow.clockwise")
            }
            .buttonStyle(IconButtonStyle()).accessibilityLabel(discover.isLoading ? "Stop" : "Reload")
            Button { discover.goHome() } label: { Image(systemName: "house") }
                .buttonStyle(IconButtonStyle()).accessibilityLabel("Marketplace home")
            HStack(spacing: 8) {
                Image(systemName: "link").font(.system(size: 12)).foregroundStyle(Palette.faint)
                TextField("Paste a theme or GitHub link", text: $link)
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .onSubmit { discover.open(link); link = "" }
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(Palette.panel2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line))
            Text(discover.url?.host ?? "").font(.system(size: 12)).foregroundStyle(Palette.muted)
                .lineLimit(1).frame(minWidth: 120, alignment: .trailing)
            Button { discover.openInBrowser() } label: { Image(systemName: "safari") }
                .buttonStyle(IconButtonStyle()).disabled(discover.url == nil)
                .help("Open this page in your browser").accessibilityLabel("Open in browser")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    @ViewBuilder private var addBar: some View {
        switch discover.state {
        case .idle:
            EmptyView()
        case .checking(let l):
            bar(l) { ProgressView().controlSize(.small); Text("Checking GitHub…").foregroundStyle(Palette.muted) }
        case .ready(let r):
            bar(r.listing, count: r.imagePaths.count) {
                Button { discover.add() } label: { Label("Add to Backgrounds", systemImage: "arrow.down.circle.fill") }
                    .buttonStyle(PanelButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
            }
        case .installing(let l, let done, let total):
            bar(l, count: total) {
                ProgressView(value: Double(done), total: Double(max(total, 1))).frame(width: 140)
                Text("Downloading \(min(done + 1, total)) of \(total)…").monospacedDigit().foregroundStyle(Palette.muted)
                Button("Cancel") { discover.cancelInstall() }.buttonStyle(PanelButtonStyle())
            }
        case .installed(let l):
            bar(l) {
                Label("In your library", systemImage: "checkmark.circle.fill").foregroundStyle(Color(hex: "#8fd19e"))
                Button("Show") { discover.show(l) }.buttonStyle(PanelButtonStyle())
            }
        case .failed(let l, let msg):
            bar(l) {
                Label(msg, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: "#e5b567"))
                if let l { Button("Try Again") { discover.retry(l) }.buttonStyle(PanelButtonStyle()) }
            }
        }
    }

    private func bar(_ l: ThemeListing?, count: Int? = nil, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 14) {
            if let l {
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text)
                    Text("by \(l.author)" + (count.map { " · \($0) wallpaper\($0 == 1 ? "" : "s")" } ?? ""))
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 20)
            trailing()
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: 680)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(Palette.panel.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line2))
        .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

private struct WebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
