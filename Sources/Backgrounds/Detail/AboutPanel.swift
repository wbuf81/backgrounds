import AppKit
import BackgroundsCore
import SwiftUI

/// The theme page's right-hand sidebar: the author and repo from GitHub, the palette, and library facts.
struct AboutPanel: View {
    let theme: Theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: RotationController
    @AppStorage(AppModel.showRepoInfoKey) private var showRepoInfo = true
    @State private var info: RepoInfo?
    @State private var loading = false
    @State private var failed: String?
    @State private var copied: String?
    @State private var bytes: Int64?

    private var repo: GitHubRepo? { theme.repo.flatMap { GitHubRepo.parse($0.absoluteString) } }
    private var accent: Color { Color(hex: theme.colors.first ?? "#8d8d96") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let repo {
                authorSection(repo)
                divider
                repoSection(repo)
                divider
            } else if let about = theme.about {
                section("About") { Text(about).font(.system(size: 13)).foregroundStyle(Palette.text) }
                divider
            }
            paletteSection
            divider
            librarySection
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(Palette.panel.opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .task(id: "\(theme.key)|\(showRepoInfo)") { await load() }
        .task(id: theme.key) { bytes = await Self.totalSize(theme) }
    }

    private func load() async {
        guard let repo else { return }
        info = model.repoInfo.cached(for: repo)
        failed = nil
        guard showRepoInfo else { return }
        loading = info == nil
        do { info = try await model.repoInfo.info(for: repo) } catch {
            failed = (error as? InstallError)?.message ?? error.localizedDescription
        }
        loading = false
    }

    // MARK: - Sections

    private func authorSection(_ repo: GitHubRepo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            authorLink(repo)
            CatalogFollowButton(discover: model.discover, login: repo.owner,
                                padding: EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16))
        }
    }

    private func authorLink(_ repo: GitHubRepo) -> some View {
        let owner = info?.ownerURL ?? URL(string: "https://github.com/\(repo.owner)")!
        return Link(destination: owner) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(LinearGradient(colors: theme.colors.prefix(3).map { Color(hex: $0) },
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    Group {
                        if let url = info?.avatarURL, showRepoInfo {
                            AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { initials(repo) }
                        } else {
                            initials(repo)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                }
                .frame(width: 50, height: 50)
                .shadow(color: accent.opacity(0.5), radius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text("THEME BY").font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(Palette.faint)
                    Text(info?.ownerLogin ?? repo.owner).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                    Text("View profile ↗").font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(repo.owner) on GitHub")
    }

    private func initials(_ repo: GitHubRepo) -> some View {
        Text(String(repo.owner.prefix(1)).uppercased())
            .font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.panel2)
    }

    private func repoSection(_ repo: GitHubRepo) -> some View {
        section("Repository") {
            VStack(alignment: .leading, spacing: 10) {
                Text(repo.name).font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.text).lineLimit(1).truncationMode(.middle)
                if let text = info?.description ?? theme.about {
                    Text(text).font(.system(size: 13)).foregroundStyle(Palette.text.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                } else if loading {
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.08)).frame(height: 10)
                        RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.08)).frame(width: 160, height: 10)
                    }
                }
                if let info {
                    HStack(spacing: 12) {
                        stat("star.fill", "\(info.stars)", Color(hex: "#f5c451"))
                        if info.forks > 0 { stat("tuningfork", "\(info.forks)") }
                        if let lic = info.license { stat("checkmark.seal", lic) }
                        if let up = info.updated { stat("clock", up.formatted(.relative(presentation: .named))) }
                    }
                    if !info.topics.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(info.topics.prefix(8), id: \.self) { t in
                                Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.text.opacity(0.85))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(accent.opacity(0.18), in: Capsule())
                                    .overlay(Capsule().strokeBorder(accent.opacity(0.35)))
                            }
                        }
                    }
                }
                if let failed, info == nil {
                    Label(failed, systemImage: "wifi.exclamationmark").font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                } else if !showRepoInfo && info == nil {
                    Text("GitHub info is off in Settings.").font(.system(size: 11.5)).foregroundStyle(Palette.faint)
                }
                HStack(spacing: 8) {
                    Link(destination: info?.htmlURL ?? repo.url) {
                        Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .buttonStyle(PanelButtonStyle(primary: true))
                    if let page = theme.marketplace {
                        Link(destination: page) { Label("Marketplace", systemImage: "storefront") }
                            .buttonStyle(PanelButtonStyle())
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func stat(_ icon: String, _ text: String, _ tint: Color = Palette.muted) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10.5)).foregroundStyle(tint)
            Text(text).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1)
        }
    }

    private var paletteSection: some View {
        section("Palette") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    ForEach(Array(theme.colors.enumerated()), id: \.offset) { _, c in
                        Rectangle().fill(Color(hex: c))
                    }
                }
                .frame(height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.1)))
                FlowLayout(spacing: 6) {
                    ForEach(Array(theme.colors.enumerated()), id: \.offset) { _, c in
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

    private var librarySection: some View {
        let skipped = theme.wallpapers.filter { controller.isExcluded($0.relPath) }.count
        let inRotation = controller.settings.selected.contains(theme.key)
        let sizes = Set(theme.wallpapers.map { "\($0.pixelWidth) × \($0.pixelHeight)" }).sorted()
        return section("In your library") {
            VStack(alignment: .leading, spacing: 7) {
                fact("photo.on.rectangle", "\(theme.wallpapers.count) wallpaper\(theme.wallpapers.count == 1 ? "" : "s")"
                     + (bytes.map { " · " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""))
                fact("aspectratio", sizes.count <= 2 ? sizes.joined(separator: ", ") : "\(sizes.count) sizes, up to \(maxSize)")
                if theme.added > .distantPast {
                    fact("calendar", "Added \(theme.added.formatted(date: .abbreviated, time: .omitted))"
                         + (theme.fromDiscover ? " from Discover" : ""))
                }
                fact("arrow.triangle.2.circlepath",
                     inRotation ? "In rotation · \(theme.wallpapers.count - skipped) of \(theme.wallpapers.count) wallpapers" : "Not in rotation")
                Button { model.showInFinder(theme) } label: {
                    Label("Show in Finder", systemImage: "folder").font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(Palette.text).padding(.top, 3)
            }
        }
    }

    private var maxSize: String {
        guard let w = theme.wallpapers.max(by: { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }) else { return "" }
        return "\(w.pixelWidth) × \(w.pixelHeight)"
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Palette.faint).frame(width: 16)
            Text(verbatim: text).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.text.opacity(0.85))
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

    static func totalSize(_ theme: Theme) async -> Int64 {
        await Task.detached(priority: .utility) {
            theme.wallpapers.reduce(Int64(0)) { sum, w in
                sum + Int64((try? w.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }.value
    }
}

/// Wraps its children onto new lines (for tags and color chips).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty && rows[rows.count - 1].width + spacing + s.width > width {
                rows.append(Row())
            }
            var r = rows[rows.count - 1]
            r.width += (r.items.isEmpty ? 0 : spacing) + s.width
            r.height = max(r.height, s.height)
            r.items.append(i)
            rows[rows.count - 1] = r
        }
        return rows
    }
}
