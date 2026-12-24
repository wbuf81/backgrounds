# Native Discover Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the Discover web view with a native grid built from the marketplace catalog, with search, sort, filters, color search, theme updates, bookmarks, following and release alerts.

**Architecture:** All logic goes in `BackgroundsCore` as value types and actors with an injected `HTTPClient`, tested with Swift Testing. The app target gets thin SwiftUI views and one `DiscoverModel` that holds the loaded catalog and user state. Install records are added to `themes.json` as optional fields, so old libraries keep loading.

**Tech Stack:** Swift 6.2, SwiftUI, macOS 26, Swift Testing (`@Test`, `#expect`), ImageIO, CryptoKit (SHA-1 for git blob hashes), UserNotifications. No new package dependencies.

**Spec:** `docs/2026-12-24-native-discover-design.md`. Read it first; this plan does not repeat its behaviour rules.

## Global Constraints

- Work on a branch named `native-discover`, one commit per task. Never commit to `main`.
- Catalog: `https://cdn.themes.omarchy.org/v1/catalog.json`. Metrics: `https://themes.omarchy.org/api/metrics.json`. Supported `schema_version`: `1`.
- Catalog and metrics are stale after six hours (`21600` s). Release alert retry after a failure: one hour (`3600` s).
- A theme's wallpapers: `installed_files` matching `^backgrounds/[^/]+\.(jpg|jpeg|png|webp)$`, case-insensitive. Never anything in a sub-folder, never video.
- Downloads come from `https://raw.githubusercontent.com/<owner>/<repo>/<commit>/<path>` with each path component percent-encoded. Catalog installs make no `api.github.com` call.
- Never request `/v1/themes/<slug>.json`.
- User-Agent stays `Backgrounds-macOS`. No other header identifies the user.
- Only themes with a recorded `slug`, or `discover: true`, can be updated. Under source `bjarneo` the `discover` mark alone is not enough (its `themes.json` keys cannot be mapped back to a folder); a `bjarneo` theme has a slug only when its entry's `folder` names its exact folder. (Changed in the final fix wave, C-3/I-2.)
- Wallpapers auto-load on a Discover theme page when `backgrounds.total_bytes <= 40_000_000`.
- "New" filter: `added_at` within the last 14 days.
- The app contacts the marketplace in the background only while release alerts are on.
- New `themes.json` fields are optional when decoding.
- Run all tests with `swift test`; one test with `swift test --filter <testName>`. Build the app with `INSTALL=0 scripts/build.sh`.
- Follow the existing style: `Palette` colors, `PanelButtonStyle`, `IconButtonStyle`, `Seg`, sentence-case copy in the app's voice.

## Review Focus

Each line is pinned by a test in the task named.

1. One catalog entry with a missing or wrongly typed field: the rest of the catalog still loads and only that theme is dropped. (Task 1)
2. A wallpaper path with spaces, non-ASCII characters, `%`, `#`, a leading dot, or `..`: it downloads from a correctly encoded URL and lands inside the theme folder under a safe visible name, or is skipped; it never writes outside the folder. (Task 3)
3. A bare six-letter word that is also valid hex (`facade`, `decade`, `beaded`): it is treated as text. Bare hex counts as a color only when it contains a digit; with `#` it always does. (Task 7)
4. The same repo present twice in the library (a hand-added folder and a Discover folder): "In library" resolves to the Discover one, and only that one is updatable. (Task 9)
5. An update that fails part-way (network drop, folder removed, disk full): the theme folder and its `themes.json` entry are exactly as before. (Task 10)

## File Structure

`Sources/BackgroundsCore/`

| File | Responsibility |
| --- | --- |
| `Catalog.swift` (new) | `Catalog`, `CatalogTheme`, `InstallMetrics`, parsing |
| `CatalogStore.swift` (new) | Fetch, ETag, disk cache, staleness |
| `RemoteFileCache.swift` (new) | Download-once cache of remote images |
| `DiscoverBrowse.swift` (new) | `DiscoverSort`, `DiscoverOptions`, `DiscoverContext`, search/sort/filter |
| `ColorSearch.swift` (new) | Hex parsing, OKLab distance, hue names |
| `FollowState.swift` (new) | Bookmarks, follows, known/announced slugs, alert setting |
| `ThemeUpdates.swift` (new) | Linking library themes to the catalog, update detection, adoption, applying |
| `ThemeInstaller.swift` | Install from a catalog entry at its commit; `gitBlobSHA`; `HTTPClient` headers |
| `ThemeMeta.swift`, `Library.swift` | New optional fields carried from `themes.json` onto `Theme` |
| `Marketplace.swift` | HTML scraping removed; `GitHubRepo`, `ThemeListing`, `themeSlug`, `ThemeColors` stay |
| `Settings.swift` | Store `DiscoverOptions` and `FollowState` |

`Sources/Backgrounds/`

| File | Responsibility |
| --- | --- |
| `Discover/DiscoverModel.swift` (rewritten) | Catalog load state, options, per-theme install/update state, navigation |
| `Discover/DiscoverView.swift` (rewritten) | Grid, notices, empty and error states |
| `Discover/DiscoverCard.swift` (new) | One tile |
| `Discover/DiscoverThemeView.swift` (new) | Theme page: preview, wallpapers, sidebar, actions |
| `Discover/RemoteImage.swift` (new) | View that shows a cached remote image; remote wallpaper viewer |
| `Discover/ReleaseAlerts.swift` (new) | Six-hourly check and notifications |
| `Gallery/HeaderBar.swift` | Discover search, sort, filter, refresh, link box |
| `Gallery/ThemeCard.swift`, `Detail/ThemeDetailView.swift`, `Detail/AboutPanel.swift` | Update badge and button; Follow |
| `AppModel.swift`, `ContentView.swift`, `SettingsView.swift` | Wiring, back/Esc in Discover, alert switch |

---

### Task 1: Catalog parsing

**Files:**
- Create: `Sources/BackgroundsCore/Catalog.swift`
- Create: `Tests/BackgroundsCoreTests/Fixtures/catalog.json`, `Tests/BackgroundsCoreTests/Fixtures/metrics.json`
- Test: `Tests/BackgroundsCoreTests/CatalogTests.swift`

**Interfaces:**
- Produces:

