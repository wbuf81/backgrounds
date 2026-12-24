import Foundation
import Testing
@testable import BackgroundsCore

@MainActor struct RotationSummaryTests {
    private func library() -> [Theme] {
        let root = makeLibrary()
        return LibraryScanner.scan(root: root, meta: MetaIndex.load(from: root.appendingPathComponent("none.json")),
                                   analyzer: ImageAnalyzer(cacheDir: tempDir()))
    }

    @Test func countsWhatRotatesThemeByTheme() {
        let themes = library()
        let s = RotationSummary(themes: themes, selected: ["bjarneo/Nord", "tcballard/Rosé Thing", "gone/Theme"],
                                excluded: ["bjarneo/Nord/a-6k.jpg"])
        #expect(s.groups.map(\.theme.key) == ["bjarneo/Nord", "tcballard/Rosé Thing"])
        #expect(s.groups[0].included.map(\.relPath) == ["bjarneo/Nord/b-6k.jpg"])
        #expect(s.groups[0].skipped.map(\.relPath) == ["bjarneo/Nord/a-6k.jpg"])
        #expect(s.wallpaperCount == 2)
        #expect(s.skippedCount == 1)
        #expect(s.themeCount == 2)
        #expect(s.label == "2 wallpapers · 2 themes")
        // The same pictures, in the same order, as the rotation pool.
        #expect(s.groups.flatMap(\.included).map(\.relPath)
                == RotationEngine.pool(themes: themes, selected: ["bjarneo/Nord", "tcballard/Rosé Thing"],
                                       excluded: ["bjarneo/Nord/a-6k.jpg"]))
    }

    @Test func aThemeWithEverythingSkippedIsListedButNotCounted() {
        let s = RotationSummary(themes: library(), selected: ["bjarneo/Nord", "tcballard/Rosé Thing"],
                                excluded: ["tcballard/Rosé Thing/01-x.png"])
        #expect(s.groups.count == 2)
        #expect(s.themeCount == 1)
        #expect(s.label == "2 wallpapers · 1 theme")
    }

    @Test func nothingSelectedHasNoLabel() {
        let s = RotationSummary(themes: library(), selected: [])
        #expect(s.groups.isEmpty)
        #expect(s.label == nil)
        #expect(RotationSummary(themes: library(), selected: ["tcballard/Rosé Thing"]).label == "1 wallpaper · 1 theme")
    }
}
