import Testing
import Foundation
@testable import BackgroundsCore

private func catalog() throws -> Catalog { try Catalog.parse(Data(contentsOf: fixtureURL("catalog.json"))) }

@Test func marketplaceLinkOpensListedThemeElseBrowser() throws {
    let c = try catalog()
    #expect(Marketplace.target(forLink: "https://themes.omarchy.org/themes/kanso", in: c) == .theme(slug: "kanso"))
    #expect(Marketplace.target(forLink: "  themes.omarchy.org/themes/kanso/ \n", in: c) == .theme(slug: "kanso"))
    let unlisted = URL(string: "https://themes.omarchy.org/themes/not-listed")!
    #expect(Marketplace.target(forLink: unlisted.absoluteString, in: c) == .browser(unlisted))
    // An archived theme is not shown, so it opens in the browser too.
    #expect(Marketplace.target(forLink: "https://themes.omarchy.org/themes/gone", in: c)
            == .browser(URL(string: "https://themes.omarchy.org/themes/gone")!))
    // Without a catalog, every marketplace theme link goes to the browser.
    #expect(Marketplace.target(forLink: "https://themes.omarchy.org/themes/kanso", in: nil)
            == .browser(URL(string: "https://themes.omarchy.org/themes/kanso")!))
}

@Test func githubLinkOpensCatalogThemeElseInspects() throws {
    let c = try catalog()
    #expect(Marketplace.target(forLink: "https://github.com/HANCORE-linux/omarchy-lasthorizon-theme", in: c)
            == .theme(slug: "lasthorizon"))
    #expect(Marketplace.target(forLink: "github.com/hancore-linux/OMARCHY-lasthorizon-theme.git", in: c)
            == .theme(slug: "lasthorizon"))
    #expect(Marketplace.target(forLink: "https://github.com/someone/omarchy-new-theme/tree/main", in: c)
            == .github(GitHubRepo(owner: "someone", name: "omarchy-new-theme")))
    #expect(Marketplace.target(forLink: "https://github.com/HANCORE-linux/omarchy-lasthorizon-theme", in: nil)
            == .github(GitHubRepo(owner: "HANCORE-linux", name: "omarchy-lasthorizon-theme")))
}

@Test func otherLinksAreInvalidAndBlankIsEmpty() throws {
    let c = try catalog()
    #expect(Marketplace.target(forLink: "   ", in: c) == .empty)
    #expect(Marketplace.target(forLink: "hello there", in: c) == .invalid)
    #expect(Marketplace.target(forLink: "https://example.com/themes/kanso", in: c) == .invalid)
    #expect(Marketplace.target(forLink: "https://themes.omarchy.org/", in: c) == .invalid)
    #expect(Marketplace.target(forLink: "https://github.com/onlyowner", in: c) == .invalid)
}

@Test func catalogWallpapersHaveUniqueNamesAndCommitURLs() throws {
    let t = try #require(try catalog().theme(slug: "bare"))
    let w = t.wallpapers
    #expect(w.map(\.path) == ["backgrounds/D.PNG", "backgrounds/a b.jpg"])
    #expect(w.map(\.name) == ["D.PNG", "a b.jpg"])
    #expect(w[1].url == ThemeInstaller.rawURL(t.repo, ref: t.commit, path: "backgrounds/a b.jpg"))
    #expect(w[1].url.absoluteString.hasSuffix("/\(t.commit)/backgrounds/a%20b.jpg"))
}

@Test func catalogWallpaperNamesThatDifferOnlyInCaseAreNumbered() {
    let names = CatalogWallpaper.list(repo: GitHubRepo(owner: "o", name: "r"), commit: "c",
                                      paths: ["backgrounds/Sun.jpg", "backgrounds/sun.jpg", "backgrounds/.jpg"])
    #expect(names.map(\.name) == ["Sun.jpg", "sun-2.jpg", "jpg"])
}
