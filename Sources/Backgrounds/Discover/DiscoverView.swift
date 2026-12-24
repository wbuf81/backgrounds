import BackgroundsCore
import SwiftUI

/// The marketplace as a native grid. A theme page sits over the grid so going back keeps the scroll position.
/// The link box's add flow shows in a bar at the bottom of the grid.
struct DiscoverView: View {
    @ObservedObject var discover: DiscoverModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        let onGrid = discover.path.isEmpty
        ZStack {
            content
                .overlay(alignment: .bottom) { linkBar.padding(16) }
                .animation(.easeOut(duration: 0.2), value: discover.linkState)
                .opacity(onGrid ? 1 : 0)
                .allowsHitTesting(onGrid)
                .accessibilityHidden(!onGrid)
                // Keeps the hidden grid's cards out of keyboard focus, so Return can't open an unseen theme.
                .disabled(!onGrid)
            if let entry = discover.path.last {
                switch DiscoverModel.route(entry) {
                case .list:
                    ArtistsView(discover: discover)
                case .artist(let login):
                    if let artist = discover.artist(login) {
                        ArtistPage(discover: discover, artist: artist).id(entry)
                    } else {
                        missing("This artist has no themes in the marketplace now.")
                    }
                case nil:
                    if let theme = discover.catalog?.theme(slug: entry) {
                        DiscoverThemeView(discover: discover, theme: theme).id(entry)
                    } else {
                        missing("This theme is no longer in the marketplace.")
                    }
                }
            }
        }
        .onAppear {
            discover.onScreen = true
            discover.appear()
        }
        // Switching to the Library or closing the window leaves the Following view.
        .onDisappear { discover.leftDiscover() }
        .task(id: discover.options.followingOnly) {
            if discover.options.followingOnly { await discover.refreshAlertPermission() }
        }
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
        case .ready where discover.catalog?.themes.isEmpty ?? true:
            // Nothing to search or filter: the catalog itself is empty.
            state("The marketplace catalog has no themes right now.") {
                Button("Retry") { discover.refresh() }.buttonStyle(PanelButtonStyle(primary: true))
                browserButton
            }
        case .ready:
            VStack(spacing: 0) {
                if let notice = discover.notice { noticeBar(notice) }
                grid
            }
        }
    }

    private var grid: some View {
        let themes = discover.visible
        let following = discover.options.followingOnly
        let barAbove = following || (discover.options.updatesOnly && !themes.isEmpty)
        return ScrollViewReader { proxy in
            ScrollView {
                Color.clear.frame(height: 0).id(Self.top)
                if following { followingBar }
                if discover.options.updatesOnly && !themes.isEmpty { updateAllBar }
                if themes.isEmpty {
                    if following && discover.follow.follows.isEmpty {
                        noFollows.padding(.vertical, 90)
                    } else if discover.options.bookmarkedOnly && discover.bookmarkedCount == 0 {
                        noBookmarks.padding(.vertical, 90)
                    } else {
                        noMatches.padding(.vertical, 90)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 22)], spacing: 22) {
                        ForEach(themes) { t in
                            DiscoverCard(theme: t, inLibrary: discover.isInLibrary(t),
                                         hasUpdate: discover.updates[t.slug] != nil,
                                         bookmarked: discover.isBookmarked(t.slug),
                                         isNew: discover.newFromFollowed.contains(t.slug),
                                         onOpen: { discover.open(t.slug) },
                                         onBookmark: { discover.toggleBookmark(t.slug) })
                        }
                    }
                    .padding(.horizontal, 32).padding(.top, barAbove ? 0 : 18).padding(.bottom, 40)
                    .frame(maxWidth: 1680)
                    .frame(maxWidth: .infinity)
                }
            }
            .scrollContentBackground(.hidden)
            // New results start at the top.
            .onChange(of: discover.scrollToTop) { proxy.scrollTo(Self.top, anchor: .top) }
            .onChange(of: discover.query) { proxy.scrollTo(Self.top, anchor: .top) }
            .onChange(of: discover.options) { proxy.scrollTo(Self.top, anchor: .top) }
        }
    }

    private static let top = "top"

    private var noMatches: some View {
        VStack(spacing: 14) {
            Text("No themes match").font(.system(size: 14)).foregroundStyle(Palette.muted)
            if discover.isNarrowed {
                Button("Clear filters") { discover.clearSearch() }.buttonStyle(PanelButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Above the grid while the Updates Available filter is on.
    private var updateAllBar: some View {
        HStack {
            Spacer()
            Button { discover.updateAll() } label: { Label("Update All", systemImage: "arrow.triangle.2.circlepath") }
                .buttonStyle(PanelButtonStyle(primary: true))
                .disabled(!discover.canUpdateAll)
                .help("Update these themes one at a time")
        }
        .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 14)
        .frame(maxWidth: 1680)
        .frame(maxWidth: .infinity)
    }

    /// Above the grid while the Following filter is on: what's new, and the release-alert switch.
    private var followingBar: some View {
        let n = discover.newFromFollowed.count
        return HStack(alignment: .top, spacing: 16) {
            Text(n == 0 ? "Nothing new from the artists you follow" : "\(n) new theme\(n == 1 ? "" : "s") from artists you follow")
                .font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.muted)
            Button("See artists") { discover.showArtists() }.buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
                .help("Everyone you follow, and artists you might like")
            Spacer(minLength: 12)
            ReleaseAlertsToggle(discover: discover).toggleStyle(.switch).controlSize(.small)
        }
        .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 14)
        .frame(maxWidth: 1680)
        .frame(maxWidth: .infinity)
    }

    private var noFollows: some View {
        VStack(spacing: 14) {
            Text("You don't follow anyone yet. Follow an artist to see their new themes here.")
                .font(.system(size: 14)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            Button("Find artists to follow") { discover.showArtists() }.buttonStyle(PanelButtonStyle(primary: true))
        }
        .frame(maxWidth: .infinity)
    }

    private var noBookmarks: some View {
        Text("No bookmarks yet. Click the bookmark on a theme to save it for later.")
            .font(.system(size: 14)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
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

    /// The catalog no longer lists the theme or artist whose page was open (it changed on refresh).
    private func missing(_ message: String) -> some View {
        state(message) {
            Button { _ = discover.goBack() } label: { Label(discover.backTitle, systemImage: "chevron.left") }
                .buttonStyle(PanelButtonStyle())
        }
    }

    // MARK: Link bar

    @ViewBuilder private var linkBar: some View {
        switch discover.linkState {
        case .idle:
            EmptyView()
        case .checking(let l):
            bar(l) { ProgressView().controlSize(.small); Text("Checking GitHub…").foregroundStyle(Palette.muted) }
        case .ready(let r):
            bar(r.listing, count: r.imagePaths.count) {
                Button { discover.addLinked() } label: { Label("Add to Backgrounds", systemImage: "arrow.down.circle.fill") }
                    .buttonStyle(PanelButtonStyle(primary: true))
            }
        case .installing(let l, let done, let total):
            bar(l, count: total, dismissable: false) {
                ProgressView(value: Double(done), total: Double(max(total, 1))).frame(width: 140)
                Text("Downloading \(min(done + 1, total)) of \(total)…").monospacedDigit().foregroundStyle(Palette.muted)
                Button("Cancel") { discover.cancelLinked() }.buttonStyle(PanelButtonStyle())
            }
        case .installed(let l):
            bar(l) {
                Label("In your library", systemImage: "checkmark.circle.fill").foregroundStyle(Color(hex: "#8fd19e"))
                Button("Show") { discover.showLinked(l) }.buttonStyle(PanelButtonStyle())
            }
        case .failed(let l, let msg):
            bar(l) {
                Label(msg, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: "#e5b567"))
                if let l { Button("Try Again") { discover.retryLink(l) }.buttonStyle(PanelButtonStyle()) }
            }
        }
    }

    private func bar(_ l: ThemeListing?, count: Int? = nil, dismissable: Bool = true,
                     @ViewBuilder trailing: () -> some View) -> some View {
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
            if dismissable {
                Button { discover.dismissLink() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(Palette.muted)
                    .help("Dismiss").accessibilityLabel("Dismiss")
            }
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

/// "Notify me about new themes from artists I follow" and its hint, at the top of the Following view.
/// Turning it on asks for notification permission. Settings shows the same switch and hint as form rows.
struct ReleaseAlertsToggle: View {
    @ObservedObject var discover: DiscoverModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Toggle(Self.title, isOn: Self.isOn(discover)).disabled(discover.follow.follows.isEmpty)
            ReleaseAlertsHint(discover: discover)
        }
    }

    static let title = "Notify me about new themes from artists I follow"

    static func isOn(_ discover: DiscoverModel) -> Binding<Bool> {
        Binding(get: { discover.follow.alerts }, set: { on in Task { await discover.setAlerts(on) } })
    }
}

/// Why the release-alert switch is off or can't do anything: no follows, or notifications turned off.
struct ReleaseAlertsHint: View {
    @ObservedObject var discover: DiscoverModel

    var body: some View {
        if discover.follow.follows.isEmpty {
            Text("Follow an artist first").font(.callout).foregroundStyle(.secondary)
        } else if discover.alertsDenied {
            Label("Notifications are turned off for Backgrounds in System Settings.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.callout).foregroundStyle(Color(hex: "#e5b567"))
        }
    }
}
