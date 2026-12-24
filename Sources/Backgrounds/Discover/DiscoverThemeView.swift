import AppKit
import BackgroundsCore
import SwiftUI

/// A marketplace theme before it is added, laid out like the Library theme page: the desktop preview and the
/// real wallpapers on the left, an About sidebar on the right.
struct DiscoverThemeView: View {
    @ObservedObject var discover: DiscoverModel
    let theme: CatalogTheme
    @State private var loadAnyway = false
    @State private var copied: String?

    private var walls: [CatalogWallpaper] { theme.wallpapers }
    private var placeholder: Color { Color(hex: theme.placeholder ?? theme.background ?? "#151518") }
    private var accent: Color { Color(hex: theme.accent ?? "#8d8d96") }
    private var swatches: [String] { [theme.accent, theme.background, theme.foreground].compactMap { $0 } }
    /// The download size rounded to whole megabytes.
    private var megabytes: Int { Int((Double(theme.totalBytes) / 1_000_000).rounded()) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button { _ = discover.goBack() } label: { Label(discover.backTitle, systemImage: "chevron.left") }
                    .buttonStyle(PanelButtonStyle())
                    .help("Back (Esc)")
                    .padding(.bottom, 18)
                header.padding(.bottom, 30)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 28) {
                        pictures.frame(minWidth: 640, maxWidth: .infinity, alignment: .topLeading)
                        sidebar.frame(width: 330)
                    }
                    VStack(alignment: .leading, spacing: 28) {
                        pictures
                        sidebar
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 40)
            .frame(maxWidth: 1680).frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .background(alignment: .top) { glow }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .bottom, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text(theme.name).font(.system(size: 40, weight: .bold)).tracking(-0.8).foregroundStyle(Palette.text)
                HStack(spacing: 12) {
                    Text(verbatim: "\(theme.author) · \(walls.count) wallpaper\(walls.count == 1 ? "" : "s") · \(theme.isLight ? "Light" : "Dark")")
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.muted)
                    Swatches(colors: swatches)
                }
            }
            Spacer()
            addControls
            bookmarkButton
        }
    }

    private var bookmarkButton: some View {
        let on = discover.isBookmarked(theme.slug)
        return Button { discover.toggleBookmark(theme.slug) } label: {
            Image(systemName: on ? "bookmark.fill" : "bookmark")
        }
        .buttonStyle(PanelButtonStyle())
        .help(on ? "Remove bookmark" : "Bookmark this theme for later")
        .accessibilityLabel(on ? "Remove bookmark" : "Bookmark")
    }

    /// Add to Backgrounds → progress with Cancel → In your library · Show (or the error with Try Again).
    /// A library copy with an update also gets the Update button, its progress, or its error.
    @ViewBuilder private var addControls: some View {
        HStack(spacing: 10) {
            if discover.isInLibrary(theme) || discover.isOnDisk(theme) {
                if discover.updates[theme.slug] != nil {
                    UpdateControls(discover: discover, slug: theme.slug)
                } else {
                    Label("In your library", systemImage: "checkmark.circle.fill").foregroundStyle(Color(hex: "#8fd19e"))
                }
                Button("Show") { discover.showInLibrary(theme) }.buttonStyle(PanelButtonStyle())
            } else {
                switch discover.jobs[theme.slug] {
                case .queued:
                    ProgressView().controlSize(.small)
                    Text("Waiting for another download…").foregroundStyle(Palette.muted)
                    Button("Cancel") { discover.cancel(theme.slug) }.buttonStyle(PanelButtonStyle())
                case .downloading(let done, let total):
                    ProgressView(value: Double(done), total: Double(max(total, 1))).frame(width: 140)
                    Text("Downloading \(min(done + 1, total)) of \(total)…").monospacedDigit().foregroundStyle(Palette.muted)
                    Button("Cancel") { discover.cancel(theme.slug) }.buttonStyle(PanelButtonStyle())
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: "#e5b567"))
                        .lineLimit(2)
                    Button("Try Again") { discover.add(theme) }.buttonStyle(PanelButtonStyle())
                case .added, nil:
                    Button { discover.add(theme) } label: { Label("Add to Backgrounds", systemImage: "arrow.down.circle.fill") }
                        .buttonStyle(PanelButtonStyle(primary: true))
                        .help("Download this theme's \(walls.count) wallpapers into your library")
                }
            }
        }
        .font(.system(size: 13))
    }

    // MARK: Pictures

    private var pictures: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 9) {
                RemoteImage(url: theme.preview, cacheKey: "\(theme.slug)-\(theme.commit)-1200.webp", maxPixel: 1200,
                            placeholder: placeholder, retryable: true)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.line))
                    .accessibilityLabel("Desktop preview of \(theme.name)")
                Text("Desktop preview").font(.system(size: 12)).foregroundStyle(Palette.faint)
            }
            Text("WALLPAPERS").font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(Palette.faint)
            if theme.totalBytes > DiscoverModel.autoLoadBytes && !loadAnyway {
                Button { loadAnyway = true } label: {
                    Label("Load wallpapers (about \(megabytes) MB)", systemImage: "arrow.down.circle")
                }
                .buttonStyle(PanelButtonStyle())
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 22)], spacing: 22) {
                    ForEach(Array(walls.enumerated()), id: \.element) { i, w in
                        RemoteWallTile(title: DiscoverModel.title(w), url: w.url, cacheKey: DiscoverModel.cacheKey(theme, w),
                                       placeholder: placeholder) {
                            discover.viewer = RemoteViewerState(slug: theme.slug, index: i)
                        }
                    }
                }
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            section("Theme by") {
                VStack(alignment: .leading, spacing: 10) {
                    Button { discover.showAuthor(theme.author) } label: {
                        Text(theme.author).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                    }
                    .buttonStyle(.plain)
                    .help("See \(theme.author)'s page and every theme they've made")
                    FollowButton(discover: discover, login: theme.author)
                }
            }
            divider
            section("About") {
                VStack(alignment: .leading, spacing: 10) {
                    if !theme.description.isEmpty {
                        Text(theme.description).font(.system(size: 13)).foregroundStyle(Palette.text.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !theme.tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(Array(theme.tags.enumerated()), id: \.offset) { _, t in
                                Button { discover.search(t) } label: {
                                    Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.text.opacity(0.85))
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(accent.opacity(0.18), in: Capsule())
                                        .overlay(Capsule().strokeBorder(accent.opacity(0.35)))
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("Search for “\(t)”")
                            }
                        }
                    }
                    FlowLayout(spacing: 8) {
                        if theme.accent != nil {
                            Button { discover.moreLike(theme) } label: { Label("More like this", systemImage: "paintpalette") }
                                .buttonStyle(PanelButtonStyle())
                                .help("Themes with an accent color close to this one's")
                        }
                        Button { NSWorkspace.shared.open(theme.repo.url) } label: {
                            Label("Open on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                        .buttonStyle(PanelButtonStyle())
                        .help(theme.repo.url.absoluteString)
                        Button { NSWorkspace.shared.open(theme.page) } label: {
                            Label("Open on marketplace", systemImage: "storefront")
                        }
                        .buttonStyle(PanelButtonStyle())
                        .help(theme.page.absoluteString)
                    }
                    .padding(.top, 2)
                }
            }
            if !theme.palette.isEmpty {
                divider
                paletteSection
            }
            divider
            section("Details") {
                VStack(alignment: .leading, spacing: 7) {
                    fact("star.fill", "\(theme.stars) star\(theme.stars == 1 ? "" : "s")")
                    fact("checkmark.seal", theme.license ?? "No license listed")
                    if let added = theme.added {
                        fact("calendar", "Listed \(added.formatted(date: .abbreviated, time: .omitted))")
                    }
                    if let pushed = theme.pushed {
                        fact("clock", "Updated \(pushed.formatted(.relative(presentation: .named)))")
                    }
                    fact("photo.on.rectangle", "\(walls.count) wallpaper\(walls.count == 1 ? "" : "s")"
                         + (theme.totalBytes > 0 ? " · about " + ByteCountFormatter.string(fromByteCount: Int64(theme.totalBytes), countStyle: .file) : ""))
                    if theme.hasVideo {
                        fact("film", "Includes video, which Backgrounds doesn't download")
                    }
                }
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(Palette.panel.opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
    }

    private var paletteSection: some View {
        section("Palette") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    ForEach(theme.palette, id: \.self) { c in Rectangle().fill(Color(hex: c)) }
                }
                .frame(height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.1)))
                FlowLayout(spacing: 6) {
                    ForEach(theme.palette, id: \.self) { c in
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(c, forType: .string)
                            withAnimation { copied = c }
                            Task { try? await Task.sleep(for: .seconds(1.4)); withAnimation { if copied == c { copied = nil } } }
                        } label: {
                            HStack(spacing: 5) {
                                Circle().fill(Color(hex: c)).frame(width: 9, height: 9)
                                Text(copied == c ? "Copied" : c.uppercased())
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(copied == c ? Palette.text : Palette.muted)
                            }
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(Palette.panel2.opacity(0.8), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Copy \(c)")
                    }
                }
            }
        }
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Palette.faint).frame(width: 16)
            Text(verbatim: text).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.text.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(Palette.faint)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var divider: some View { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }

    /// Soft color wash behind the header, like the Library theme page.
    private var glow: some View {
        let a = Color(hex: theme.accent ?? "#444444")
        let b = Color(hex: theme.foreground ?? theme.accent ?? "#333333")
        return ZStack {
            RadialGradient(colors: [a.opacity(0.35), .clear], center: UnitPoint(x: 0.25, y: 0.2), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [b.opacity(0.2), .clear], center: UnitPoint(x: 0.8, y: 0.3), startRadius: 0, endRadius: 480)
        }
        .frame(height: 560)
        .blur(radius: 40)
        .allowsHitTesting(false)
    }
}

