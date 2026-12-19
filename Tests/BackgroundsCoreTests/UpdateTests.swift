import Foundation
import Testing
@testable import BackgroundsCore

@Test func comparesVersionsNumerically() {
    #expect(AppVersion("1.10") > AppVersion("1.9"))
    #expect(AppVersion("v1.2") > AppVersion("1.1.9"))
    #expect(AppVersion("1.1") == AppVersion("1.1.0"))
    #expect(!(AppVersion("1.1") > AppVersion("v1.1")))
    #expect(AppVersion("2") > AppVersion("1.99"))
}

func releaseJSON(tag: String, draft: Bool = false, pre: Bool = false) -> Data {
    try! JSONSerialization.data(withJSONObject: [
        "tag_name": tag, "name": "Backgrounds \(tag)", "html_url": "https://github.com/wbuf81/backgrounds/releases/tag/\(tag)",
        "draft": draft, "prerelease": pre, "published_at": "2026-12-20T10:00:00Z",
        "body": "## What's new\n- Things",
        "assets": [["name": "Backgrounds-\(tag).zip",
                    "browser_download_url": "https://github.com/wbuf81/backgrounds/releases/download/\(tag)/Backgrounds.zip"]],
    ])
}

let latestURL = "https://api.github.com/repos/wbuf81/backgrounds/releases/latest"

@Test func findsANewerRelease() async throws {
    let f = FakeHTTP()
    f.routes[latestURL] = (200, [:], releaseJSON(tag: "v1.2"))
    let u = try await UpdateChecker(http: f).newer(than: "1.1")
    #expect(u?.version == "1.2")
    #expect(u?.page.absoluteString == "https://github.com/wbuf81/backgrounds/releases/tag/v1.2")
    #expect(u?.download?.absoluteString.hasSuffix("Backgrounds.zip") == true)
    #expect(u?.notes?.contains("What's new") == true)
}

@Test func sameOrOlderReleaseIsNoUpdate() async throws {
    let f = FakeHTTP()
    f.routes[latestURL] = (200, [:], releaseJSON(tag: "v1.1"))
    #expect(try await UpdateChecker(http: f).newer(than: "1.1") == nil)
    #expect(try await UpdateChecker(http: f).newer(than: "1.3") == nil)
}

@Test func draftsAndPrereleasesAreIgnored() async throws {
    let f = FakeHTTP()
    f.routes[latestURL] = (200, [:], releaseJSON(tag: "v9", pre: true))
    #expect(try await UpdateChecker(http: f).newer(than: "1.1") == nil)
}

@Test func noReleasesYetIsNoUpdate() async throws {
    #expect(try await UpdateChecker(http: FakeHTTP()).newer(than: "1.1") == nil)   // 404
}

@Test func networkErrorsAreThrown() async {
    let f = FakeHTTP()
    f.failing = [latestURL]
    await #expect(throws: InstallError.self) { _ = try await UpdateChecker(http: f).newer(than: "1.1") }
}
