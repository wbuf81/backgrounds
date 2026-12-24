import Foundation
import Testing
@testable import BackgroundsCore

private let day: TimeInterval = 86_400
private let now = Date(timeIntervalSince1970: 1_799_971_200 + 43_200)

private func date(_ s: String) -> Date { try! Date(s, strategy: .iso8601.year().month().day()) }

func ct(_ slug: String, name: String? = nil, author: String = "a", light: Bool = false, hue: String = "blue",
        stars: Int = 0, added: String? = nil, pushed: String? = nil, wallpapers: Int = 1, tags: [String] = [],
        featured: Bool = false, accent: String? = nil, repo: GitHubRepo? = nil, commit: String = "c",
        paths: [String]? = nil) -> CatalogTheme {
    CatalogTheme(
        slug: slug, name: name ?? slug, repo: repo ?? GitHubRepo(owner: author, name: slug), author: author,
        description: "", license: nil, isLight: light, hue: hue,
        accent: accent, background: nil, foreground: nil, palette: [],
        wallpaperPaths: paths ?? (0..<wallpapers).map { "backgrounds/\($0).png" },
        hasVideo: false, totalBytes: 0, commit: commit, thumb: nil, preview: nil, placeholder: nil,
        stars: stars, added: added.map(date), pushed: pushed.map(date), tags: tags, featured: featured)
}

private func slugs(_ themes: [CatalogTheme]) -> [String] { themes.map(\.slug) }

struct DiscoverBrowseTests {
    @Test func searchMatchesEveryWordAcrossFields() {
        let a = ct("a", author: "HANCORE-linux", tags: ["dune"])
        let b = ct("b", author: "HANCORE-linux")
        let c = ct("c", tags: ["dune"])
        let all = [a, b, c]
        #expect(slugs(DiscoverOptions().apply(to: all, query: "hancore dune")) == ["a"])
        #expect(slugs(DiscoverOptions().apply(to: [ct("rose")], query: "rosé")) == ["rose"])
        #expect(slugs(DiscoverOptions().apply(to: [ct("x", name: "Rosé Pine")], query: "rose pine")) == ["x"])
    }

    @Test func sortsEachWay() {
        let list = [
            ct("a", name: "Alpha", stars: 5, added: "2026-01-01", pushed: "2026-03-01", wallpapers: 2),
            ct("b", name: "Bravo", stars: 50, added: "2026-05-01", pushed: "2026-01-01", wallpapers: 9),
            ct("c", name: "Charlie", stars: 20, added: "2026-03-01", pushed: "2026-05-01", wallpapers: 4),
            ct("d", name: "Delta", stars: 1, added: nil, pushed: nil, wallpapers: 7),
            ct("e", name: "Echo", stars: 10, added: "2026-04-01", pushed: "2026-04-01", wallpapers: 1),
        ]
        var ctx = DiscoverContext()
        ctx.metrics = ["a": .init(total: 100, week: 1, month: 0), "b": .init(total: 5, week: 2, month: 0),
                       "c": .init(total: 50, week: 3, month: 0), "d": .init(total: 80, week: 0, month: 0),
                       "e": .init(total: 70, week: 9, month: 0)]
        func order(_ s: DiscoverSort) -> [String] {
            var o = DiscoverOptions(); o.sort = s
            return slugs(o.apply(to: list, context: ctx))
        }
        #expect(order(.trending) == ["e", "c", "b", "a", "d"])
        #expect(order(.installs) == ["a", "d", "e", "c", "b"])
        #expect(order(.stars) == ["b", "c", "e", "a", "d"])
        #expect(order(.newest) == ["b", "e", "c", "a", "d"])
        #expect(order(.updated) == ["c", "e", "a", "b", "d"])
        #expect(order(.wallpapers) == ["b", "d", "c", "a", "e"])
        #expect(order(.name) == ["a", "b", "c", "d", "e"])

        var o = DiscoverOptions(); o.sort = .stars
        let ties = [ct("z", name: "Zed", stars: 3), ct("y", name: "Yak", stars: 3)]
        #expect(slugs(o.apply(to: ties)) == ["y", "z"])
    }

    @Test func trendingUsesWeekThenStars() {
        let list = [ct("a", stars: 1), ct("b", stars: 9), ct("c", stars: 5)]
        var ctx = DiscoverContext()
        ctx.metrics = ["a": .init(total: 0, week: 4, month: 0), "b": .init(total: 0, week: 4, month: 0), "c": .init(total: 0, week: 8, month: 0)]
        #expect(slugs(DiscoverOptions().apply(to: list, context: ctx)) == ["c", "b", "a"])
    }

    @Test func fallsBackToStarsWithoutMetrics() {
        var o = DiscoverOptions()
        for s in DiscoverSort.allCases {
            o.sort = s
            let expected: DiscoverSort = s.needsMetrics ? .stars : s
            #expect(o.effectiveSort(metrics: [:]) == expected)
            #expect(o.effectiveSort(metrics: ["a": .init(total: 1, week: 1, month: 0)]) == s)
        }
        #expect(DiscoverSort.trending.label == "Trending")
        #expect(DiscoverSort.updated.label == "Recently Updated")
    }

