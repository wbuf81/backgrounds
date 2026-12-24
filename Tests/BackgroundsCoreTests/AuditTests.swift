import Foundation
import Testing
@testable import BackgroundsCore

// MARK: - Installs never half-finish

@Test func installAbortsWhenADownloadFailsAndLeavesNothing() async throws {
    let f = lhFake()
    f.failing = [rawBase + "backgrounds/BG1.jpeg"]
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: f, trasher: FakeTrasher())
    let listing = ThemeListing(repo: lhRepo, name: "Last Horizon", author: "HANCORE-linux")
    let remote = try await installer.inspect(listing)
    await #expect(throws: InstallError.self) { _ = try await installer.install(remote) }
    #expect(installer.isInstalled(listing) == false)
    #expect((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] == [])
}

@Test func cancelledInstallLeavesNothing() async throws {
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: lhFake(), trasher: FakeTrasher())
    let listing = ThemeListing(repo: lhRepo, name: "Last Horizon", author: "HANCORE-linux")
    let remote = try await installer.inspect(listing)
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await installer.install(remote)
    }
    await #expect(throws: CancellationError.self) { _ = try await task.value }
    #expect(installer.isInstalled(listing) == false)
    #expect((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] == [])
}

// MARK: - Why rotation can't start

@MainActor @Test func poolProblemExplainsAnEmptyRotation() {
    let h = Harness()
    #expect(h.controller.poolProblem == .nothingSelected)
    h.controller.setSelected(["bjarneo/Nord"])
    #expect(h.controller.poolProblem == nil)
    for p in h.controller.pool { h.controller.setExcluded(p, true) }
    #expect(h.controller.poolProblem == .allSkipped)
    h.controller.setSelected(["gone/Theme"])
    #expect(h.controller.poolProblem == .nothingSelected)
}

// MARK: - Spaces and displays

@MainActor @Test func reapplyCurrentSetsTheSamePictureAgainWhileRunning() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord"])
    h.controller.start()
    let cur = h.controller.current!
    h.controller.reapplyCurrent()
    #expect(h.setter.urls.count == 2)
    #expect(h.setter.urls.last?.path.hasSuffix(cur) == true)
    #expect(h.controller.current == cur)
    h.controller.pause()
    h.controller.reapplyCurrent()
    #expect(h.setter.urls.count == 2)
}

// MARK: - Trashing a theme forgets it

@MainActor @Test func forgetThemeDropsItsSelectionAndSkips() {
    let h = Harness()
    h.controller.setSelected(["bjarneo/Nord", "tcballard/Rosé Thing"])
    let nord = h.controller.pool.filter { $0.hasPrefix("bjarneo/Nord/") }
    h.controller.setExcluded(nord[0], true)
    h.controller.setExcluded("bjarneo/Nordic/x.png", true)   // similar name, must survive
    h.controller.forget(themeKey: "bjarneo/Nord")
    #expect(h.controller.settings.selected == ["tcballard/Rosé Thing"])
    #expect(h.controller.settings.excluded == ["bjarneo/Nordic/x.png"])
}
