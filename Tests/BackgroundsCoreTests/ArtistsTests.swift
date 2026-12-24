import Foundation
import Testing
@testable import BackgroundsCore

private func metrics(_ m: [String: Int]) -> [String: InstallMetrics] {
    m.mapValues { InstallMetrics(total: $0, week: 0, month: 0) }
}

struct ArtistsTests {
    let themes = [
        ct("a1", name: "Alpha", author: "Ada", stars: 10, added: "2026-01-01", wallpapers: 2),
        ct("a2", name: "Beta", author: "ada", stars: 30, added: "2026-06-01", wallpapers: 3),
        ct("b1", author: "bob", stars: 5, wallpapers: 4),
        ct("c1", author: "Cy", stars: 99, added: "2026-02-01"),
    ]

    @Test func groupsThemesByAuthorWithoutCase() {
        let all = Artists.all(themes, metrics: metrics(["a1": 100, "a2": 50, "c1": 7]))
        #expect(all.map(\.login) == ["ada", "bob", "Cy"])   // spelled like their newest theme, sorted by name
        let ada = all[0]
        #expect(ada.id == "ada")
        #expect(ada.themes.map(\.slug) == ["a2", "a1"])     // newest first
        #expect(ada.installs == 150)
        #expect(ada.stars == 40)
        #expect(ada.wallpapers == 5)
        #expect(ada.latest == ada.themes[0].added)
        #expect(all[1].latest == nil)
        #expect(all[1].installs == 0)
    }

    @Test func aRepoWithSeveralThemesCountsItsStarsOnce() {
        let mono = GitHubRepo(owner: "dee", name: "themes")
        let all = Artists.all([ct("d1", author: "dee", stars: 20, repo: mono), ct("d2", author: "dee", stars: 20, repo: mono),
                               ct("d3", author: "dee", stars: 3)])
        #expect(all[0].stars == 23)
        #expect(all[0].account == "dee")
    }

    @Test func followingListsOnlyFollowedArtists() {
        var c = DiscoverContext()
        c.following = ["cy", "ada", "nobody"]
        #expect(Artists.following(Artists.all(themes), context: c).map(\.id) == ["ada", "cy"])
    }

    @Test func suggestionsPutArtistsYouAlreadyCollectFirst() {
        let all = Artists.all(themes, metrics: metrics(["a1": 100, "c1": 900]))
        var c = DiscoverContext()
        // Nothing known about the user: the most installed first.
        #expect(Artists.suggested(all, context: c).map(\.id) == ["cy", "ada", "bob"])
        // One of bob's themes is in the library and one of ada's is bookmarked; ada has more installs.
        c.inLibrary = ["b1"]
        c.bookmarks = ["a2"]
        #expect(Artists.suggested(all, context: c).map(\.id) == ["ada", "bob", "cy"])
        #expect(Artists.affinity(all[0], context: c) == 1)
        // A theme both in the library and bookmarked counts once.
        c.bookmarks = ["b1"]
        #expect(Artists.affinity(all[1], context: c) == 1)
        // Followed artists are never suggested.
        c.following = ["bob"]
        #expect(!Artists.suggested(all, context: c).map(\.id).contains("bob"))
    }

    @Test func suggestionsBreakTiesByStarsThenName() {
        let all = Artists.all([ct("x", author: "zed", stars: 5), ct("y", author: "amy", stars: 5), ct("z", author: "max", stars: 9)])
        #expect(Artists.suggested(all, context: .init()).map(\.id) == ["max", "amy", "zed"])
    }

    @Test func searchMatchesNamesWithoutCaseOrAccents() {
        let all = Artists.all([ct("x", author: "José-Dev"), ct("y", author: "bob")])
        #expect(Artists.matching(all, query: "jose").map(\.login) == ["José-Dev"])
        #expect(Artists.matching(all, query: "  ").count == 2)
        #expect(Artists.matching(all, query: "jose bob").isEmpty)
    }
}

