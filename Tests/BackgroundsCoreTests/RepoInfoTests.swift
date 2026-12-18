import Foundation
import Testing
@testable import BackgroundsCore

let repoAPI = "https://api.github.com/repos/HANCORE-linux/omarchy-lasthorizon-theme"

func repoFake() -> FakeHTTP {
    let f = FakeHTTP()
    f.routes[repoAPI] = (200, [:], try! Data(contentsOf: fixtureURL("repo-lasthorizon.json")))
    return f
}

final class MutableClock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_900_000_000) }

@Test func parsesGitHubRepoInfo() throws {
    let info = try RepoInfo(githubJSON: try Data(contentsOf: fixtureURL("repo-lasthorizon.json")), fetchedAt: Date(timeIntervalSince1970: 0))
    #expect(info.description?.hasPrefix("A fleeting vision of twilight") == true)
    #expect(info.stars == 46)
    #expect(info.license == "MIT")
    #expect(info.topics == ["archlinux", "ricing"])   // the omarchy tags every theme has are left out
    #expect(info.ownerLogin == "HANCORE-linux")
    #expect(info.avatarURL?.host == "avatars.githubusercontent.com")
    #expect(info.htmlURL.absoluteString == "https://github.com/HANCORE-linux/omarchy-lasthorizon-theme")
    #expect(info.updated != nil)
}

@Test func repoInfoIsCachedForADay() async throws {
    let f = repoFake(), clock = MutableClock()
    let svc = RepoInfoService(cacheDir: tempDir(), http: f, now: { clock.now })
    _ = try await svc.info(for: lhRepo)
    _ = try await svc.info(for: lhRepo)
    #expect(f.requested.count == 1)
    clock.now += 2 * 86400
    _ = try await svc.info(for: lhRepo)
    #expect(f.requested.count == 2)
}

@Test func repoInfoCacheSurvivesRestart() async throws {
    let dir = tempDir(), f = repoFake(), clock = MutableClock()
    _ = try await RepoInfoService(cacheDir: dir, http: f, now: { clock.now }).info(for: lhRepo)
    let f2 = FakeHTTP()
    let info = try await RepoInfoService(cacheDir: dir, http: f2, now: { clock.now }).info(for: lhRepo)
    #expect(info.stars == 46)
    #expect(f2.requested.isEmpty)
}

@Test func staleCacheIsUsedWhenGitHubFails() async throws {
    let dir = tempDir(), clock = MutableClock()
    _ = try await RepoInfoService(cacheDir: dir, http: repoFake(), now: { clock.now }).info(for: lhRepo)
    clock.now += 5 * 86400
    let limited = FakeHTTP()
    limited.routes[repoAPI] = (403, ["x-ratelimit-remaining": "0"], Data())
    let info = try await RepoInfoService(cacheDir: dir, http: limited, now: { clock.now }).info(for: lhRepo)
    #expect(info.stars == 46)
    #expect(limited.requested.count == 1)
}

@Test func noCacheAndGitHubFailsThrows() async {
    let limited = FakeHTTP()
    limited.routes[repoAPI] = (403, ["x-ratelimit-remaining": "0"], Data())
    let svc = RepoInfoService(cacheDir: tempDir(), http: limited)
    await #expect(throws: InstallError.self) { _ = try await svc.info(for: lhRepo) }
}

@Test func cachedInfoWithoutNetworkIsAvailableSynchronously() async throws {
    let dir = tempDir()
    let svc = RepoInfoService(cacheDir: dir, http: repoFake())
    #expect(svc.cached(for: lhRepo) == nil)
    _ = try await svc.info(for: lhRepo)
    #expect(svc.cached(for: lhRepo)?.stars == 46)
}

@Test func marketplaceBlurbAndPageAreRecordedOnInstall() async throws {
    let html = try String(contentsOf: fixtureURL("marketplace-lasthorizon.html"), encoding: .utf8)
        .replacingOccurrences(of: "</head>", with: #"<meta name="description" content="A fleeting vision of twilight &amp; more."></head>"#)
    let page = URL(string: "https://themes.omarchy.org/themes/lasthorizon")!
    let listing = try #require(Marketplace.listing(fromHTML: html, page: page))
    #expect(listing.page == page)
    #expect(listing.blurb == "A fleeting vision of twilight & more.")
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: lhFake())
    _ = try await installer.install(try await installer.inspect(listing))
    let m = MetaIndex.load(from: root.appendingPathComponent("themes.json")).meta(source: "HANCORE-linux", folder: "Last Horizon")
    #expect(m?.marketplace == page)
    #expect(m?.about == "A fleeting vision of twilight & more.")
}
