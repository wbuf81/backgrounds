import Foundation
import Testing
@testable import BackgroundsCore

func fixtureURL(_ name: String) -> URL {
    Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!
}

@Test func metaLooksUpBjarneoByNormalizedName() throws {
    let idx = try MetaIndex(data: Data(contentsOf: fixtureURL("themes.json")))
    let m = idx.meta(source: "bjarneo", folder: "Rosé Pine Dawn")
    #expect(m != nil)
    #expect(m?.light == true)
}

@Test func metaLooksUpOtherSourcesByFolder() throws {
    let idx = try MetaIndex(data: Data(contentsOf: fixtureURL("themes.json")))
    #expect(idx.meta(source: "tcballard", folder: "Bluechip")?.repo?.absoluteString
            == "https://github.com/tcballard/omarchy-theme-bluechip")
}

@Test func missingMetaFileIsEmptyIndex() {
    let idx = MetaIndex.load(from: URL(fileURLWithPath: "/nonexistent/themes.json"))
    #expect(idx.meta(source: "bjarneo", folder: "Nord") == nil)
}

@Test func oneBadEntryBlanksOnlyItself() throws {
    let json = #"{"s": {"Good": {"display": "Good"}, "Bad": {"colors": "not a list"}}, "weird": "text", "t": {"X": {"light": true}}}"#
    let idx = try MetaIndex(data: Data(json.utf8))
    #expect(idx.meta(source: "s", folder: "Good")?.display == "Good")
    #expect(idx.meta(source: "s", folder: "Bad") == nil)
    #expect(idx.meta(source: "t", folder: "X")?.light == true)
}