/// Follow <artist> / Following. Shared by the Discover theme page and the Library theme page's About sidebar.
struct FollowButton: View {
    @ObservedObject var discover: DiscoverModel
    let login: String

    var body: some View {
        let on = discover.isFollowing(login)
        Button { discover.toggleFollow(login) } label: {
            Label(on ? "Following" : "Follow \(login)", systemImage: on ? "checkmark" : "plus")
        }
        .buttonStyle(PanelButtonStyle(primary: !on))
        .help(on ? "Stop following \(login)" : "Mark \(login)'s new themes in Discover, and optionally get notified")
        .accessibilityLabel(on ? "Following \(login)" : "Follow \(login)")
        .accessibilityHint(on ? "Stops following" : "")
    }
}

/// The Follow button, only when the catalog shown or cached lists a theme by this login (it never fetches one).
struct CatalogFollowButton: View {
    @ObservedObject var discover: DiscoverModel
    let login: String
    var padding = EdgeInsets()

    var body: some View {
        if discover.hasThemes(by: login) { FollowButton(discover: discover, login: login).padding(padding) }
    }
}

/// A theme's update: what it changes and an Update button, then its progress, or its error with Try Again.
/// Shared by the Discover theme page and the Library theme page.
struct UpdateControls: View {
    @ObservedObject var discover: DiscoverModel
    let slug: String

