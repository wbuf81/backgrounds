import Testing
import Foundation
@testable import BackgroundsCore

@Test func parsesCatalogEntry() throws {
    let c = try Catalog.parse(Data(contentsOf: fixtureURL("catalog.json")))
    let t = try #require(c.theme(slug: "lasthorizon"))
    #expect(t.name == "Last Horizon")
    #expect(t.repo == GitHubRepo(owner: "HANCORE-linux", name: "omarchy-lasthorizon-theme"))
    #expect(t.author == "HANCORE-linux")
    #expect(!t.isLight && t.hue == "red" && t.accent == "#b59790")
    #expect(t.wallpaperPaths == ["backgrounds/BG1.jpeg", "backgrounds/BG2.png", "backgrounds/BG3.jpg", "backgrounds/BG4.png"])
    #expect(t.commit == "6b82372a901cb69d0c1ac7e3326c53abd9b374cd")
    #expect(t.thumb?.absoluteString.hasSuffix("/480.webp") == true)
    #expect(t.page.absoluteString == "https://themes.omarchy.org/themes/lasthorizon")
    #expect(c.theme(slug: "aqua")?.isLight == true)
}

@Test func hidesArchivedVideoOnlyAndBrokenThemes() throws {
    let c = try Catalog.parse(Data(contentsOf: fixtureURL("catalog.json")))
    #expect(c.theme(slug: "gone") == nil)        // archived
    #expect(c.theme(slug: "black-hole") == nil)  // only an mp4
    #expect(c.theme(slug: "broken") == nil)      // wrong type; the rest still loads
    #expect(c.themes.count == 6)                 // lasthorizon, kanso, 01, aqua, bare, plain-http-preview
}

@Test func dropsEntriesWhoseRepoCommitOrSlugIsUnsafe() throws {
    let c = try Catalog.parse(Data(contentsOf: fixtureURL("catalog.json")))
    for slug in ["dot-dot-owner", "dot-owner", "dot-dot-name", "underscore-owner", "short-commit", "path-commit",
                 "bad/slug", ".."] {
        #expect(c.theme(slug: slug) == nil, "\(slug)")
    }
    #expect(c.themes.allSatisfy { ThemeUpdates.isValidCommit($0.commit) })
}

@Test func keepsOnlyHTTPSPreviewImages() throws {
    let t = try #require(try Catalog.parse(Data(contentsOf: fixtureURL("catalog.json"))).theme(slug: "plain-http-preview"))
    #expect(t.thumb == nil && t.preview == nil)
}

@Test func toleratesMissingOptionalFieldsAndFiltersWallpapers() throws {
    let t = try #require(try Catalog.parse(Data(contentsOf: fixtureURL("catalog.json"))).theme(slug: "bare"))
    #expect(t.wallpaperPaths == ["backgrounds/D.PNG", "backgrounds/a b.jpg"])
    #expect(t.description == "" && t.stars == 0 && t.tags.isEmpty && t.thumb == nil && t.added == nil)
}

@Test func rejectsUnknownSchemaAndGarbage() {
    #expect(throws: CatalogError.unsupportedSchema(2)) { try Catalog.parse(Data(#"{"schema_version":2,"themes":[]}"#.utf8)) }
    #expect(throws: CatalogError.invalid) { try Catalog.parse(Data("<html>".utf8)) }
}

@Test func parsesMetrics() throws {
    let m = Catalog.parseMetrics(try Data(contentsOf: fixtureURL("metrics.json")))
    #expect(m["kanso"] == InstallMetrics(total: 9, week: 2, month: 5))
    #expect(Catalog.parseMetrics(Data("nope".utf8)).isEmpty)
}

@Test func aThemeListThatIsMissingMistypedOrAllUnreadableIsInvalid() {
    for bad in [#"{"schema_version":1}"#, #"{"schema_version":1,"themes":"x"}"#, #"{"schema_version":1,"themes":{}}"#,
                #"{"schema_version":1,"themes":[{"slug":1},{"title":"renamed"}]}"#] {
        #expect(throws: CatalogError.invalid, "\(bad)") { try Catalog.parse(Data(bad.utf8)) }
    }
    // An unsupported schema is still reported as such, whatever its theme list looks like.
    #expect(throws: CatalogError.unsupportedSchema(2)) { try Catalog.parse(Data(#"{"schema_version":2}"#.utf8)) }
    // An empty list is a valid, empty catalog.
    #expect((try? Catalog.parse(Data(#"{"schema_version":1,"themes":[]}"#.utf8)))?.themes.isEmpty == true)
}

@Test func aRetypedOptionalFieldDropsOnlyThatField() throws {
    let json = """
    {"schema_version":1,"themes":[{"slug":"t","name":"T","repo":"https://github.com/o/t",
      "commit":"0123456789abcdef0123456789abcdef01234567","installed_files":["backgrounds/a.png"],
      "stars":"41","tags":"dark","featured":"yes","author":"o","backgrounds":{"total_bytes":"big","has_video":true},
      "preview":{"thumb":5,"src":"https://cdn.example.com/p.webp"}}]}
    """
    let t = try #require(try Catalog.parse(Data(json.utf8)).theme(slug: "t"))
    #expect(t.stars == 0 && t.tags.isEmpty && !t.featured && t.author == "o")
    #expect(t.hasVideo && t.totalBytes == 0)
    #expect(t.thumb == nil && t.preview?.absoluteString == "https://cdn.example.com/p.webp")
}

@Test func aDuplicateSlugKeepsTheFirstEntry() throws {
    func entry(_ name: String) -> String {
        #"{"slug":"dup","name":"\#(name)","repo":"https://github.com/o/\#(name)","commit":"0123456789abcdef0123456789abcdef01234567","installed_files":["backgrounds/a.png"]}"#
    }
    let c = try Catalog.parse(Data(#"{"schema_version":1,"themes":[\#(entry("first")),\#(entry("second"))]}"#.utf8))
    #expect(c.themes.map(\.name) == ["first"])
}