    @Test func offersMetricSortsOnlyWithMetrics() {
        #expect(DiscoverSort.offered(hasMetrics: true) == DiscoverSort.allCases)
        #expect(DiscoverSort.offered(hasMetrics: false) == [.stars, .newest, .updated, .wallpapers, .name])
    }

    @Test func filtersEachWay() {
        let n = now
        func ago(_ days: Int) -> String {
            let f = Date.ISO8601FormatStyle().year().month().day()
            return f.format(n.addingTimeInterval(-Double(days) * day))
        }
        let list = [
            ct("dark-blue", light: false, hue: "blue", added: ago(13), featured: true),
            ct("light-red", light: true, hue: "red", added: ago(15)),
            ct("undated", light: false, hue: "red"),
        ]
        var ctx = DiscoverContext()
        ctx.now = n
        ctx.inLibrary = ["dark-blue"]
        ctx.updates = ["light-red"]
        ctx.bookmarks = ["undated"]
        ctx.following = ["zed"]
        func run(_ edit: (inout DiscoverOptions) -> Void, _ items: [CatalogTheme] = list) -> Set<String> {
            var o = DiscoverOptions(); edit(&o)
            return Set(slugs(o.apply(to: items, context: ctx)))
        }
        #expect(run { $0.tone = .light } == ["light-red"])
        #expect(run { $0.tone = .dark } == ["dark-blue", "undated"])
        #expect(run { $0.hue = "red" } == ["light-red", "undated"])
        #expect(run { $0.featuredOnly = true } == ["dark-blue"])
        #expect(run { $0.newOnly = true } == ["dark-blue"])
        #expect(run { $0.presence = .inLibrary } == ["dark-blue"])
        #expect(run { $0.presence = .notInLibrary } == ["light-red", "undated"])
        #expect(run { $0.updatesOnly = true } == ["light-red"])
        #expect(run { $0.bookmarkedOnly = true } == ["undated"])
        let followed = list + [ct("z1", author: "Zed")]
        #expect(run({ $0.followingOnly = true }, followed) == ["z1"])
    }

    @Test func filtersCombineWithSearch() {
        let list = [ct("nord-dark", hue: "blue"), ct("nord-light", light: true, hue: "blue"), ct("gruv", hue: "blue")]
        var o = DiscoverOptions(); o.tone = .dark
        #expect(slugs(o.apply(to: list, query: "nord")) == ["nord-dark"])
    }

    @Test func clearFiltersKeepsSort() {
        var o = DiscoverOptions()
        #expect(o.activeFilterCount == 0)
        o.sort = .name
        o.tone = .dark; o.hue = "red"; o.featuredOnly = true; o.newOnly = true; o.updatesOnly = true
        o.bookmarkedOnly = true; o.followingOnly = true; o.presence = .inLibrary
        #expect(o.activeFilterCount == 8)
        o.clearFilters()
        #expect(o.activeFilterCount == 0)
        #expect(o.sort == .name)
    }

    @Test func optionsDecodeFromOlderJSON() throws {
        let o = try JSONDecoder().decode(DiscoverOptions.self, from: Data("{}".utf8))
        #expect(o == DiscoverOptions())
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        var changed = DiscoverOptions(); changed.sort = .newest
        store.discoverOptions = changed
        #expect(store.discoverOptions.sort == .newest)
    }

    @Test func hexSearchOrdersNearestFirstAndDropsFarColors() {
        let list = [ct("far", accent: "#2040ff"), ct("near", accent: "#ff9020"), ct("none"), ct("nearer", accent: "#ff8a05")]
        var o = DiscoverOptions(); o.sort = .name
        #expect(slugs(o.apply(to: list, query: "#ff8800")) == ["nearer", "near"])
        #expect(slugs(o.apply(to: list, query: "#ff8800 #2040ff")) == ["nearer", "near"])
        o.tone = .light
        #expect(o.apply(to: list, query: "#ff8800").isEmpty)
    }

    @Test func colorNameMatchesHueOrText() {
        let list = [ct("a", hue: "teal"), ct("b", name: "Cyan Dream", hue: "blue"), ct("c", hue: "red")]
        #expect(Set(slugs(DiscoverOptions().apply(to: list, query: "cyan"))) == ["a", "b"])
    }

    @Test func colorCombinesWithText() {
        let list = [ct("a", author: "hancore", accent: "#ff9020"), ct("b", accent: "#ff9020"),
                    ct("c", author: "hancore", accent: "#2040ff")]
        #expect(slugs(DiscoverOptions().apply(to: list, query: "#ff8800 hancore")) == ["a"])
    }

    @Test func facadeIsText() {
        let list = [ct("f", name: "Facade"), ct("g")]
        #expect(slugs(DiscoverOptions().apply(to: list, query: "facade")) == ["f"])
    }
}
