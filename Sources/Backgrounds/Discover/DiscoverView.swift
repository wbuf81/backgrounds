import BackgroundsCore
import SwiftUI

/// The marketplace as a native grid. A theme page sits over the grid so going back keeps the scroll position.
struct DiscoverView: View {
    @ObservedObject var discover: DiscoverModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        let onGrid = discover.path.isEmpty
        ZStack {
            content
                .opacity(onGrid ? 1 : 0)
                .allowsHitTesting(onGrid)
                .accessibilityHidden(!onGrid)
            if let slug = discover.path.last {
                DiscoverThemePlaceholder(discover: discover, slug: slug)
            }
        }
        .onAppear { discover.appear() }
    }

    @ViewBuilder private var content: some View {
        switch discover.phase {
        case .loading:
            ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Loading the marketplace")
        case .failed(let message):
            state(message) {
                Button("Retry") { discover.refresh() }.buttonStyle(PanelButtonStyle(primary: true))
                browserButton
            }
        case .needsAppUpdate:
            state("Discover needs a newer version of Backgrounds.") { browserButton }
        case .ready:
            VStack(spacing: 0) {
                if let notice = discover.notice { noticeBar(notice) }
                grid
            }
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 22)], spacing: 22) {
                ForEach(discover.visible) { t in
                    DiscoverCard(theme: t, inLibrary: discover.libraryKey(for: t) != nil,
                                 onOpen: { discover.open(t.slug) })
                }
            }
            .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 40)
            .frame(maxWidth: 1680)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
    }

    private var browserButton: some View {
        Button("Open marketplace in browser") { openURL(Marketplace.home) }.buttonStyle(PanelButtonStyle())
    }

    private func state(_ message: String, @ViewBuilder actions: () -> some View) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 28)).foregroundStyle(Palette.faint)
            Text(message).font(.system(size: 14)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            HStack(spacing: 10) { actions() }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func noticeBar(_ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").foregroundStyle(Color(hex: "#e5b567"))
            Text(text).foregroundStyle(Palette.muted).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 12)
            Button("Retry") { discover.refresh() }.buttonStyle(PanelButtonStyle())
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 32).padding(.vertical, 8)
        .background(Palette.panel2.opacity(0.7))
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }
}

/// Stands in for the Discover theme page until it is built: the theme's name and a way back.
private struct DiscoverThemePlaceholder: View {
    @ObservedObject var discover: DiscoverModel
    let slug: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { _ = discover.goBack() } label: { Label("Discover", systemImage: "chevron.left") }
                .buttonStyle(PanelButtonStyle())
                .help("Back to Discover (Esc)")
            Text(discover.catalog?.theme(slug: slug)?.name ?? slug)
                .font(.system(size: 24, weight: .semibold)).foregroundStyle(Palette.text)
            Spacer()
        }
        .padding(.horizontal, 32).padding(.top, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
