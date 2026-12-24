import Foundation
import Testing
@testable import BackgroundsCore

// What the app does when GitHub or an old settings file hands it something unexpected.

@Test func updateCheckRejectsAResponseThatIsNotARelease() async {
    let f = FakeHTTP()
    f.routes[latestURL] = (200, [:], Data("<html>Service unavailable</html>".utf8))
    await #expect(throws: InstallError.self) { _ = try await UpdateChecker(http: f).newer(than: "1.0") }
}

@Test func inspectRejectsAListingThatIsNotATree() async {
    let f = FakeHTTP()
    f.routes[treeURL] = (200, [:], Data("{\"message\":\"moved\"}".utf8))
    let installer = ThemeInstaller(root: tempDir(), http: f, trasher: FakeTrasher())
    await #expect(throws: InstallError.self) {
        _ = try await installer.inspect(ThemeListing(repo: lhRepo, name: "Last Horizon", author: "HANCORE-linux"))
    }
}

@Test func githubErrorsBecomeReadableInstallErrors() async {
    let url = URL(string: "https://api.github.com/x")!
    func message(_ code: Int, _ headers: [String: String] = [:], drop: Bool = false) async -> String? {
        let f = FakeHTTP()
        f.routes[url.absoluteString] = (code, headers, Data())
        if drop { f.failing = [url.absoluteString] }
        do { _ = try await githubGET(f, url); return nil } catch { return (error as? InstallError)?.message }
    }
    #expect(await message(200) == nil)
    #expect(await message(404) == "Couldn't find that repository on GitHub")
    #expect(await message(500) == "GitHub returned an error (500)")
    #expect(await message(403) == "GitHub returned an error (403)")
    #expect(await message(403, ["x-ratelimit-remaining": "0"]) == "GitHub's hourly limit reached")
    #expect(await message(429, ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "1800000000"])?
        .hasPrefix("GitHub's hourly limit reached — try again after ") == true)
    #expect(await message(200, drop: true)?.hasPrefix("Couldn't reach GitHub: ") == true)
}

@Test func settingsFromAnOlderVersionKeepDefaultsForMissingKeys() throws {
    let old = try JSONDecoder().decode(RotationSettings.self, from: Data("{\"selected\":[\"bjarneo/Nord\"],\"running\":true}".utf8))
    #expect(old.selected == ["bjarneo/Nord"])
    #expect(old.running)
    #expect(old.mode == .shuffle)
    #expect(old.interval == .min30)
    #expect(old.launchAtLogin)
    #expect(old.excluded.isEmpty)
    #expect(try JSONDecoder().decode(RotationSettings.self, from: Data("{}".utf8)) == RotationSettings())
}

@Test func everySortAndErrorHasAName() {
    for s in ThemeSort.allCases { #expect(!s.label.isEmpty) }
    for s in DiscoverSort.allCases { #expect(!s.label.isEmpty) }
    let errors: [UpdateError] = [.notUpdatable, .invalidCommit, .themeMissing, .folderMissing, .badPath("a/b.png"),
                                 .alreadyUpdating, .rollbackFailed("/tmp/x")]
    for e in errors { #expect(!e.message.isEmpty) }
    #expect(UpdateError.rollbackFailed("/tmp/x").message.contains("/tmp/x"))
    #expect(InstallError.noWallpapers.message == "No wallpapers in this theme")
}
