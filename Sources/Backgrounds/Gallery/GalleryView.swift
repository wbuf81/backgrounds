import BackgroundsCore
import SwiftUI

struct GalleryView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController

    static let sourceLinks: [String: (String, URL)] = [
        "bjarneo": ("bjarneo.github.io/pristine ↗", URL(string: "https://bjarneo.github.io/pristine/")!),
        "tcballard": ("github.com/tcballard ↗", URL(string: "https://github.com/tcballard?tab=repositories")!),
    ]

    /// Any other source folder is assumed to be a GitHub user or org.
    static func githubLink(_ src: String) -> (String, URL)? {
        URL(string: "https://github.com/\(src)").map { ("github.com/\(src) ↗", $0) }
    }

    var body: some View {
        let list = model.filtered
        ScrollView {
            if model.loaded && model.themes.isEmpty {
                FirstRunView(model: model)
            } else if model.loaded && list.isEmpty {
                VStack(spacing: 14) {
                    empty(model.query.isEmpty ? emptyFilterText : "Nothing matches “\(model.query)”.")
                    if model.browse.activeFilterCount > 0 {
                        Button("Clear Filters") { model.browse.clearFilters() }.buttonStyle(PanelButtonStyle())
                    }
                }
                .padding(.vertical, 90)
            } else {
                LazyVStack(alignment: .leading, spacing: 34) {
                    if model.browse.sort == .author {
                        // Grouped by author, in the order the sort already produced.
                        ForEach(orderedSources(list), id: \.self) { src in
                            section(src, list.filter { $0.source == src })
                        }
                    } else {
                        grid(list)
                    }
                }
                .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 40)
                .frame(maxWidth: 1680)
                .frame(maxWidth: .infinity)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func section(_ src: String, _ ts: [Theme]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(src.uppercased()).font(.system(size: 12, weight: .semibold)).tracking(1.4)
                    .foregroundStyle(Palette.text)
                Text("\(ts.count) themes · \(ts.reduce(0) { $0 + $1.wallpapers.count }) wallpapers")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.faint)
                Spacer()
                if let (label, url) = Self.sourceLinks[src] ?? Self.githubLink(src) {
                    Link(label, destination: url).font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
            }
            grid(ts)
        }
    }

    private func grid(_ ts: [Theme]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 22)], spacing: 22) {
            ForEach(ts) { t in
                ThemeCard(theme: t, selected: controller.settings.selected.contains(t.key),
                          onToggle: { model.toggle(t.key) },
                          onRotate: { model.rotateOnly(t.key) },
                          onOpen: { model.path.append(t.key) })
            }
        }
    }

    private func orderedSources(_ list: [Theme]) -> [String] {
        var seen = Set<String>()
        return list.map(\.source).filter { seen.insert($0).inserted }
    }

    private var emptyFilterText: String {
        model.browse.favoritesOnly && model.favorites.isEmpty
            ? "No favorites yet. Click the ♥ on a theme to add it."
            : "No themes match these filters."
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: 14)).foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity)
    }
}
