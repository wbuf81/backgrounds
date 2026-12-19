import Foundation
import Testing
@testable import BackgroundsCore

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Test func shuffleVisitsWholePoolBeforeRepeating() {
    var rng = SplitMix64(state: 42)
    let pool = ["a", "b", "c", "d", "e"]
    var s = RotationState(current: nil, shown: [], nextChange: nil)
    var picks: [String] = []
    for _ in 0..<5 { let (p, ns) = RotationEngine.advance(s, pool: pool, mode: .shuffle, rng: &rng); picks.append(p!); s = ns }
    #expect(Set(picks).count == 5)
    let (sixth, _) = RotationEngine.advance(s, pool: pool, mode: .shuffle, rng: &rng)
    #expect(sixth != picks[4])
}

@Test func shuffleSingleItemPool() {
    var rng = SplitMix64(state: 1)
    var s = RotationState(current: nil, shown: [], nextChange: nil)
    for _ in 0..<3 {
        let (p, ns) = RotationEngine.advance(s, pool: ["a"], mode: .shuffle, rng: &rng)
        #expect(p == "a"); s = ns
    }
}

@Test func emptyPoolReturnsNil() {
    var rng = SplitMix64(state: 1)
    let s = RotationState(current: "x", shown: ["x"], nextChange: nil)
    for mode in RotationMode.allCases {
        let (p, ns) = RotationEngine.advance(s, pool: [], mode: mode, rng: &rng)
        #expect(p == nil); #expect(ns == s)
    }
}

@Test func inOrderWraps() {
    var rng = SplitMix64(state: 1)
    let (p, _) = RotationEngine.advance(RotationState(current: "c", shown: [], nextChange: nil),
                                        pool: ["a", "b", "c"], mode: .inOrder, rng: &rng)
    #expect(p == "a")
}

@Test func inOrderContinuesAfterPoolChange() {
    var rng = SplitMix64(state: 1)
    let (p, _) = RotationEngine.advance(RotationState(current: "bjarneo/Nord/b.jpg", shown: [], nextChange: nil),
                                        pool: ["bjarneo/Nord/a.jpg", "bjarneo/Nord/c.jpg", "tc/X/1.png"],
                                        mode: .inOrder, rng: &rng)
    #expect(p == "bjarneo/Nord/c.jpg")
}

@Test func reconcileDropsRemovedThemes() {
    let s = RotationEngine.reconcile(RotationState(current: "x", shown: ["x", "y"], nextChange: nil), pool: ["y", "z"])
    #expect(s.shown == ["y"])
    #expect(s.current == "x")
}

@Test func poolOrderAndSelection() {
    let themes = LibraryScanner.scan(root: makeLibrary(), meta: fixtureMeta(), analyzer: ImageAnalyzer(cacheDir: tempDir()))
    let pool = RotationEngine.pool(themes: themes, selected: ["tcballard/Rosé Thing", "bjarneo/Nord", "gone/Deleted"])
    #expect(pool == ["bjarneo/Nord/a-6k.jpg", "bjarneo/Nord/b-6k.jpg", "tcballard/Rosé Thing/01-x.png"])
}

@Test func intervalLabels() {
    #expect(RotationInterval.min30.label == "Every 30 minutes")
    #expect(RotationInterval.allCases.map(\.label) ==
            ["Every 5 minutes", "Every 15 minutes", "Every 30 minutes", "Every hour", "Every day", "On login and wake"])
    #expect(RotationInterval.loginWake.nextChange(after: Date()) == nil)
}

@Test func isDueAfterLongSleep() {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    var s = RotationState(current: "a", shown: [], nextChange: t0.addingTimeInterval(1800))
    let now = t0.addingTimeInterval(10_000)
    #expect(RotationEngine.isDue(s, interval: .min30, now: now))
    s.nextChange = RotationInterval.min30.nextChange(after: now)
    #expect(!RotationEngine.isDue(s, interval: .min30, now: now))
    #expect(!RotationEngine.isDue(RotationState(current: nil, shown: [], nextChange: nil), interval: .loginWake, now: now))
}
