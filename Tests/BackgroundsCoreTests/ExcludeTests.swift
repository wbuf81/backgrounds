import Foundation
import Testing
@testable import BackgroundsCore

@Test func poolLeavesOutExcludedWallpapers() {
    let themes = [t("a/One", walls: 3), t("a/Two", walls: 2)]
    let pool = RotationEngine.pool(themes: themes, selected: ["a/One", "a/Two"], excluded: ["a/One/1.png", "a/Two/0.png"])
    #expect(pool == ["a/One/0.png", "a/One/2.png", "a/Two/1.png"])
}

@MainActor @Test func excludingAWallpaperKeepsItOutOfRotation() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    let all = h.controller.pool
    #expect(all.count > 1)
    h.controller.setExcluded(all[0], true)
    #expect(h.controller.isExcluded(all[0]))
    #expect(!h.controller.pool.contains(all[0]))
    #expect(h.controller.settings.excluded == [all[0]])
    // Persists.
    #expect(SettingsStore(defaults: h.defaults).settings.excluded == [all[0]])
    // In order / shuffle never pick it.
    h.controller.start()
    for _ in 0..<10 { h.controller.next() }
    #expect(!h.setter.urls.map { $0.path }.contains { $0.hasSuffix(all[0]) })
    h.controller.setExcluded(all[0], false)
    #expect(h.controller.pool == all)
}

@MainActor @Test func excludingEveryWallpaperMeansNothingToStart() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    for p in h.controller.pool { h.controller.setExcluded(p, true) }
    #expect(!h.controller.canStart)
}

@Test func settingsSavedBeforeExclusionsStillLoad() {
    let d = UserDefaults(suiteName: "old-\(UUID())")!
    let old = #"{"selected":["bjarneo/One Dark"],"mode":"shuffle","interval":300,"running":true,"launchAtLogin":true}"#
    d.set(Data(old.utf8), forKey: "rotation.settings")
    let s = SettingsStore(defaults: d).settings
    #expect(s.selected == ["bjarneo/One Dark"])
    #expect(s.interval == .min5)
    #expect(s.running)
    #expect(s.excluded.isEmpty)
}