```swift
public struct InstallMetrics: Codable, Equatable, Sendable { public let total: Int, week: Int, month: Int }

public struct CatalogTheme: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { slug }
    public let slug: String, name: String
    public let repo: GitHubRepo
    public let author: String            // author.login
    public let description: String       // "" when absent
    public let license: String?
    public let isLight: Bool             // mode == "light"
    public let hue: String               // "" when absent
    public let accent: String?, background: String?, foreground: String?   // lowercase "#rrggbb"
    public let palette: [String]         // accent, background, foreground, then red…cyan, de-duplicated
    public let wallpaperPaths: [String]  // per Global Constraints, sorted
    public let hasVideo: Bool
    public let totalBytes: Int
    public let commit: String
    public let thumb: URL?, preview: URL?
    public let placeholder: String?
    public let stars: Int
    public let added: Date?, pushed: Date?   // added_at "yyyy-MM-dd" (UTC), pushed_at ISO 8601
    public let tags: [String]
    public let featured: Bool
    public var page: URL { get }         // https://themes.omarchy.org/themes/<slug>
    public var listing: ThemeListing { get }   // name, author, page, blurb = description
}

public enum CatalogError: Error, Equatable, Sendable { case unsupportedSchema(Int), invalid, network(String) }

public struct Catalog: Equatable, Sendable {
    public let generatedAt: Date?
    public let themes: [CatalogTheme]              // visible themes only
    public static func parse(_ data: Data) throws -> Catalog          // throws CatalogError
    public static func parseMetrics(_ data: Data) -> [String: InstallMetrics]   // [:] on any failure
    public func theme(slug: String) -> CatalogTheme?
    public func themes(by author: String) -> [CatalogTheme]           // case-insensitive
}
```

- [ ] **Step 1: Build the fixtures.** From the live catalog, keep the entries with slugs `lasthorizon`, `kanso`, `01`, `aqua`, `black-hole` unchanged, then add by hand: a copy of `kanso` with slug `gone` and `"archived": true`; an entry `{"slug": "broken", "name": 7}`; an entry with slug `bare` that has only `slug`, `name`, `repo`, `commit` and `installed_files: ["backgrounds/a b.jpg", "backgrounds/intros/x.png", "backgrounds/c.GIF", "backgrounds/D.PNG"]`. Keep `schema_version`, `generated_at`, `collections`. For `metrics.json` keep the live file's `lasthorizon` entry and add `"kanso": {"total": 9, "week": 2, "month": 5}`.

```bash
curl -s --compressed -A Backgrounds-macOS https://cdn.themes.omarchy.org/v1/catalog.json \
  | jq '.themes |= map(select(.slug | IN("lasthorizon","kanso","01","aqua","black-hole")))' \
  > Tests/BackgroundsCoreTests/Fixtures/catalog.json
```

- [ ] **Step 2: Write the failing tests**

```swift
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
    #expect(c.themes.count == 5)                 // lasthorizon, kanso, 01, aqua, bare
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
```

- [ ] **Step 3: Run `swift test --filter CatalogTests`.** Expected: does not compile, `Catalog` undefined.
- [ ] **Step 4: Implement `Catalog.swift`.** Decode the `themes` array one element at a time (a wrapper that catches each element's decoding error) so one bad entry drops only itself.
- [ ] **Step 5: Run `swift test --filter CatalogTests`.** Expected: PASS.
- [ ] **Step 6: Commit** `feat: parse the marketplace catalog`.

---

### Task 2: Catalog fetching and caching

**Files:**
- Modify: `Sources/BackgroundsCore/ThemeInstaller.swift` (`HTTPClient`, `URLSessionHTTPClient`)
- Create: `Sources/BackgroundsCore/CatalogStore.swift`, `Sources/BackgroundsCore/RemoteFileCache.swift`
- Modify: `Tests/BackgroundsCoreTests/InstallerTests.swift` (`FakeHTTP`)
- Test: `Tests/BackgroundsCoreTests/CatalogStoreTests.swift`

**Interfaces:**
- Consumes: `Catalog.parse`, `Catalog.parseMetrics`, `CatalogError`.
- Produces:

```swift
public protocol HTTPClient: Sendable {
    func get(_ url: URL, headers: [String: String]) async throws -> (Data, HTTPURLResponse)
}
extension HTTPClient { public func get(_ url: URL) async throws -> (Data, HTTPURLResponse) }   // headers: [:]

public struct CatalogLoad: Equatable, Sendable {
    public let catalog: Catalog?                    // nil only when there is no usable copy at all
    public let metrics: [String: InstallMetrics]
    public let fromCacheAfterFailure: Bool          // show the "couldn't refresh" notice
    public let error: CatalogError?
}

public actor CatalogStore {
    public static let catalogURL: URL, metricsURL: URL
    public init(cacheDir: URL, http: HTTPClient = URLSessionHTTPClient(), now: @escaping @Sendable () -> Date = Date.init)
    public func load(force: Bool = false) async -> CatalogLoad
    public func cached() -> CatalogLoad             // disk only, never the network
}

public actor RemoteFileCache {
    public init(dir: URL, http: HTTPClient = URLSessionHTTPClient())
    /// Downloads once into `dir/<key>`; concurrent calls for one key share a download. Throws InstallError.
    public func file(for url: URL, key: String) async throws -> URL
}
```

- [ ] **Step 1: Write the failing tests.** `FakeHTTP` gains `headers:` and records the headers of each request. Tests, each asserting on `CatalogLoad` and on `fake.requests`:
  - `fetchesAndCachesCatalog`: first `load()` hits both URLs; a second `load()` within six hours makes no request.
  - `refetchesWhenStaleWithETag`: advance `now` by 21601 s; the catalog request carries `If-None-Match` equal to the first response's `ETag`; a `304` returns the cached catalog and resets its age.
  - `forceRefetchesRegardlessOfAge`.
  - `fallsBackToCacheWhenOffline`: `fromCacheAfterFailure == true`, `catalog != nil`, `error == .network(…)`.
  - `reportsErrorWithNoCache`: `catalog == nil`, `error != nil`.
  - `unsupportedSchemaDoesNotReplaceGoodCache`: a schema-2 response after a good one keeps the good catalog and reports `.unsupportedSchema(2)`.
  - `metricsFailureIsNotAnError`: catalog loads, `metrics.isEmpty`, `error == nil`.
  - `remoteFileCacheDownloadsOnce`: two calls for one key make one request and return the same file; a `404` throws and leaves no file.
- [ ] **Step 2: Run `swift test --filter CatalogStoreTests`.** Expected: does not compile.
- [ ] **Step 3: Implement.** Store `catalog.json`, `metrics.json` and a small `state.json` (ETags, fetch times) in `cacheDir`, written atomically. Make `get(_:headers:)` the protocol requirement and `get(_:)` the extension.
- [ ] **Step 4: Run `swift test`.** Expected: PASS, including the existing installer tests.
- [ ] **Step 5: Commit** `feat: fetch and cache the catalog`.

---

### Task 3: Install from the catalog at its commit

**Files:**
- Modify: `Sources/BackgroundsCore/ThemeInstaller.swift`, `ThemeMeta.swift`, `Library.swift`
- Test: `Tests/BackgroundsCoreTests/InstallerTests.swift`, `LibraryTests.swift`

**Interfaces:**
- Consumes: `CatalogTheme`.
- Produces:

```swift
/// One wallpaper the catalog listed when the theme was added or updated.
public struct InstalledFile: Codable, Equatable, Hashable, Sendable {
    public var path: String        // "backgrounds/BG1.jpeg"
    public var sha: String?        // git blob hash; nil when never downloaded
    public var local: String?      // file name in the theme folder; nil = not kept
    public var adopted: Bool?      // true = on disk before records existed; never trashed
}
// ThemeMeta gains:  slug: String?, commit: String?, files: [InstalledFile]?
// Theme gains:      slug: String?, commit: String?, files: [InstalledFile]?   (copied by LibraryScanner)

public func gitBlobSHA(_ data: Data) -> String      // SHA-1 of "blob <count>\0" + data, lowercase hex

extension ThemeInstaller {
    /// Local file name for a repo path: last component, never empty, hidden or containing "/" or ":".
    public static func localName(for path: String, taken: Set<String>) -> String?
    public static func rawURL(_ repo: GitHubRepo, ref: String, path: String) -> URL
    /// Downloads `theme.wallpaperPaths` at `theme.commit`. No api.github.com request.
    @discardableResult
    public func install(_ theme: CatalogTheme, progress: (@Sendable (Int, Int) -> Void)? = nil) async throws -> URL
    public nonisolated func folder(for theme: CatalogTheme) -> URL
}
```

`localName` returns nil for a path with a `..` component or an empty name; strips leading dots; replaces `:` with `-`; when the name is in `taken`, appends `-2`, `-3`… before the extension.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func gitBlobSHAMatchesGit() {
    #expect(gitBlobSHA(Data()) == "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391")
    #expect(gitBlobSHA(Data("hello\n".utf8)) == "ce013625030ba8dba906f756967f9e9ca394464a")
}

@Test func rawURLPinsCommitAndEncodesPath() {
    let r = GitHubRepo(owner: "o", name: "r")
    #expect(ThemeInstaller.rawURL(r, ref: "abc123", path: "backgrounds/a b#1%.jpg").absoluteString
            == "https://raw.githubusercontent.com/o/r/abc123/backgrounds/a%20b%231%25.jpg")
    #expect(ThemeInstaller.rawURL(r, ref: "abc123", path: "backgrounds/日本.png").absoluteString.contains("%E6%97%A5%E6%9C%AC.png"))
}

