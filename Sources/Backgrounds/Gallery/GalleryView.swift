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
                empty("Nothing matches “\(model.query)”.")
            } else {
                LazyVStack(alignment: .leading, spacing: 34) {
                    ForEach(model.sources, id: \.self) { src in
                        let ts = list.filter { $0.source == src }
                        if !ts.isEmpty { section(src, ts) }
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 22)], spacing: 22) {
                ForEach(ts) { t in
                    ThemeCard(theme: t, selected: controller.settings.selected.contains(t.key),
                              onToggle: { model.toggle(t.key) },
                              onRotate: { model.rotateOnly(t.key) },
                              onOpen: { model.path.append(t.key) })
                }
            }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: 14)).foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity).padding(.vertical, 90)
    }
}
