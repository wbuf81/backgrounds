import Testing
@testable import BackgroundsCore

struct ColorSearchTests {
    @Test func parsesHex() {
        #expect(ColorSearch.hex("#FF8800") == "#ff8800")
        #expect(ColorSearch.hex("#f80") == "#ff8800")
        #expect(ColorSearch.hex("ff8800") == "#ff8800")
        #expect(ColorSearch.hex("facade") == nil)     // letters only: a word
        #expect(ColorSearch.hex("#facade") == "#facade")
        #expect(ColorSearch.hex("dune") == nil)
        #expect(ColorSearch.hex("#12345") == nil)
        #expect(ColorSearch.hex("f80") == nil)        // bare short forms are never colors
        #expect(ColorSearch.hex("303") == nil)
    }

    @Test func mapsColorNames() {
        #expect(ColorSearch.hue("Teal") == "teal")
        #expect(ColorSearch.hue("cyan") == "teal")
        #expect(ColorSearch.hue("violet") == "purple")
        #expect(ColorSearch.hue("grey") == "gray")
        #expect(ColorSearch.hue("kanso") == nil)
    }

    @Test func okLabDistanceOrdersByLook() throws {
        let orange = "#ff8800"
        let near = try #require(ColorSearch.distance(orange, "#ff9020"))
        let far = try #require(ColorSearch.distance(orange, "#2040ff"))
        #expect(near < 0.1 && far > 0.4 && near < far)
        #expect(ColorSearch.distance(orange, orange) == 0)
        #expect(ColorSearch.distance("#FF8800", "#ff8800") == 0)
        #expect(ColorSearch.distance(orange, "nope") == nil)
        #expect(ColorSearch.distance(orange, "#2040ff") == ColorSearch.distance("#2040ff", orange))
    }

    @Test func findsTheFirstHexInAQuery() {
        #expect(ColorSearch.firstHex(in: "dark #FF8800 #00ff00") == "#ff8800")
        #expect(ColorSearch.firstHex(in: "  ff8800 ") == "#ff8800")
        #expect(ColorSearch.firstHex(in: "facade teal") == nil)
        #expect(ColorSearch.firstHex(in: "") == nil)
    }
}
