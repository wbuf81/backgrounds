import Foundation
import ImageIO

public struct Wallpaper: Identifiable, Hashable, Sendable {
    public var id: String { relPath }
    /// "<source>/<theme>/<file>"
    public let relPath: String
    public let url: URL
    public let title: String
    public let pixelWidth: Int
    public let pixelHeight: Int
}

public struct Theme: Identifiable, Hashable, Sendable {
    public var id: String { key }
    /// "<source>/<folder>"
    public let key: String
    public let source: String
    public let folder: String
    public let name: String
    public let wallpapers: [Wallpaper]
    public let colors: [String]
    public let isLight: Bool
    public let repo: URL?
}

public enum LibraryScanner {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]
    static let ignoredTopLevel: Set<String> = ["app", "docs"]

    /// Scans `<root>/<source>/<theme>/*.{jpg,jpeg,png,webp}`. Sources alphabetical, themes by name.
    public static func scan(root: URL, meta: MetaIndex, analyzer: ImageAnalyzer) -> [Theme] {
        var result: [Theme] = []
        for source in subdirectories(of: root) where !ignoredTopLevel.contains(source.lastPathComponent) {
            var themes: [Theme] = []
            for dir in subdirectories(of: source) {
                if let t = theme(dir: dir, source: source.lastPathComponent, meta: meta, analyzer: analyzer) {
                    themes.append(t)
                }
            }
            result += themes.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return result
    }

    /// Cheap fingerprint of the library's folder structure: the modification dates of the root,
    /// every source folder and every theme folder. Adding/removing a theme or an image changes it.
    public static func signature(root: URL) -> String {
        func mtime(_ u: URL) -> String {
            let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return "\(u.lastPathComponent)@\(d.timeIntervalSince1970)"
        }
        var parts = [mtime(root)]
        for source in subdirectories(of: root) where !ignoredTopLevel.contains(source.lastPathComponent) {
            parts.append(mtime(source))
            parts += subdirectories(of: source).map(mtime)
        }
        return parts.joined(separator: "|")
    }

    static func subdirectories(of url: URL) -> [URL] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                  options: [.skipsHiddenFiles])) ?? []
        return items
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func theme(dir: URL, source: String, meta: MetaIndex, analyzer: ImageAnalyzer) -> Theme? {
        let folder = dir.lastPathComponent
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                                   options: [.skipsHiddenFiles])) ?? [])
            .filter { imageExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !files.isEmpty else { return nil }
        let m = meta.meta(source: source, folder: folder)
        let wallpapers = files.map { url -> Wallpaper in
            let file = url.lastPathComponent
            let (w, h) = pixelSize(url)
            return Wallpaper(relPath: "\(source)/\(folder)/\(file)", url: url,
                             title: m?.works?[workID(file)] ?? prettify(file), pixelWidth: w, pixelHeight: h)
        }
        // Only analyze images when metadata doesn't already answer colors / light.
        var colors = m?.colors ?? []
        var isLight = m?.light
        if colors.isEmpty || isLight == nil {
            let stats = files.map(analyzer.stats(for:))
            if colors.isEmpty { colors = derivePalette(stats.map(\.palette)) }
            if isLight == nil { isLight = stats.map(\.luminance).reduce(0, +) / Double(stats.count) > 0.55 }
        }
        return Theme(key: "\(source)/\(folder)", source: source, folder: folder, name: m?.display ?? folder,
                     wallpapers: wallpapers, colors: colors, isLight: isLight ?? false, repo: m?.repo)
    }

    static func pixelSize(_ url: URL) -> (Int, Int) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return (0, 0) }
        return (props[kCGImagePropertyPixelWidth] as? Int ?? 0, props[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }
}
