import Foundation
import Testing
@testable import BackgroundsCore

let pool6 = (1...6).map { "a/T/\($0).png" }

// MARK: - Engine

@Test func inOrderUpNextIsTheNextFewInOrder() {
    var rng = SplitMix64(state: 1)
    let s = RotationEngine.planned(RotationState(current: "a/T/5.png"), pool: pool6, mode: .inOrder, count: 3, rng: &rng)
    #expect(s.queue == ["a/T/6.png", "a/T/1.png", "a/T/2.png"])
}

@Test func shuffleUpNextIsDistinctAndNeverTheCurrentOrAlreadyShown() {
    var rng = SplitMix64(state: 7)
    let s = RotationEngine.planned(RotationState(current: "a/T/1.png", shown: ["a/T/1.png", "a/T/2.png"]),
                                   pool: pool6, mode: .shuffle, count: 3, rng: &rng)
    #expect(s.queue.count == 3)
    #expect(Set(s.queue).count == 3)
    #expect(!s.queue.contains("a/T/1.png"))
    #expect(!s.queue.contains("a/T/2.png"))
}

@Test func upNextIsCappedBySmallPools() {
    var rng = SplitMix64(state: 3)
    let s = RotationEngine.planned(RotationState(current: "x/1.png"), pool: ["x/1.png", "x/2.png"], mode: .shuffle, count: 3, rng: &rng)
    #expect(s.queue == ["x/2.png"])
}

@Test func advanceTakesTheFirstPlannedPickAndRemembersHistory() {
    var rng = SplitMix64(state: 9)
    var s = RotationEngine.planned(RotationState(current: "a/T/1.png", shown: ["a/T/1.png"]), pool: pool6, mode: .shuffle, count: 3, rng: &rng)
    let planned = s.queue
    let (pick, ns) = RotationEngine.advance(s, pool: pool6, mode: .shuffle, rng: &rng)
    #expect(pick == planned[0])
    #expect(ns.queue == Array(planned.dropFirst()))
    #expect(ns.history == ["a/T/1.png"])
    #expect(ns.shown.contains(planned[0]))
    s = ns
}

@Test func backReturnsThePreviousAndRequeuesTheCurrent() {
    let s = RotationState(current: "a/T/3.png", shown: [], queue: ["a/T/4.png"], history: ["a/T/1.png", "a/T/2.png"])
    let (pick, ns) = RotationEngine.back(s, pool: pool6)
    #expect(pick == "a/T/2.png")
    #expect(ns.current == "a/T/2.png")
    #expect(ns.history == ["a/T/1.png"])
    #expect(ns.queue == ["a/T/3.png", "a/T/4.png"])
    #expect(RotationEngine.back(RotationState(current: "a/T/1.png"), pool: pool6).0 == nil)
}

@Test func jumpShowsAQueuedPickNow() {
    let s = RotationState(current: "a/T/1.png", shown: ["a/T/1.png"], queue: ["a/T/4.png", "a/T/2.png", "a/T/6.png"])
    let ns = RotationEngine.jump(s, to: "a/T/2.png")
    #expect(ns.current == "a/T/2.png")
    #expect(ns.queue == ["a/T/4.png", "a/T/6.png"])
    #expect(ns.history == ["a/T/1.png"])
    #expect(ns.shown.contains("a/T/2.png"))
}

@Test func historyIsBounded() {
    var s = RotationState(current: "a/T/1.png")
    for i in 0..<40 { s = RotationEngine.jump(s, to: "a/T/\(i % 6 + 1).png") }
    #expect(s.history.count <= RotationEngine.historyLimit)
}

@Test func reconcileDropsQueueAndHistoryOutsideThePool() {
    let s = RotationState(current: "a/T/1.png", shown: [], queue: ["gone/x.png", "a/T/2.png"], history: ["gone/y.png", "a/T/3.png"])
    let r = RotationEngine.reconcile(s, pool: pool6)
    #expect(r.queue == ["a/T/2.png"])
    #expect(r.history == ["a/T/3.png"])
}