@Test func localNamesAreSafe() {
    #expect(ThemeInstaller.localName(for: "backgrounds/a.jpg", taken: []) == "a.jpg")
    #expect(ThemeInstaller.localName(for: "backgrounds/.hidden.jpg", taken: []) == "hidden.jpg")
    #expect(ThemeInstaller.localName(for: "backgrounds/a:b.jpg", taken: []) == "a-b.jpg")
    #expect(ThemeInstaller.localName(for: "backgrounds/../../x.jpg", taken: []) == nil)
    #expect(ThemeInstaller.localName(for: "backgrounds/a.jpg", taken: ["a.jpg", "a-2.jpg"]) == "a-3.jpg")
}
```

Plus, with `FakeHTTP` serving images and a `CatalogTheme` built from the `lasthorizon` fixture entry:
  - `installsFromCatalogWithoutGitHubAPI`: every request host is `raw.githubusercontent.com`; every URL contains the fixture commit; four files land in `<root>/HANCORE-linux/Last Horizon/`.
  - `recordsSlugCommitAndFiles`: the `themes.json` entry has `slug == "lasthorizon"`, the commit, `discover == true`, `marketplace` = the theme page, `about` = the description, and four `files` whose `sha == gitBlobSHA(served bytes)` and `local` = the file name.
  - `recordsFilesNotKept`: one path serves HTML; its record has `local == nil`, `sha == gitBlobSHA(html)`; three images are installed.
  - `failedDownloadAddsNothing`: one path returns 500; `install` throws and the folder does not exist.
  - `oldThemesJSONStillLoads` (LibraryTests): the existing `themes.json` fixture decodes and `Theme.slug == nil`.
  - `scannerCarriesInstallRecords` (LibraryTests): after a catalog install, `LibraryScanner.scan` yields `slug`, `commit` and `files` on the theme.
- [ ] **Step 2: Run `swift test --filter InstallerTests`.** Expected: does not compile.
- [ ] **Step 3: Implement.** Share the download, staging and `themes.json` code with the existing `install(_ remote:)`; the catalog path differs only in where the file list and ref come from and in writing records. Palette still comes from the repo's `colors.toml`, fetched at the commit.
- [ ] **Step 4: Run `swift test`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: install themes from the catalog at their validated commit`.

---

### Task 4: Native Discover grid

**Files:**
- Rewrite: `Sources/Backgrounds/Discover/DiscoverModel.swift`, `DiscoverView.swift`
- Create: `Sources/Backgrounds/Discover/DiscoverCard.swift`, `RemoteImage.swift`
- Modify: `Sources/Backgrounds/AppModel.swift`, `ContentView.swift`, `Gallery/HeaderBar.swift`
- Modify: `Sources/BackgroundsCore/Marketplace.swift` (delete `listing(fromHTML:)` and `decodeEntities`)
- Delete: `Tests/BackgroundsCoreTests/Fixtures/marketplace-lasthorizon.html` and the two tests that use scraping (`readsListingFromMarketplacePage`, the live `kanso` test at `InstallerTests.swift:196`)

**Interfaces:**
- Consumes: `CatalogStore`, `RemoteFileCache`, `CatalogTheme`, `ThemeInstaller.install(_: CatalogTheme)`, `ThumbnailCache`.
- Produces:

```swift
@MainActor final class DiscoverModel: ObservableObject {
    enum Phase: Equatable { case loading, ready, failed(String), needsAppUpdate }
    enum Job: Equatable { case downloading(done: Int, total: Int), failed(String) }
    @Published private(set) var phase: Phase
    @Published private(set) var catalog: Catalog?
    @Published private(set) var metrics: [String: InstallMetrics]
    @Published private(set) var notice: String?          // "Couldn't refresh…" over a cached catalog
    @Published var path: [String]                        // [] = grid, [slug] = theme page
    @Published private(set) var jobs: [String: Job]      // by slug
    var visible: [CatalogTheme] { get }                  // Task 6 applies options; here: catalog order
    func appear()                                        // load if never loaded or stale
    func refresh()                                       // force
    func open(_ slug: String)
    func goBack() -> Bool
    func libraryKey(for theme: CatalogTheme) -> String?  // library theme with the same repo, else nil
    func add(_ theme: CatalogTheme)
    func cancel(_ slug: String)
    func showInLibrary(_ theme: CatalogTheme)
}

/// A remote image, downloaded once and downsampled; shows `placeholder` until it arrives.
struct RemoteImage: View { init(url: URL?, cacheKey: String, maxPixel: Int, placeholder: Color) }
```