// MARK: - GitHub profile

private let userJSON = Data("""
{"login":"HANCORE-linux","name":" Han Core ","bio":"Makes themes.\\n","location":"","blog":"hancore.dev",
 "avatar_url":"https://avatars.githubusercontent.com/u/1?v=4","html_url":"https://github.com/HANCORE-linux","followers":42}
""".utf8)
private let userAPI = "https://api.github.com/users/HANCORE-linux"

@Test func parsesAGitHubProfile() throws {
    let info = try ArtistInfo(githubJSON: userJSON, fetchedAt: Date(timeIntervalSince1970: 0))
    #expect(info.login == "HANCORE-linux")
    #expect(info.name == "Han Core")
    #expect(info.bio == "Makes themes.")
    #expect(info.location == nil)
    #expect(info.website?.absoluteString == "https://hancore.dev")
    #expect(info.followers == 42)
    #expect(info.htmlURL.absoluteString == "https://github.com/HANCORE-linux")
}

@Test func profileWebsitesMustBeWebLinks() {
    #expect(ArtistInfo.website("https://a.example/x")?.absoluteString == "https://a.example/x")
    #expect(ArtistInfo.website("http://a.example")?.scheme == "http")
    #expect(ArtistInfo.website("javascript://alert(1)") == nil)
    #expect(ArtistInfo.website("file:///etc/passwd") == nil)
    #expect(ArtistInfo.website("not a site") == nil)
    #expect(ArtistInfo.website("localhost") == nil)
}

@Test func onlyRealAccountNamesAreLookedUp() async {
    #expect(ArtistInfoService.isAccount("HANCORE-linux"))
    #expect(!ArtistInfoService.isAccount(""))
    #expect(!ArtistInfoService.isAccount("a/b"))
    #expect(!ArtistInfoService.isAccount("../x"))
    #expect(!ArtistInfoService.isAccount("a b"))
    #expect(!ArtistInfoService.isAccount("-a"))
    #expect(!ArtistInfoService.isAccount("é"))
    #expect(!ArtistInfoService.isAccount(String(repeating: "a", count: 40)))
    #expect(ArtistInfoService.avatar("bob", size: 96)?.absoluteString == "https://github.com/bob.png?size=96")
    #expect(ArtistInfoService.avatar("a/b") == nil)
    let f = FakeHTTP()
    let svc = ArtistInfoService(cacheDir: tempDir(), http: f)
    await #expect(throws: InstallError.self) { _ = try await svc.info(for: "a/../b") }
    #expect(f.requested.isEmpty)
    #expect(svc.cached(for: "../x") == nil)
}

@Test func profilesAreCachedForADayAndSurviveAnOutage() async throws {
    let f = FakeHTTP(), clock = MutableClock()
    f.routes[userAPI] = (200, [:], userJSON)
    let svc = ArtistInfoService(cacheDir: tempDir(), http: f, now: { clock.now })
    #expect(svc.cached(for: "HANCORE-linux") == nil)
    #expect(try await svc.info(for: "HANCORE-linux").followers == 42)
    _ = try await svc.info(for: "hancore-LINUX")           // same account, any case: the cached copy
    #expect(f.requested.count == 1)
    clock.now += 86_401
    f.routes[userAPI] = (500, [:], Data())
    #expect(try await svc.info(for: "HANCORE-linux").name == "Han Core")   // stale copy when GitHub fails
    #expect(f.requested.count == 2)
}

@Test func aProfileThatCannotBeReadIsAnError() async {
    let f = FakeHTTP()
    f.routes[userAPI] = (200, [:], Data("<html>".utf8))
    let svc = ArtistInfoService(cacheDir: tempDir(), http: f)
    await #expect(throws: InstallError.self) { _ = try await svc.info(for: "HANCORE-linux") }
    f.routes[userAPI] = (404, [:], Data())
    await #expect(throws: InstallError.self) { _ = try await svc.info(for: "HANCORE-linux") }
}