    var body: some View {
        HStack(spacing: 10) {
            switch discover.updateJobs[slug] {
            case .queued:
                ProgressView().controlSize(.small)
                Text("Waiting to update…").foregroundStyle(Palette.muted)
            case .downloading(let done, let total):
                ProgressView(value: Double(done), total: Double(max(total, 1))).frame(width: 140)
                Text(total == 0 ? "Updating…" : "Downloading \(min(done + 1, total)) of \(total)…")
                    .monospacedDigit().foregroundStyle(Palette.muted)
            case .failed(let message):
                // Shown whole: a failed rollback says where the original pictures are.
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: "#e5b567"))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 380, alignment: .leading)
                    .textSelection(.enabled)
                Button("Try Again") { discover.update(slug) }.buttonStyle(PanelButtonStyle())
            case nil:
                if let diff = discover.updates[slug] {
                    Text(DiscoverModel.diffText(diff)).monospacedDigit().foregroundStyle(Palette.muted)
                    Button { discover.update(slug) } label: {
                        Label("Update", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(PanelButtonStyle(primary: true))
                    .help("Download this theme's new and changed wallpapers. Pictures you added yourself are left alone")
                }
            }
        }
        .font(.system(size: 13))
    }
}

/// One wallpaper on a Discover theme page; click to open it full screen.
private struct RemoteWallTile: View {
    let title: String
    let url: URL
    let cacheKey: String
    let placeholder: Color
    let onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            RemoteImage(url: url, cacheKey: cacheKey, maxPixel: DiscoverModel.wallpaperPixels,
                        placeholder: placeholder, retryable: true)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(hovering ? Palette.line2 : Palette.line, lineWidth: 1))
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpen)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onOpen() }
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text).lineLimit(1)
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}