`AppModel` gains `let catalogStore = CatalogStore(cacheDir: caches/"catalog")` and `let remoteFiles = RemoteFileCache(dir: caches/"remote")`. Cache key for a tile: `"<slug>-<commit>-480.webp"`.

- [ ] **Step 1: Delete the scraper, its fixture and its tests; run `swift test`.** Expected: PASS.
- [ ] **Step 2: Rewrite `DiscoverModel` and the views.** The grid is a `LazyVGrid` with the Library grid's column sizing. A tile shows the preview at 16:10, name, `author · N wallpapers · ★stars`, the accent/background/foreground swatches (`Swatches`), and a corner badge "In library" when `libraryKey(for:)` is non-nil. Clicking opens the theme page (Task 5 supplies it; until then push a placeholder). States: a spinner while loading; `failed` with Retry and "Open marketplace in browser"; `needsAppUpdate` with "Discover needs a newer version of Backgrounds" and the browser button; `notice` as a one-line bar with Retry.
- [ ] **Step 3: Wire navigation.** `ContentView` shows `DiscoverView`; `AppModel.goBack()` calls `discover.goBack()`; Esc goes back in Discover now that no web page needs it. The header shows `N themes` beside the title in Discover.
- [ ] **Step 4: Verify.** Run `swift build` (expected: no errors, no new warnings) and `swift test` (PASS). Then `INSTALL=0 scripts/build.sh && open dist/Backgrounds.app`, open Discover and check: about 1,000 tiles appear, previews fill in while scrolling, scrolling stays smooth, "In library" shows on Last Horizon, and with Wi-Fi off a relaunch still shows the cached grid with the notice.
- [ ] **Step 5: Commit** `feat: native Discover grid from the catalog; remove the web view`.

---

### Task 5: Discover theme page and adding

**Files:**
- Create: `Sources/Backgrounds/Discover/DiscoverThemeView.swift`
- Modify: `Sources/Backgrounds/Discover/RemoteImage.swift` (add `RemoteViewer`), `DiscoverModel.swift`, `DiscoverView.swift`, `Gallery/HeaderBar.swift`

**Interfaces:**
- Consumes: `DiscoverModel` from Task 4, `RemoteImage`, `ThemeInstaller.rawURL(_:ref:path:)`, `FlowLayout` and the section helpers' look from `AboutPanel`.
- Produces on `DiscoverModel`:

```swift
@Published var viewer: RemoteViewerState?        // struct { slug: String; index: Int }
func openLink(_ text: String)                    // the link box
@Published private(set) var linkState: LinkState // .idle, .checking, .ready(RemoteTheme), .installing(done,total), .installed(ThemeListing), .failed(String)
func addLinked()
```

- [ ] **Step 1: Build the page** as the spec's "Discover theme page" section describes: left column with the large preview (`preview`, cache key `"<slug>-<commit>-1200.webp"`, captioned "Desktop preview") then the wallpapers; right column a sidebar the width of `AboutPanel`. Wallpapers use `RemoteImage` with the raw URL at the commit and cache key `"<slug>-<commit>-<local name>"`, `maxPixel` 720. When `totalBytes > 40_000_000` show the button "Load wallpapers (about N MB)" instead, where N is `totalBytes` rounded to whole megabytes. Clicking a wallpaper sets `viewer`.
- [ ] **Step 2: Add `RemoteViewer`**: the same layout and keys as `ViewerView` (←/→ wrap, Esc or backdrop click closes), full-size image from the same cache, title and "i of n", no Set or Skip buttons. `AppModel.handleViewerKey` and `goBack` treat it like the local viewer.
- [ ] **Step 3: Actions.** Add to Backgrounds → progress bar with "Downloading i of n…" and Cancel → "In your library" with Show. Also "Open on marketplace" (`theme.page`) and "Open on GitHub" (`theme.repo.url`), both in the default browser. Author and tags are plain text for now (Task 8 makes them clickable). Show "Includes video, which Backgrounds doesn't download" when `hasVideo`.
- [ ] **Step 4: Link box.** A field "Paste a GitHub link" in the Discover header. `openLink`: a themes.omarchy.org theme URL (`Marketplace.themeSlug`) opens that slug's page when the catalog has it, otherwise opens the URL in the browser; a GitHub URL whose repo is in the catalog opens that theme's page; any other GitHub URL runs today's `inspect`/`install` path and shows its states in a bar at the bottom of the grid, reusing the old add bar's layout; anything else shows "Paste a themes.omarchy.org or GitHub link".
- [ ] **Step 5: Verify.** `swift build`, `swift test`, then in the built app: open Kanso, see the preview and its wallpapers, open one full screen and page with the arrow keys, add the theme, click Show and land on it in the Library; paste `https://github.com/HANCORE-linux/omarchy-lasthorizon-theme` and land on its native page; cancel a download part-way and confirm nothing was added.
- [ ] **Step 6: Commit** `feat: Discover theme page with real wallpapers and adding`.

---

### Task 6: Search, sort and filter logic

**Files:**
- Create: `Sources/BackgroundsCore/DiscoverBrowse.swift`
- Modify: `Sources/BackgroundsCore/Settings.swift`
- Test: `Tests/BackgroundsCoreTests/DiscoverBrowseTests.swift`

**Interfaces:**
- Consumes: `CatalogTheme`, `InstallMetrics`, `Tone` (existing).
- Produces:

