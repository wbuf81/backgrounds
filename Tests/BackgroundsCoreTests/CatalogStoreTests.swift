import Testing
import Foundation
@testable import BackgroundsCore

private func schema2() -> Data { Data(#"{"schema_version":2,"themes":[]}"#.utf8) }

private func setup(etag: String = "\"v1\"") -> (CatalogStore, FakeHTTP, Clock) {
    let fake = FakeHTTP()
    fake.routes[CatalogStore.catalogURL.absoluteString] = (200, ["ETag": etag], try! Data(contentsOf: fixtureURL("catalog.json")))
    fake.routes[CatalogStore.metricsURL.absoluteString] = (200, [:], try! Data(contentsOf: fixtureURL("metrics.json")))
    let clock = Clock()
    return (CatalogStore(cacheDir: tempDir(), http: fake, now: { clock.now }), fake, clock)
}

@Test func fetchesAndCachesCatalog() async {
    let (store, fake, _) = setup()
    let first = await store.load()
    #expect(first.catalog?.themes.isEmpty == false)
    #expect(!first.metrics.isEmpty)
    #expect(first.error == nil && first.fromCacheAfterFailure == false)
    #expect(Set(fake.requested) == [CatalogStore.catalogURL.absoluteString, CatalogStore.metricsURL.absoluteString])
    let second = await store.load()
    #expect(second == first)
    #expect(fake.requests.count == 2)
    #expect(await store.cached() == first)
}

@Test func refetchesWhenStaleWithETag() async {
    let (store, fake, clock) = setup(etag: "\"abc\"")
    let first = await store.load()
    clock.now += 21601
    fake.routes[CatalogStore.catalogURL.absoluteString] = (304, [:], Data())
    let second = await store.load()
    #expect(second.catalog == first.catalog)
    #expect(second.error == nil)
    let catalogRequests = fake.requests.filter { $0.url == CatalogStore.catalogURL.absoluteString }
    #expect(catalogRequests.count == 2)
    #expect(catalogRequests[0].headers["If-None-Match"] == nil)
    #expect(catalogRequests[1].headers["If-None-Match"] == "\"abc\"")
    // The 304 reset the age: no further request.
    let count = fake.requests.count
    clock.now += 100
    _ = await store.load()
    #expect(fake.requests.count == count)
}

@Test func forceRefetchesRegardlessOfAge() async {
    let (store, fake, _) = setup()
    _ = await store.load()
    _ = await store.load(force: true)
    #expect(fake.requests.count == 4)
}

@Test func fallsBackToCacheWhenOffline() async {
    let (store, fake, clock) = setup()
    let first = await store.load()
    clock.now += 21601
    fake.failing = [CatalogStore.catalogURL.absoluteString, CatalogStore.metricsURL.absoluteString]
    let again = await store.load()
    #expect(again.fromCacheAfterFailure)
    #expect(again.catalog == first.catalog)
    #expect(again.metrics == first.metrics)
    guard case .network = again.error else { Issue.record("expected a network error, got \(String(describing: again.error))"); return }
}

@Test func reportsErrorWithNoCache() async {
    let (store, fake, _) = setup()
    fake.failing = [CatalogStore.catalogURL.absoluteString]
    let result = await store.load()
    #expect(result.catalog == nil)
    #expect(result.error != nil)
    #expect(result.fromCacheAfterFailure == false)
}

@Test func unsupportedSchemaDoesNotReplaceGoodCache() async {
    let (store, fake, clock) = setup()
    let first = await store.load()
    clock.now += 21601
    fake.routes[CatalogStore.catalogURL.absoluteString] = (200, [:], schema2())
    let again = await store.load()
    #expect(again.catalog == first.catalog)
    #expect(again.error == .unsupportedSchema(2))
    #expect(await store.cached().catalog == first.catalog)
}

@Test func metricsFailureIsNotAnError() async {
    let (store, fake, _) = setup()
    fake.failing = [CatalogStore.metricsURL.absoluteString]
    let result = await store.load()
    #expect(result.catalog != nil)
    #expect(result.metrics.isEmpty)
    #expect(result.error == nil)
    #expect(result.fromCacheAfterFailure == false)
}

@Test func remoteFileCacheDownloadsOnce() async throws {
    let fake = FakeHTTP()
    let url = URL(string: "https://example.com/a.png")!
    fake.routes[url.absoluteString] = (200, [:], Data("hello".utf8))
    let dir = tempDir()
    let cache = RemoteFileCache(dir: dir, http: fake)
    async let a = cache.file(for: url, key: "k1")
    async let b = cache.file(for: url, key: "k1")
    let (fa, fb) = try await (a, b)
    #expect(fa == fb)
    #expect(try Data(contentsOf: fa) == Data("hello".utf8))
    #expect(try await cache.file(for: url, key: "k1") == fa)
    #expect(fake.requests.count == 1)

    let missing = URL(string: "https://example.com/missing.png")!
    await #expect(throws: InstallError.notFound) { _ = try await cache.file(for: missing, key: "k2") }
    #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("k2").path))
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() == ["k1"])

    await #expect(throws: InstallError.self) { _ = try await cache.file(for: url, key: "../x") }
    await #expect(throws: InstallError.self) { _ = try await cache.file(for: url, key: "a/b") }
}

@Test func remoteFileCacheKeysArePlainVisibleNames() async throws {
    #expect(RemoteFileCache.isValidKey("slug-0123-a..b.jpg"))
    for bad in ["", ".", "..", ".hidden", "../x", "a/b"] { #expect(!RemoteFileCache.isValidKey(bad), "\(bad)") }
    let fake = FakeHTTP()
    let url = URL(string: "https://example.com/a.png")!
    fake.routes[url.absoluteString] = (200, [:], Data("hello".utf8))
    let cache = RemoteFileCache(dir: tempDir(), http: fake)
    #expect(try Data(contentsOf: try await cache.file(for: url, key: "a..b.jpg")) == Data("hello".utf8))
    await #expect(throws: InstallError.self) { _ = try await cache.file(for: url, key: ".") }
    await #expect(throws: InstallError.self) { _ = try await cache.file(for: url, key: ".x") }
}
