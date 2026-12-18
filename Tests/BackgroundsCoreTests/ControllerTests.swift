import Foundation
import Testing
@testable import BackgroundsCore

struct SetFailed: Error {}

@MainActor final class FakeSetter: WallpaperSetting {
    var urls: [URL] = []
    var failing = false
    func set(_ url: URL) throws {
        if failing { throw SetFailed() }
        urls.append(url)
    }
}

final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 2_000_000)
}

@MainActor struct Harness {
    let root = makeLibrary()
    let defaults = UserDefaults(suiteName: "bgtest-" + UUID().uuidString)!
    let setter = FakeSetter()
    let clock = Clock()
    let themes: [Theme]
    let controller: RotationController

    init() {
        themes = LibraryScanner.scan(root: root, meta: fixtureMeta(), analyzer: ImageAnalyzer(cacheDir: tempDir()))
        let clock = self.clock
        controller = RotationController(store: SettingsStore(defaults: defaults), setter: setter, root: root,
                                        now: { clock.now })
        controller.update(themes: themes)
    }
}

@MainActor @Test func startSetsWallpaperAndPersists() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.start()
    #expect(h.setter.urls.count == 1)
    #expect(h.setter.urls[0].path.contains("/bjarneo/Nord/"))
    let reloaded = SettingsStore(defaults: h.defaults)
    #expect(reloaded.settings.running == true)
    #expect(reloaded.state.current == h.controller.current)
    #expect(reloaded.settings.selected == ["bjarneo/Nord"])
}

@MainActor @Test func nextWhilePausedStaysPaused() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.next()
    #expect(h.setter.urls.count == 1)
    #expect(h.controller.settings.running == false)
}

@MainActor @Test func setSingleStopsRotation() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.start()
    let w = h.themes[1].wallpapers[0]
    h.controller.setSingle(w)
    #expect(h.controller.settings.running == false)
    #expect(h.controller.current == w.relPath)
    #expect(h.setter.urls.last == w.url)
}

@MainActor @Test func skipsMissingFile() throws {
    let h = Harness()
    let gone = h.root.appendingPathComponent("bjarneo/Nord/b-6k.jpg")
    try FileManager.default.removeItem(at: gone)
    h.controller.setSelected(["bjarneo/Nord"])
    for _ in 0..<6 { h.controller.next() }
    #expect(!h.setter.urls.isEmpty)
    #expect(!h.setter.urls.contains { $0.lastPathComponent == "b-6k.jpg" })
}

@MainActor @Test func allMissingLeavesStateUnchanged() throws {
    let h = Harness()
    try FileManager.default.removeItem(at: h.root.appendingPathComponent("bjarneo/Nord"))
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.next()
    #expect(h.setter.urls.isEmpty)
    #expect(h.controller.current == nil)
}

@MainActor @Test func wakeAfterLongSleepAdvancesOnce() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord", "tcballard/Rosé Thing"])
    h.controller.setInterval(.min30)
    h.controller.start()
    let before = h.setter.urls.count
    h.clock.now = h.clock.now.addingTimeInterval(5 * 3600)
    h.controller.handleLaunchOrWake()
    #expect(h.setter.urls.count == before + 1)
    #expect(SettingsStore(defaults: h.defaults).state.nextChange == h.clock.now.addingTimeInterval(1800))
    h.controller.handleLaunchOrWake()
    #expect(h.setter.urls.count == before + 1)
}

@MainActor @Test func loginWakeIntervalAdvancesOnEveryWake() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.setInterval(.loginWake)
    h.controller.start()
    h.controller.handleLaunchOrWake()
    #expect(h.setter.urls.count == 2)
}

@MainActor @Test func canStartFalseWithNoSelection() {
    let h = Harness()
    #expect(h.controller.canStart == false)
    h.controller.setSelected(["gone/Deleted"])
    #expect(h.controller.canStart == false)
    h.controller.start()
    #expect(h.controller.settings.running == false)
    #expect(h.setter.urls.isEmpty)
}

@MainActor @Test func selectionChangeKeepsHistory() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.next()
    let first = h.controller.current!
    h.controller.setSelected(["bjarneo/Nord", "tcballard/Rosé Thing"])
    #expect(SettingsStore(defaults: h.defaults).state.shown.contains(first))
}

@MainActor @Test func failedChangeStillSchedulesNext() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.start()
    h.setter.failing = true
    h.clock.now = h.clock.now.addingTimeInterval(3600)
    h.controller.handleLaunchOrWake()
    #expect(h.controller.settings.running == true)
    #expect(SettingsStore(defaults: h.defaults).state.nextChange == h.clock.now.addingTimeInterval(1800))
}

@MainActor @Test func emptyScanDoesNotPauseRotation() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.start()
    h.controller.update(themes: [])
    #expect(SettingsStore(defaults: h.defaults).settings.running == true)
    h.controller.update(themes: h.themes)
    h.clock.now = h.clock.now.addingTimeInterval(3600)
    let before = h.setter.urls.count
    h.controller.handleLaunchOrWake()
    #expect(h.setter.urls.count == before + 1)
}

@MainActor @Test func changingLibraryFolderResolvesFilesInNewRoot() {
    let h = Harness()
    let other = makeLibrary()
    h.controller.setRoot(other)
    h.controller.update(themes: LibraryScanner.scan(root: other, meta: fixtureMeta(),
                                                    analyzer: ImageAnalyzer(cacheDir: tempDir())))
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.next()
    #expect(h.setter.urls.last?.path.hasPrefix(other.path) == true)
}