```swift
public enum DiscoverSort: String, CaseIterable, Codable, Sendable {
    case trending, installs, stars, newest, updated, wallpapers, name
    public var label: String   // "Trending", "Most Installed", "Most Stars", "Newest", "Recently Updated", "Most Wallpapers", "Name"
    public var needsMetrics: Bool   // trending, installs
}

public enum LibraryPresence: String, Codable, Sendable { case any, inLibrary, notInLibrary }

public struct DiscoverContext: Sendable {
    public var inLibrary: Set<String> = []        // slugs
    public var updates: Set<String> = []
    public var bookmarks: Set<String> = []
    public var following: Set<String> = []        // lowercased author logins
    public var metrics: [String: InstallMetrics] = [:]
    public var now: Date = Date()
    public init()
}

public struct DiscoverOptions: Codable, Equatable, Sendable {
    public var sort: DiscoverSort = .trending
    public var tone: Tone = .all
    public var hue: String = ""                   // "" = any
    public var featuredOnly = false, newOnly = false, updatesOnly = false
    public var bookmarkedOnly = false, followingOnly = false
    public var presence: LibraryPresence = .any
    public init()
    public var activeFilterCount: Int { get }
    public mutating func clearFilters()           // keeps sort
    /// The sort actually used: `.stars` when `sort.needsMetrics` and metrics are empty.
    public func effectiveSort(metrics: [String: InstallMetrics]) -> DiscoverSort
    public func apply(to themes: [CatalogTheme], query: String = "", context: DiscoverContext = .init()) -> [CatalogTheme]
}
// SettingsStore gains: var discoverOptions: DiscoverOptions   (key "discover.browse")
```

Search: split the query on whitespace; every word must be a case- and diacritic-insensitive substring of `name + slug + author + tags + description + hue`. Ties in every sort break by name. Trending: `week` descending, then stars. Decoding tolerates missing keys, as `RotationSettings` does. Color words arrive in Task 7; here they are ordinary text.

- [ ] **Step 1: Write the failing tests** using a local helper `func ct(_ slug: String, name: String? = nil, author: String = "a", light: Bool = false, hue: String = "blue", stars: Int = 0, added: String? = nil, pushed: String? = nil, wallpapers: Int = 1, tags: [String] = [], featured: Bool = false, accent: String? = nil) -> CatalogTheme` (give `CatalogTheme` an internal memberwise init for it). One test per behaviour:
  - `searchMatchesEveryWordAcrossFields`: `"hancore dune"` finds a theme by author `HANCORE-linux` tagged `dune`, and not one matching only one word; `"rosé"` matches `rose`.
  - `sortsEachWay`: one assertion per `DiscoverSort` case on a five-theme list with distinct values, plus a tie broken by name.
  - `trendingUsesWeekThenStars`.
  - `fallsBackToStarsWithoutMetrics`: `effectiveSort(metrics: [:]) == .stars` for `.trending` and `.installs`, unchanged for the others.
  - `filtersEachWay`: tone, hue, featured, `newOnly` (13 days old in, 15 days old out, nil date out), `presence`, `updatesOnly`, `bookmarkedOnly`, `followingOnly` (author case ignored).
  - `filtersCombineWithSearch`.
  - `clearFiltersKeepsSort` and `activeFilterCount`.
  - `optionsDecodeFromOlderJSON`: `{}` decodes to defaults.
- [ ] **Step 2: Run `swift test --filter DiscoverBrowseTests`.** Expected: does not compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `swift test`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: search, sort and filter for Discover`.

---

### Task 7: Color search logic

**Files:**
- Create: `Sources/BackgroundsCore/ColorSearch.swift`
- Modify: `Sources/BackgroundsCore/DiscoverBrowse.swift`
- Test: `Tests/BackgroundsCoreTests/ColorSearchTests.swift`

**Interfaces:**
- Produces:

```swift
public enum ColorSearch {
    public static let hues = ["red", "orange", "yellow", "green", "teal", "blue", "purple", "pink", "gray"]
    public static let cutoff = 0.25                       // OKLab distance; tune by eye in Task 8
    /// "#ff8800", "#f80", or bare "ff8800"/"f80" containing at least one digit → "#ff8800". Else nil.
    public static func hex(_ word: String) -> String?
    /// A hue for a color name: the nine hues plus synonyms. Else nil.
    public static func hue(_ word: String) -> String?
    /// Distance between two "#rrggbb" colors in OKLab; nil if either is malformed.
    public static func distance(_ a: String, _ b: String) -> Double?
}
```

Synonyms: cyan, aqua, turquoise → teal; violet, magenta, lavender → purple; grey, silver, black, white → gray; rose → pink; amber, gold → yellow; crimson, scarlet → red; lime, olive → green; navy, indigo → blue.

`DiscoverOptions.apply` changes: a word for which `hex` is non-nil is removed from the text words; themes without an accent or farther than `cutoff` are dropped; the result is ordered nearest first, ignoring `sort`. With two hex words the first wins. A word for which `hue` is non-nil matches when `theme.hue` equals it **or** the word matches as text.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func parsesHex() {
    #expect(ColorSearch.hex("#FF8800") == "#ff8800")
    #expect(ColorSearch.hex("#f80") == "#ff8800")
    #expect(ColorSearch.hex("ff8800") == "#ff8800")
    #expect(ColorSearch.hex("facade") == nil)     // letters only: a word
    #expect(ColorSearch.hex("#facade") == "#facade")
    #expect(ColorSearch.hex("dune") == nil)
    #expect(ColorSearch.hex("#12345") == nil)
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
    #expect(ColorSearch.distance(orange, "nope") == nil)
}
```

Plus in `DiscoverBrowseTests`: `hexSearchOrdersNearestFirstAndDropsFarColors` (accents `#ff9020`, `#ff6000`, `#2040ff`, nil → first two, in that order, even with `sort = .name`); `colorNameMatchesHueOrText` (`"cyan"` finds a theme with hue `teal` and a theme named "Cyan Dream" with hue `blue`); `colorCombinesWithText` (`"#ff8800 hancore"`); `facadeIsText` (a theme named "Facade" is found by `facade`).
- [ ] **Step 2: Run `swift test --filter ColorSearchTests`.** Expected: does not compile.
- [ ] **Step 3: Implement.** sRGB → linear → OKLab with Björn Ottosson's published matrices; distance is Euclidean.
- [ ] **Step 4: Run `swift test`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: search Discover by color`.

---

### Task 8: Discover header controls

**Files:**
- Modify: `Sources/Backgrounds/Gallery/HeaderBar.swift`, `Discover/DiscoverModel.swift`, `DiscoverView.swift`, `DiscoverThemeView.swift`, `ContentView.swift`

**Interfaces:**
- Consumes: `DiscoverOptions`, `DiscoverContext`, `ColorSearch`, `SettingsStore.discoverOptions`.
- Produces on `DiscoverModel`: `@Published var query: String`, `@Published var options: DiscoverOptions` (saved on change), `var context: DiscoverContext`, `func search(_ text: String)` (sets the query, clears filters, returns to the grid), `func showAuthor(_ login: String)`, `func moreLike(_ theme: CatalogTheme)` (searches the accent hex). `visible` now returns `options.apply(to:query:context:)`.

- [ ] **Step 1: Header.** In Discover the trailing toolbar shows a search field "Search name, artist, tag or color", a Sort menu, a Filter menu and a Refresh button, styled as the Library's are. Sort lists every `DiscoverSort`, omitting the two `needsMetrics` cases when metrics are empty. Filter has: Dark / Light, Featured, New, In Library / Not in Library, and a Color submenu with the nine hues and Any. (Updates Available, Bookmarked and Following are added by Tasks 11 and 13.) The filter button shows the active count as the Library's does. `/` and ⌘F focus the search field; Esc clears the search first, then goes back.
- [ ] **Step 2: Grid.** The header count reflects `visible.count`. An empty result shows "No themes match" with a "Clear filters" button when any filter or query is set. While a hex color is in the search box, show a small swatch of it beside the count.
- [ ] **Step 3: Theme page.** Author name calls `showAuthor`, each tag calls `search`, and a **More like this** button calls `moreLike`.
- [ ] **Step 4: Verify.** `swift build`, `swift test`, then in the app: search `kanso`; search `#ff8800` and judge whether the results look orange top to bottom, adjusting `ColorSearch.cutoff` if clearly unrelated colors appear near the end; search `teal`; set Light + Newest; quit and relaunch to confirm sort and filters are remembered and the search is not.
- [ ] **Step 5: Commit** `feat: search, sort and filter controls in Discover`.

