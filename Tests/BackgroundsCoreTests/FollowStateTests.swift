import Foundation
import Testing
@testable import BackgroundsCore

struct FollowStateTests {
    @Test func togglesBookmarks() {
        var f = FollowState()
        f.toggleBookmark("lasthorizon")
        f.toggleBookmark("dune")
        #expect(f.bookmarks == ["lasthorizon", "dune"])
        f.toggleBookmark("lasthorizon")
        #expect(f.bookmarks == ["dune"])
    }

    @Test func followStateDecodesFromEmptyJSON() throws {
        let f = try JSONDecoder().decode(FollowState.self, from: Data("{}".utf8))
        #expect(f == FollowState())
    }

    @Test func settingsStoreRoundTripsFollowState() {
        let d = UserDefaults(suiteName: "follow-\(UUID())")!
        let s = SettingsStore(defaults: d)
        #expect(s.follow == FollowState())
        var f = FollowState()
        f.toggleBookmark("lasthorizon")
        s.follow = f
        #expect(SettingsStore(defaults: d).follow == f)
        #expect(d.data(forKey: "discover.follow") != nil)
    }
}