@Test func stateSavedBeforeUpNextStillLoads() throws {
    let old = #"{"current":"a/T/1.png","shown":["a/T/1.png"],"nextChange":700000000}"#
    let s = try JSONDecoder().decode(RotationState.self, from: Data(old.utf8))
    #expect(s.current == "a/T/1.png")
    #expect(s.queue.isEmpty && s.history.isEmpty)
}

// MARK: - Controller

@MainActor func bigHarness(_ n: Int = 6) -> (RotationController, FakeSetter, URL) {
    let root = tempDir()
    for i in 1...n { writeImage(root.appendingPathComponent("a/T/\(i).png"), gray: CGFloat(i) / CGFloat(n + 1)) }
    let themes = LibraryScanner.scan(root: root, meta: MetaIndex.load(from: root.appendingPathComponent("none.json")),
                                     analyzer: ImageAnalyzer(cacheDir: tempDir()))
    let setter = FakeSetter()
    let c = RotationController(store: SettingsStore(defaults: UserDefaults(suiteName: "up-\(UUID())")!), setter: setter, root: root)
    c.update(themes: themes)
    c.setSelected(["a/T"])
    return (c, setter, root)
}

@MainActor @Test func controllerKeepsThreeUpNextAndNextFollowsThem() {
    let (c, setter, _) = bigHarness()
    c.start()
    #expect(c.upNext.count == 3)
    #expect(c.planned.count == 5)                        // a pool of six: everything but what's showing
    let planned = c.upNext
    c.next()
    #expect(c.current == planned[0])
    #expect(setter.urls.last?.path.hasSuffix(planned[0]) == true)
    #expect(Array(c.upNext.prefix(2)) == Array(planned.dropFirst()))
    #expect(c.upNext.count == 3)
}

@MainActor @Test func controllerPreviousAndJump() {
    let (c, setter, _) = bigHarness()
    c.start()
    let first = c.current!
    #expect(!c.canGoBack)
    c.next()
    #expect(c.canGoBack)
    c.previous()
    #expect(c.current == first)
    #expect(setter.urls.last?.path.hasSuffix(first) == true)
    let target = c.upNext[2]
    c.jump(to: target)
    #expect(c.current == target)
    #expect(!c.upNext.contains(target))
    #expect(c.upNext.count == 3)
    #expect(c.settings.running)   // jumping keeps rotating
}

@MainActor @Test func excludingAQueuedWallpaperDropsItFromUpNext() {
    let (c, _, _) = bigHarness()
    c.start()
    let victim = c.upNext[1]
    c.setExcluded(victim, true)
    #expect(!c.upNext.contains(victim))
    #expect(c.upNext.count == 3)
}

@MainActor @Test func changingModeReplansUpNext() {
    let (c, _, _) = bigHarness()
    c.setMode(.inOrder)
    c.start()
    let cur = c.current!
    let i = c.pool.firstIndex(of: cur)!
    #expect(c.upNext == (1...3).map { c.pool[(i + $0) % c.pool.count] })
}

@MainActor @Test func controllerPlansTwelveAheadForTheRotationDrawer() {
    let (c, _, _) = bigHarness(20)
    c.start()
    #expect(c.planned.count == 12)
    #expect(Array(c.planned.prefix(3)) == c.upNext)
    #expect(Set(c.planned).count == 12 && !c.planned.contains(c.current!))
    let plan = c.planned
    c.next()
    #expect(c.current == plan[0])
    #expect(Array(c.planned.prefix(11)) == Array(plan.dropFirst()))   // the plan holds; one more is added at the end
    c.jump(to: plan[5])
    #expect(c.current == plan[5])
    #expect(!c.planned.contains(plan[5]) && c.planned.count == 12)
}