---

### Task 9: Linking the library to the catalog, and update detection

**Files:**
- Create: `Sources/BackgroundsCore/ThemeUpdates.swift`
- Test: `Tests/BackgroundsCoreTests/ThemeUpdatesTests.swift`

**Interfaces:**
- Consumes: `Theme` (with `slug`, `commit`, `files`, `fromDiscover`, `repo`, `source`), `CatalogTheme`, `InstalledFile`, `githubGET`, `ThemesFile`.
- Produces:

```swift
public struct LibraryLinks: Equatable, Sendable {
    public let keyBySlug: [String: String]          // catalog slug → library theme key, for "In library"
    public let updatable: [String: String]          // library theme key → catalog slug
    public init(themes: [Theme], catalog: Catalog)
}

public struct UpdateDiff: Equatable, Sendable {
    public var added: [String] = []                 // repo paths
    public var changed: [String] = []
    public var removed: [String] = []
    public var isEmpty: Bool { get }
}

public enum UpdateStatus: Equatable, Sendable {
    case current
    case needsAdoption                              // Discover theme with no records
    case commitOnly                                 // new commit, same wallpapers: record it quietly
    case available(UpdateDiff)
}

public enum ThemeUpdates {
    public static func isUpdatable(_ theme: Theme) -> Bool
    /// Pure comparison of records against the new commit. `hashes` is repo path → blob sha at
    /// `entry.commit`, or nil when the tree could not be fetched (then only added/removed count).
    public static func status(theme: Theme, entry: CatalogTheme, hashes: [String: String]?) -> UpdateStatus
    /// Records for a pre-release Discover theme: local files whose names match catalog wallpapers
    /// (hashed, adopted = true), and catalog wallpapers missing locally (local = nil, sha = nil).
    public static func adoptionRecords(theme: Theme, entry: CatalogTheme) -> [InstalledFile]
}

public actor TreeHashes {
    public init(cacheDir: URL, http: HTTPClient = URLSessionHTTPClient())
    /// Blob sha by path for `backgrounds/` at a commit: one api.github.com call, cached on disk per commit.
    public func hashes(repo: GitHubRepo, commit: String) async throws -> [String: String]
}
```

Rules: `isUpdatable` = (`slug != nil` or `fromDiscover`) and `source != "bjarneo"`. `keyBySlug` links by recorded slug first, then by repo (case-insensitive); when several library themes match one catalog theme, an updatable one wins, then the lowest key. `status`: same commit → `.current`; `files == nil` → `.needsAdoption`; otherwise compare record paths with `entry.wallpaperPaths` (added, removed) and record `sha` with `hashes` (changed; a record with `sha == nil` never counts as changed). A removed path whose record has `local == nil` is not reported.

- [ ] **Step 1: Write the failing tests**, building `Theme` values directly:
  - `handAddedThemesAreNeverUpdatable`: no slug, `fromDiscover == false`, repo in catalog → in `keyBySlug`, not in `updatable`.
  - `bjarneoIsNeverUpdatable`, even with `fromDiscover == true`.
  - `duplicateRepoPrefersDiscoverCopy`: hand folder `x/Last Horizon` and Discover folder `HANCORE-linux/Last Horizon` → `keyBySlug["lasthorizon"] == "HANCORE-linux/Last Horizon"`, and only it is in `updatable`.
  - `linksBySlugBeforeRepo`.
  - `sameCommitIsCurrent`.
  - `detectsAddedRemovedChanged`: exact `UpdateDiff` for a three-way case.
  - `sameWallpapersNewCommitIsCommitOnly`.
  - `withoutHashesOnlyPathsCount`: `hashes: nil` with only a changed blob → `.commitOnly`; with an added path → `.available`.
  - `userDeletedFileDoesNotReturn`: a record with `local` set but no file on disk, unchanged upstream → `.commitOnly`.
  - `notKeptFileDoesNotRecur`: a record with `local == nil` still listed upstream with the same sha → `.commitOnly`.
  - `noRecordsNeedsAdoption`.
  - `adoptionRecordsHashLocalFilesAndMarkMissing`: a temp folder with `BG1.jpeg`, `BG2.png` and the user's `mine.jpg` against the four-file entry → two records with `adopted == true` and `sha == gitBlobSHA(file)`, two with `local == nil`, nothing for `mine.jpg`.
  - `treeHashesParsesAndCaches`: `FakeHTTP` serves a tree with files in and out of `backgrounds/`; only `backgrounds/` paths come back; a second call makes no request; the URL is `…/git/trees/<commit>?recursive=1`.
- [ ] **Step 2: Run `swift test --filter ThemeUpdatesTests`.** Expected: does not compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `swift test`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: detect theme updates against the catalog`.

---

### Task 10: Applying an update

**Files:**
- Modify: `Sources/BackgroundsCore/ThemeUpdates.swift`, `ThemeInstaller.swift` (reuse of download helpers)
- Test: `Tests/BackgroundsCoreTests/ThemeUpdatesTests.swift`

**Interfaces:**
- Consumes: Task 9 types, `ThemeInstaller.rawURL`, `localName(for:taken:)`, `gitBlobSHA`, `ThemesFile.upsert`.
- Produces:

```swift
public struct UpdateSummary: Equatable, Sendable {
    public let added: Int, changed: Int, removed: Int
    public var message: String { get }     // "3 new, 1 changed, 1 removed", omitting zero parts
}

