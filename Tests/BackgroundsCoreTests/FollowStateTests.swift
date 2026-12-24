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

    private func catalog(_ themes: CatalogTheme...) -> Catalog { Catalog(generatedAt: nil, themes: themes) }

    @Test func firstLoadMarksEverythingKnown() {
        var f = FollowState()
        let c = catalog(ct("one", author: "Ann"))
        f.noteLoad(c)
        f.follows.insert("ann")
        #expect(f.newFromFollowed(c).isEmpty)
        #expect(f.known == ["one"])
    }

    @Test func themesListedBeforeFollowAreNotNew() {
        var f = FollowState()
        let c = catalog(ct("one", author: "Ann"))
        f.follow("Ann", catalog: c)
        #expect(f.known == ["one"])
        #expect(f.newFromFollowed(c).isEmpty)
    }

    @Test func laterThemeByFollowedArtistIsNew() {
        var f = FollowState()
        let c1 = catalog(ct("one", author: "Ann"))
        f.noteLoad(c1)
        f.follow("Ann", catalog: c1)
        let c2 = catalog(ct("one", author: "Ann"), ct("two", author: "Ann"))
        f.noteLoad(c2)
        #expect(f.newFromFollowed(c2).map(\.slug) == ["two"])
    }

    @Test func themeByUnfollowedArtistIsNotNew() {
        var f = FollowState()
        let c1 = catalog(ct("one", author: "Ann"))
        f.noteLoad(c1)
        f.follow("Ann", catalog: c1)
        let c2 = catalog(ct("one", author: "Ann"), ct("two", author: "Bob"))
        f.noteLoad(c2)
        #expect(f.newFromFollowed(c2).isEmpty)
    }

    @Test func followIsCaseInsensitive() {
        var f = FollowState()
        let c1 = catalog(ct("one", author: "Ann"))
        f.follow("ANN", catalog: c1)
        #expect(f.isFollowing("ann"))
        #expect(f.isFollowing("Ann"))
        let c2 = catalog(ct("one", author: "Ann"), ct("two", author: "aNN"))
        f.noteLoad(c2)
        #expect(f.newFromFollowed(c2).map(\.slug) == ["two"])
    }

    @Test func markSeenClearsNew() {
        var f = FollowState()
        let c1 = catalog(ct("one", author: "Ann"))
        f.follow("Ann", catalog: c1)
        let c2 = catalog(ct("one", author: "Ann"), ct("two", author: "Ann"))
        f.noteLoad(c2)
        #expect(f.newFromFollowed(c2).count == 1)
        f.markSeen(["two"])
        #expect(f.newFromFollowed(c2).isEmpty)
    }

    @Test func newestFirstThenByName() {
        var f = FollowState()
        f.follow("Ann", catalog: catalog())
        let c = catalog(ct("b", name: "Beta", author: "Ann", added: "2026-01-01"),
                        ct("a", name: "Alpha", author: "Ann", added: "2026-01-01"),
                        ct("n", name: "Newest", author: "Ann", added: "2026-02-01"))
        #expect(f.newFromFollowed(c).map(\.slug) == ["n", "a", "b"])
    }

    @Test func newFromFollowedIsEmptyWhileKnownIsNil() {
        var f = FollowState()
        f.follows = ["ann"]
        #expect(f.newFromFollowed(catalog(ct("one", author: "Ann"))).isEmpty)
    }

    @Test func takeUnannouncedReturnsEachThemeOnce() {
        var f = FollowState()
        f.follow("Ann", catalog: catalog())
        let c = catalog(ct("two", author: "Ann"))
        #expect(f.takeUnannounced(c).map(\.slug) == ["two"])
        #expect(f.takeUnannounced(c).isEmpty)
        #expect(f.newFromFollowed(c).map(\.slug) == ["two"])
        #expect(f.announced == ["two"])
    }

    @Test func unfollowingLastArtistTurnsAlertsOff() {
        var f = FollowState()
        let c = catalog(ct("one", author: "Ann"))
        f.follow("Ann", catalog: c)
        f.follow("Bob", catalog: c)
        f.alerts = true
        f.unfollow("ann")
        #expect(f.alerts)
        #expect(!f.isFollowing("Ann"))
        f.unfollow("BOB")
        #expect(!f.alerts)
        #expect(f.known == ["one"])
    }

    @Test func alertTextVariants() {
        let a1 = ct("1", author: "Ann"), a2 = ct("2", author: "ann"), b = ct("3", author: "Bob"), c = ct("4", author: "Cy")
        #expect(FollowState.alertText(for: [a1]) == "New theme from Ann")
        #expect(FollowState.alertText(for: [a1, a2]) == "2 new themes from Ann")
        #expect(FollowState.alertText(for: [a1, b, a2]) == "3 new themes from Ann and Bob")
        #expect(FollowState.alertText(for: [a1, b, c, a2]) == "4 new themes from Ann and 2 others")
        #expect(FollowState.alertText(for: []) == "")
    }

    @Test func followingAnotherArtistKeepsOthersNewThemes() {
        var f = FollowState()
        let c1 = catalog(ct("a1", author: "Ann"))
        f.noteLoad(c1)
        f.follow("Ann", catalog: c1)
        let c2 = catalog(ct("a1", author: "Ann"), ct("a2", author: "Ann"), ct("b1", author: "Bob"))
        f.noteLoad(c2)
        f.follow("Bob", catalog: c2)
        #expect(f.newFromFollowed(c2).map(\.slug) == ["a2"])
    }

    @Test func decodesStateSavedByTask11() throws {
        let f = try JSONDecoder().decode(FollowState.self, from: Data(#"{"bookmarks":["a"]}"#.utf8))
        #expect(f.bookmarks == ["a"])
        #expect(f.follows.isEmpty)
        #expect(f.known == nil)
        #expect(f.announced.isEmpty)
        #expect(!f.alerts)
    }

    @Test func followingStateRoundTrips() throws {
        var f = FollowState()
        f.follow("Ann", catalog: catalog(ct("one", author: "Ann")))
        f.alerts = true
        f.announced = ["x"]
        #expect(try JSONDecoder().decode(FollowState.self, from: JSONEncoder().encode(f)) == f)
    }

    // MARK: Release alerts

    private func loaded(_ c: Catalog) -> CatalogLoad {
        CatalogLoad(catalog: c, metrics: [:], fromCacheAfterFailure: false, error: nil)
    }

    @Test func alertCandidatesAreNotMarkedAnnouncedUntilPosted() {
        var f = FollowState()
        f.follow("Ann", catalog: catalog(ct("a1", author: "Ann")))
        let c2 = catalog(ct("a1", author: "Ann"), ct("a2", author: "Ann"))
        #expect(f.alertCandidates(from: loaded(c2))?.map(\.slug) == ["a2"])
        #expect(f.announced.isEmpty)
        #expect(f.alertCandidates(from: loaded(c2))?.map(\.slug) == ["a2"])
    }

    @Test func firstAlertCheckFillsKnownAndOffersNothing() {
        var f = FollowState()
        f.follows = ["ann"]
        let c = catalog(ct("a1", author: "Ann"))
        #expect(f.alertCandidates(from: loaded(c))?.isEmpty == true)
        #expect(f.known == ["a1"])
    }

    @Test func failedAlertCheckMarksNothing() {
        var f = FollowState()
        f.follow("Ann", catalog: catalog(ct("a1", author: "Ann")))
        let before = f
        let stale = CatalogLoad(catalog: catalog(ct("a1", author: "Ann"), ct("a2", author: "Ann")), metrics: [:],
                                fromCacheAfterFailure: true, error: .network("offline"))
        #expect(f.alertCandidates(from: stale) == nil)
        #expect(f.alertCandidates(from: CatalogLoad(catalog: nil, metrics: [:], fromCacheAfterFailure: false,
                                                    error: .network("offline"))) == nil)
        #expect(f == before)
    }

    private func stateWithNewTheme() -> (FollowState, Catalog) {
        var f = FollowState()
        f.toggleBookmark("b")
        f.follow("Ann", catalog: catalog(ct("a1", author: "Ann")))
        return (f, catalog(ct("a1", author: "Ann"), ct("a2", author: "Ann")))
    }

    @Test func failedPostAnnouncesNothingAndOffersThemesAgain() throws {
        var (f, c) = stateWithNewTheme()
        let candidates = f.alertCandidates(from: loaded(c))
        let themes = try #require(candidates)
        let before = f
        f.recordPost(themes, posted: false)
        #expect(f == before)
        #expect(f.alertCandidates(from: loaded(c))?.map(\.slug) == ["a2"])
    }

    @Test func successfulPostAnnouncesAndKeepsEverythingElse() throws {
        var (f, c) = stateWithNewTheme()
        let candidates = f.alertCandidates(from: loaded(c))
        let themes = try #require(candidates)
        let before = f
        f.recordPost(themes, posted: true)
        #expect(f.announced == ["a2"])
        #expect(f.bookmarks == before.bookmarks)
        #expect(f.follows == before.follows)
        #expect(f.known == before.known)
        #expect(f.alerts == before.alerts)
        #expect(f.alertCandidates(from: loaded(c))?.isEmpty == true)
    }

    @Test func nextCheckWaitsSixHoursAfterSuccessAndAnHourAfterFailure() {
        #expect(ReleaseSchedule.nextDelay(succeeded: true) == 21600)
        #expect(ReleaseSchedule.nextDelay(succeeded: false) == 3600)
    }

    @Test func leavingFollowingMarksOnlyNewThemesThatWereShown() {
        var visit = FollowingVisit()
        visit.record(visible: [ct("a2"), ct("old")], new: ["a2", "a3"])
        visit.record(visible: [ct("a3")], new: ["a2", "a3"])
        #expect(visit.end() == ["a2", "a3"])
        #expect(visit.end().isEmpty)
    }

    @Test func leavingFollowingWithoutShowingAnythingMarksNothing() {
        var visit = FollowingVisit()
        visit.record(visible: [ct("old")], new: ["a2"])
        #expect(visit.end().isEmpty)
    }
}