public protocol Trasher: Sendable { func trash(_ url: URL) throws }
public struct FinderTrasher: Trasher { public init() }      // FileManager.trashItem

public actor ThemeUpdater {
    public init(root: URL, http: HTTPClient = URLSessionHTTPClient(), trasher: Trasher = FinderTrasher())
    /// Writes records for a pre-release Discover theme and records the catalog commit. No downloads.
    public func adopt(theme: Theme, entry: CatalogTheme) throws
    /// Records the new commit only.
    public func recordCommit(theme: Theme, entry: CatalogTheme) throws
    /// Downloads added and changed files to a staging folder first, then moves them in, trashes
    /// removed ones, and rewrites the records. Throws with nothing changed if any download fails.
    public func apply(_ diff: UpdateDiff, theme: Theme, entry: CatalogTheme) async throws -> UpdateSummary
}
```

`ThemesFile.upsert` replaces a whole entry, so each of these reads the theme's current `ThemeMeta` and writes it back with only `slug`, `commit` and `files` changed (add `ThemesFile.update(root:source:folder:_ change: (inout ThemeMeta) -> Void)`).

- [ ] **Step 1: Write the failing tests**, each on a temp library produced by a real catalog install through `FakeHTTP`, then updated against a second `CatalogTheme` with a new commit:
  - `addsNewFile`: new file present; record added with its sha; summary `added == 1`.
  - `replacesChangedFileInPlace`: same local name, new bytes, record sha updated.
  - `trashesRemovedFile`: the fake `Trasher` receives exactly that file; record gone.
  - `adoptedFilesAreNeverTrashed`: record with `adopted == true` removed upstream → file stays, record gone, `removed == 0`.
  - `userFilesAreUntouched`: `mine.jpg` has the same bytes and modification date afterwards.
  - `collisionWithUserFileGetsNumberedName`: user has `sunset.jpg`, upstream adds `backgrounds/sunset.jpg` → saved as `sunset-2.jpg`, record `local == "sunset-2.jpg"`, user's file unchanged.
  - `skippedWallpapersStaySkipped`: the changed file's `relPath` is the same string before and after.
  - `nonImageAddedFileIsRecordedNotKept`.
  - `failedDownloadChangesNothing`: one of two downloads returns 500 → throws; folder listing, file bytes and `themes.json` equal their state before.
  - `missingFolderThrowsAndChangesNothing`: the theme folder is deleted before `apply` → throws; `themes.json` unchanged; nothing recreated.
  - `adoptWritesRecordsAndKeepsOtherMeta`: `display`, `colors`, `about` survive.
  - `summaryMessage`: `UpdateSummary(added: 3, changed: 0, removed: 1).message == "3 new, 1 removed"`.
- [ ] **Step 2: Run `swift test --filter ThemeUpdatesTests`.** Expected: does not compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `swift test`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: apply theme updates without touching the user's own files`.

---

### Task 11: Updates in the app, and bookmarks

**Files:**
- Modify: `Sources/BackgroundsCore/Settings.swift`; create `Sources/BackgroundsCore/FollowState.swift`
- Modify: `Sources/Backgrounds/Discover/DiscoverModel.swift`, `DiscoverCard.swift`, `DiscoverThemeView.swift`, `DiscoverView.swift`, `Gallery/HeaderBar.swift`, `Gallery/ThemeCard.swift`, `Detail/ThemeDetailView.swift`, `AppModel.swift`
- Test: `Tests/BackgroundsCoreTests/FollowStateTests.swift`

**Interfaces:**
- Consumes: `LibraryLinks`, `ThemeUpdates`, `TreeHashes`, `ThemeUpdater`, `UpdateStatus`, `UpdateSummary`.
- Produces:

```swift
public struct FollowState: Codable, Equatable, Sendable {
    public var bookmarks: Set<String> = []       // slugs
    public init()
    public mutating func toggleBookmark(_ slug: String)
}
// SettingsStore gains: var follow: FollowState   (key "discover.follow")

// DiscoverModel gains:
@Published private(set) var links: LibraryLinks
@Published private(set) var updates: [String: UpdateDiff]      // by slug
@Published private(set) var follow: FollowState                // saved on change
func reconcile()                 // recompute links and statuses from the cached catalog + library
func update(_ slug: String)
func updateAll()
func toggleBookmark(_ slug: String)
// AppModel gains:
func updateAvailable(for theme: Theme) -> Bool
func updateTheme(_ theme: Theme)
```

`reconcile()` runs after every catalog load and every library rescan, off the main actor: for each updatable theme whose commit differs, fetch `TreeHashes` (on failure pass `nil`), compute `status`, then `adopt` on `.needsAdoption`, `recordCommit` on `.commitOnly`, and collect `.available`. Adoption and commit recording trigger one rescan at the end, not one each. `AppModel.rescan()` calls `discover.reconcile()` only when a catalog is already cached on disk (`CatalogStore.cached()`), so the Library never causes a marketplace request.

- [ ] **Step 1: Write the failing tests**: `togglesBookmarks`; `followStateDecodesFromEmptyJSON`; `settingsStoreRoundTripsFollowState`.
- [ ] **Step 2: Run `swift test --filter FollowStateTests`**, expect a compile failure, implement, expect PASS.
- [ ] **Step 3: Updates UI.** Discover tile badge: Update available takes priority over In library. Theme page: an **Update** button with "3 new, 1 removed" beside it, showing download progress while it runs; on success a toast "Last Horizon updated: 3 new, 1 removed". Filter menu: **Updates Available**, and when that filter is on and the list is not empty an **Update All** button above the grid that runs the updates one at a time. Library: an "Update available" badge on `ThemeCard` (same style as NEW, placed so both can show) and an **Update** button in `ThemeDetailView`'s action row.
- [ ] **Step 4: Bookmarks UI.** A bookmark button on tile hover (always visible once bookmarked, and to VoiceOver) and on the theme page; **Bookmarked** in the Filter menu; empty state "No bookmarks yet. Click the bookmark on a theme to save it for later."
- [ ] **Step 5: Verify.** `swift build`, `swift test`. Then in the built app, with a backup of `~/Documents/Backgrounds/themes.json` taken first: open Discover and confirm no hand-added theme shows an update and none of the `bjarneo` folders changed (`git`-style check: compare a recursive file listing of the library before and after); confirm themes previously added from Discover gained `slug`, `commit` and `files` in `themes.json` with no update offered; edit one theme's recorded `commit` and delete one of its `files` records by hand, reopen Discover, and confirm it shows an update that restores exactly that file; bookmark two themes and filter to them.
- [ ] **Step 6: Commit** `feat: theme updates and bookmarks in Discover and the Library`.

---

### Task 12: Following logic

**Files:**
- Modify: `Sources/BackgroundsCore/FollowState.swift`
- Test: `Tests/BackgroundsCoreTests/FollowStateTests.swift`

**Interfaces:**
- Produces, added to `FollowState`:

```swift
public var follows: Set<String> = []          // lowercased logins
public var known: Set<String>? = nil          // nil until the first catalog load
public var announced: Set<String> = []
public var alerts = false

public func isFollowing(_ login: String) -> Bool
/// Marks every current slug known (so nothing already listed counts as new), then follows.
public mutating func follow(_ login: String, catalog: Catalog)
/// Unfollows; turns `alerts` off when no follows remain.
public mutating func unfollow(_ login: String)
/// Call on every catalog load: the first one fills `known` with every slug.
public mutating func noteLoad(_ catalog: Catalog)
/// Themes by followed artists that are not known.
public func newFromFollowed(_ catalog: Catalog) -> [CatalogTheme]
/// Adds slugs to `known` (the user has looked at them).
public mutating func markSeen(_ slugs: some Sequence<String>)
/// New-from-followed themes not yet announced; marks them announced.
public mutating func takeUnannounced(_ catalog: Catalog) -> [CatalogTheme]
/// "New theme from A", "2 new themes from A", "3 new themes from A and B", "4 new themes from A and 2 others".
public static func alertText(for themes: [CatalogTheme]) -> String
```

- [ ] **Step 1: Write the failing tests:**
  - `firstLoadMarksEverythingKnown`: after `noteLoad`, `newFromFollowed` is empty even when following an author with themes.
  - `themesListedBeforeFollowAreNotNew`: a slug appears in the catalog while its author is not followed and is never loaded into `known`; `follow` then yields no new themes.
  - `laterThemeByFollowedArtistIsNew`: a second catalog with one more slug by that author → exactly that theme.
  - `themeByUnfollowedArtistIsNotNew`.
  - `followIsCaseInsensitive`.
  - `markSeenClearsNew`.
  - `takeUnannouncedReturnsEachThemeOnce`: second call returns `[]`; the theme is still in `newFromFollowed` until `markSeen`.
  - `unfollowingLastArtistTurnsAlertsOff`; unfollowing one of two leaves them on.
  - `alertTextVariants`: the four strings above, exactly.
  - `decodesStateSavedByTask11`: `{"bookmarks":["a"]}` decodes with empty follows and `known == nil`.
- [ ] **Step 2: Run `swift test --filter FollowStateTests`.** Expected: does not compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `swift test`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: follow artists and detect their new themes`.

---

### Task 13: Following in the app, and release alerts

**Files:**
- Create: `Sources/Backgrounds/Discover/ReleaseAlerts.swift`
- Modify: `Sources/Backgrounds/Discover/DiscoverModel.swift`, `DiscoverCard.swift`, `DiscoverThemeView.swift`, `DiscoverView.swift`, `Gallery/HeaderBar.swift`, `Detail/AboutPanel.swift`, `SettingsView.swift`, `AppModel.swift`, `BackgroundsApp.swift`

**Interfaces:**
- Consumes: `FollowState` (Task 12), `CatalogStore.load(force:)`.
- Produces:

```swift
// DiscoverModel gains:
var newFromFollowed: Set<String> { get }           // slugs
func toggleFollow(_ login: String)
func setAlerts(_ on: Bool) async                   // asks for permission; reverts and sets alertsDenied when refused
@Published private(set) var alertsDenied: Bool
func showFollowing()                               // Discover grid, Following filter on, other filters cleared

@MainActor final class ReleaseAlerts: NSObject, UNUserNotificationCenterDelegate {
    init(app: AppModel)
    func start()        // call once at launch; checks now and every 21600 s while alerts are on
    func check() async  // force-loads the catalog, posts one notification for takeUnannounced, retries in 3600 s on failure
}
```

- [ ] **Step 1: Follow UI.** **Follow <author>** / **Following** on the Discover theme page; **Following** in the Filter menu with the new-theme count beside it; a NEW badge on tiles in `newFromFollowed`. A theme is marked seen when its page opens, and every new theme shown in the Following view is marked seen when the user leaves that view. In the Library, `AboutPanel`'s author section gets the same Follow button when `discover.catalog` has a theme by that login.
- [ ] **Step 2: Alerts.** A switch "Notify me about new themes from artists I follow" in Settings and at the top of the Following view, disabled with the hint "Follow an artist first" when there are no follows. When permission is refused the switch returns to off and shows "Notifications are turned off for Backgrounds in System Settings." Clicking the notification activates the app, opens the main window and calls `showFollowing()`. `check()` does nothing when alerts are off.
- [ ] **Step 3: Verify.** `swift build`, `swift test`. In the built app: follow HANCORE-linux and confirm no NEW badges; quit, remove one of their slugs from the saved `known` set with `defaults` (read `discover.follow`, edit, write back), relaunch and confirm that theme shows NEW and the Following count is 1, and that opening it clears both; turn alerts on, approve the prompt, repeat the edit and confirm one notification arrives at launch and clicking it lands in Following; relaunch and confirm it does not arrive again; unfollow and confirm the switch turns off. Confirm in Console or with a proxy that with alerts off the app makes no marketplace request until Discover is opened.
- [ ] **Step 4: Commit** `feat: follow artists from the app, with optional release alerts`.

---

### Task 14: README, version and final check

**Files:**
- Modify: `README.md`, `docs/2026-12-24-native-discover-design.md` (status line → "built")

- [ ] **Step 1: README.** Rewrite the Discover section for the native grid, search, color search, bookmarks, following and updates. Replace "it only goes online when you open Discover" with what is true: it goes online when you open Discover, for GitHub details on theme pages, for the daily app update check, and, only if you turn on release alerts, to check the marketplace every six hours; nothing about you is sent. Update the Sort and filter section and the right-click list if they changed. Leave the version in `Resources/Info.plist` alone: `scripts/release.sh 1.2` bumps it.
- [ ] **Step 2: Full check.** `swift build` with no warnings introduced, `swift test` all passing, `INSTALL=0 scripts/build.sh` succeeds, and `grep -rn "WKWebView\|import WebKit\|fromHTML" Sources` prints nothing.
- [ ] **Step 3: Commit** `docs: README for native Discover`.
- [ ] **Step 4: Tell Wes** the screenshots in `docs/images/` (`discover.jpg`, `filter.png`, `sort.png`) need retaking from the running app before release, and that `scripts/release.sh 1.2` is his to run.
