# Backgrounds App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native macOS app that recreates `Backgrounds Gallery.html` and actually sets and rotates the Mac's wallpaper from the local theme folders.

**Architecture:** A SwiftPM package in `~/Documents/Backgrounds/app/` with two targets. `BackgroundsCore` is a library with all the logic: scanning, metadata, palette, thumbnails, rotation, scheduling and persistence, covered by tests. `Backgrounds` is an executable with the SwiftUI and AppKit UI, `MenuBarExtra` and the NSWorkspace wallpaper setter. `scripts/build.sh` packages the release binary into `Backgrounds.app`, signs it, and installs it to `/Applications`.

**Tech Stack:** Swift 6.4, SwiftUI + AppKit, ImageIO/CoreGraphics, ServiceManagement (`SMAppService`), Swift Testing (`import Testing`), python3 (one-time metadata extraction only).

**Spec:** `docs/2026-12-18-backgrounds-app-design.md`

## Global Constraints

- Platform: macOS 27, arm64. `Package.swift` platforms: `.macOS(.v15)` minimum (the APIs used exist there), `swift-tools-version: 6.0`.
- Library root: `~/Documents/Backgrounds` (`FileManager.default.homeDirectoryForCurrentUser/Documents/Backgrounds`).
- Library layout: `<root>/<source>/<theme>/*.{jpg,jpeg,png,webp}` (case-insensitive extension). Ignore `app/`, `docs/`, dotfiles and folders with no images.
- Metadata file: `<root>/themes.json`.
- Thumbnail cache: `~/Library/Caches/io.github.wbuf81.Backgrounds/thumbs/`.
- Bundle id `io.github.wbuf81.Backgrounds`, app name `Backgrounds`, installed to `/Applications/Backgrounds.app`.
- Signing: the developer's own "Apple Development" certificate (ad-hoc signing by default in the published build script).
- Intervals: 300, 900, 1800, 3600, 86400 seconds, plus "On login / wake". The labels are copied from the HTML: "Every 5 minutes", "Every 15 minutes", "Every 30 minutes", "Every hour", "Every day", plus "On login / wake".
- Shuffle is the default mode and 1800 s the default interval (the HTML's default).
- Light/dark fallback: average luminance > 0.55 means light.
- Colors from the HTML: bg `#0b0b0d`, panel `#141417`, panel-2 `#1a1a1e`, text `#ececef`, muted `#8d8d96`, faint `#5c5c65`, line white at 7.5%, line-2 white at 14%, card radius 14, grid min column 310 pt, gap 22.
- Git repo lives in `app/` only (the 1.6 GB image library is never committed).

## Review Focus

1. **A ticked theme folder is deleted or renamed.** The pool drops it silently, rotation keeps going with what's left, and a missing file is skipped, never set. (Tests in Task 4 and Task 5.)
2. **No themes ticked, or a ticked theme with 0 images.** Start is disabled, `next` returns nil, and nothing crashes. (Task 4.)
3. **A pool of exactly 1 picture in shuffle mode.** It returns that picture without looping forever. (Task 4.)
4. **The Mac sleeps through several intervals.** On wake the picture changes exactly once and the next change is scheduled from *now*. (Task 4 schedule test, Task 5 controller test.)
5. **Accented, spaced or punctuated names** ("Rosé Pine Dawn", "SynthWave '84", "Year Linux Desktop"). Metadata still matches via `normKey`, and file URLs aren't double-encoded. (Task 1 and Task 3.)

---

### Task 1: Package scaffold and name helpers

**Files:**
- Create: `app/Package.swift`, `app/.gitignore` (`.build/`, `dist/`), `app/Sources/BackgroundsCore/Names.swift`, `app/Sources/Backgrounds/main.swift` (placeholder `print("Backgrounds")`, replaced in Task 7), `app/Tests/BackgroundsCoreTests/NamesTests.swift`

**Interfaces:**
- Produces: `public func normKey(_ s: String) -> String`. Lowercase, strip diacritics, keep only `[a-z0-9]`, the same as the HTML's `norm`.
- Produces: `public func prettify(_ file: String) -> String`, a port of the HTML's `prettify`. Drop the extension, the leading `\d+[-_ ]*` and a trailing `[-_ ]?(4k|5k|6k|8k)` (case-insensitive). Replace `[-_]+` with a space, trim, and capitalize each word's first letter. If the result is empty, return `file`.
- Produces: `public func workID(_ file: String) -> String`, which removes `-(6k|mobile).<ext>` from the end, or else just the extension (`"firewatch-6k.jpg"` → `"firewatch"`). It's used to look up `works` titles.

- [ ] **Step 1:** `git init` in `app/`; write `Package.swift` with the library `BackgroundsCore`, the executable `Backgrounds` (depends on Core) and the test target `BackgroundsCoreTests`.
- [ ] **Step 2: Write the failing tests**
```swift
@Test func normKeyStripsAccentsAndPunctuation() {
  #expect(normKey("Rosé Pine Dawn") == "rosepinedawn")
  #expect(normKey("SynthWave '84") == "synthwave84")
}
@Test func prettifyMatchesHTML() {
  #expect(prettify("04-ten-thousand-mountains.png") == "Ten Thousand Mountains")
  #expect(prettify("filament-6k.jpg") == "Filament")
  #expect(prettify("00-pressed-metal-monochrome.webp") == "Pressed Metal Monochrome")
  #expect(prettify("8k.jpg") == "8k.jpg")   // empty after stripping → original
}
@Test func workIDStripsSuffix() {
  #expect(workID("firewatch-6k.jpg") == "firewatch")
  #expect(workID("01-carina-nebula-complex.webp") == "01-carina-nebula-complex")
}
```
- [ ] **Step 3:** Run `cd app && swift test`. Expected: it fails to compile (the symbols are undefined).
- [ ] **Step 4:** Implement `Names.swift`. Use `folding(options: .diacriticInsensitive, locale: nil)` for `normKey`.
- [ ] **Step 5:** Run `swift test`. Expected: all pass.
- [ ] **Step 6:** Commit: `feat: package scaffold and name helpers`.

### Task 2: Extract theme metadata to themes.json

**Files:**
- Create: `app/scripts/extract_meta.py`, `app/Sources/BackgroundsCore/ThemeMeta.swift`, `app/Tests/BackgroundsCoreTests/ThemeMetaTests.swift`
- Generates: `~/Documents/Backgrounds/themes.json` (outside the repo; also commit a copy as `app/Tests/BackgroundsCoreTests/Fixtures/themes.json` so tests are hermetic; declare it as a test resource)

**Interfaces:**
- `themes.json` shape: `{"bjarneo": {<normKey(theme)>: Meta}, "tcballard": {<folder name>: Meta}}`, where `Meta = {"display"?: String, "light"?: Bool, "colors"?: [String], "repo"?: String, "works"?: {workID: title}}`. The keying copies the HTML (`BJ` by normalized name, `DATA.tc` by folder name).
- Produces: `public struct ThemeMeta: Codable, Sendable { display: String?; light: Bool?; colors: [String]?; repo: URL?; works: [String: String]? }`
- Produces: `public struct MetaIndex: Sendable { init(data: Data) throws; static func load(from url: URL) -> MetaIndex /* empty on any error */; func meta(source: String, folder: String) -> ThemeMeta? }`. For `bjarneo` it looks up `normKey(folder)`; for every other source it uses the folder name.

- [ ] **Step 1:** Write `extract_meta.py` (run it as `python3 -I app/scripts/extract_meta.py "<html>" "<out>"`). It finds `const BJ = /*BJ*/` and `const DATA = /*DATA*/` and decodes each JSON object with `json.JSONDecoder().raw_decode` from the `{`. It drops `DATA.sources` (the base64 thumbnails), keeps `DATA.tc`, and writes the shape above with `indent=1`.
- [ ] **Step 2:** Run it. Expected: `themes.json` is under 100 KB, contains `"bjarneo"` with key `"nord"` with 5 colors, and contains `"tcballard"` with key `"Bluechip"`. Check with `python3 -c 'import json;d=json.load(open(...));print(len(d["bjarneo"]),len(d["tcballard"]))'`, which should give roughly 49 and 10.
- [ ] **Step 3: Write the failing tests** against the fixture: `meta(source:"bjarneo", folder:"Rosé Pine Dawn")` is non-nil and has `light == true`. `meta(source:"tcballard", folder:"Bluechip")?.repo?.absoluteString == "https://github.com/tcballard/omarchy-theme-bluechip"`. `MetaIndex.load(from: /nonexistent)` gives a `meta(...)` of nil and does not throw.
- [ ] **Step 4:** Run `swift test`. Expected: FAIL. Implement `ThemeMeta.swift`. Run it again. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: theme metadata extraction and index`.

### Task 3: Library scanner, image analysis, theme model

**Files:**
- Create: `app/Sources/BackgroundsCore/Library.swift` (models + scanner), `app/Sources/BackgroundsCore/ImageAnalysis.swift`, `app/Tests/BackgroundsCoreTests/LibraryTests.swift`

**Interfaces:**
- Produces:
```swift
public struct Wallpaper: Identifiable, Hashable, Sendable {
  public var id: String { relPath }          // "<source>/<theme>/<file>"
  public let relPath: String; public let url: URL; public let title: String
  public let pixelWidth: Int; public let pixelHeight: Int
}
public struct Theme: Identifiable, Hashable, Sendable {
  public var id: String { key }               // "<source>/<folder>"
  public let key, source, folder, name: String
  public let wallpapers: [Wallpaper]          // sorted by file name (localizedStandardCompare)
  public let colors: [String]                 // hex, up to 5
  public let isLight: Bool; public let repo: URL?
}
public enum LibraryScanner {
  public static func scan(root: URL, meta: MetaIndex, analyzer: ImageAnalyzer) -> [Theme]
}   // sources sorted alphabetically, themes by name within each source
public struct ImageStats: Codable, Sendable { public let luminance: Double; public let palette: [String] }
public final class ImageAnalyzer: Sendable {
  public init(cacheDir: URL)
  public func stats(for url: URL) -> ImageStats   // cached as JSON keyed by path+mtime+size
}
public func derivePalette(_ palettes: [[String]]) -> [String]   // port of HTML derivePalette
```
- Rules: the title is `meta.works[workID(file)]`, falling back to `prettify(file)`. Colors are `meta.colors` if non-empty, else `derivePalette` over the per-image palettes. `isLight` is `meta.light`, else mean luminance > 0.55. Pixel size comes from `CGImageSourceCopyPropertiesAtIndex` (no full decode). `ImageAnalyzer.stats` downsamples to 64 px with `CGImageSourceCreateThumbnailAtIndex`, takes luminance as the mean of 0.2126R+0.7152G+0.0722B, and builds the palette from the 6 most common colors after quantizing to 4 bits per channel.
- [ ] **Step 1: Write the failing tests** using a temp dir fixture built in the test. Use `bjarneo/Nord/{a-6k.jpg,b-6k.jpg}`, `bjarneo/Empty/` (no images), `tcballard/Rosé Thing/01-x.png`, `app/Sources/foo.png`, `docs/x.png` and `.hidden/t/y.png`. Images are tiny solid-color PNG/JPEG written with `CGImageDestination` (white for the tcballard one, black for the rest), and the fixture `themes.json` is used.
  - `scan` returns exactly 2 themes, `["bjarneo/Nord", "tcballard/Rosé Thing"]`. Empty, app, docs and hidden are excluded.
  - Nord has 2 wallpapers sorted `a` then `b`, `colors == ` the fixture's nord colors, and `isLight == false`.
  - "Rosé Thing" (no meta) has `isLight == true` (white image) and title `"X"`. Its `url` resolves to an existing file (`FileManager.fileExists(atPath: url.path)`).
  - `derivePalette([["#000000","#ff0000"],["#ff0000","#00ff00"]])` has no duplicates and starts with a saturated color.
  - `ImageAnalyzer.stats` called twice on the same file returns equal values, and the second call doesn't decode (a cache file exists in `cacheDir`).
- [ ] **Step 2:** Run `swift test`. Expected: FAIL.
- [ ] **Step 3:** Implement the scanner and analyzer.
- [ ] **Step 4:** Run `swift test`. Expected: PASS. Also run a quick check against the real library: a test gated on `ProcessInfo.processInfo.environment["REAL_LIBRARY"] != nil` that expects 59 themes and 256 wallpapers. Run `REAL_LIBRARY=1 swift test --filter realLibrary`. Expected: PASS. Note the first-run time in the commit message.
- [ ] **Step 5:** Commit: `feat: library scanner and image analysis`.

### Task 4: Rotation engine and schedule (pure logic)

**Files:**
- Create: `app/Sources/BackgroundsCore/Rotation.swift`, `app/Tests/BackgroundsCoreTests/RotationTests.swift`

**Interfaces:**
```swift
public enum RotationMode: String, Codable, Sendable, CaseIterable { case shuffle, inOrder }
public enum RotationInterval: Int, Codable, Sendable, CaseIterable {
  case min5 = 300, min15 = 900, min30 = 1800, hour1 = 3600, day1 = 86400, loginWake = 0
  public var label: String               // exact strings from Global Constraints
  public func nextChange(after now: Date) -> Date?   // nil for loginWake
}
public struct RotationState: Codable, Equatable, Sendable {
  public var current: String?            // relPath
  public var shown: [String]             // shuffle history, relPaths
  public var nextChange: Date?
}
public enum RotationEngine {
  /// Pool = relPaths of all wallpapers in `themes` whose key is in `selected`, ordered by theme key then file name.
  public static func pool(themes: [Theme], selected: Set<String>) -> [String]
  /// Drops `shown` entries not in pool. Does not touch `current`.
  public static func reconcile(_ s: RotationState, pool: [String]) -> RotationState
  /// Picks the next relPath (or nil for an empty pool) and returns the updated state (current set, shown appended in shuffle).
  public static func advance(_ s: RotationState, pool: [String], mode: RotationMode,
                             rng: inout some RandomNumberGenerator) -> (String?, RotationState)
  public static func isDue(_ s: RotationState, interval: RotationInterval, now: Date) -> Bool  // loginWake → false (handled by events); nextChange nil → true
}
```
- Shuffle algorithm: `candidates = pool − shown − {current}`. If that's empty, reset `shown = []` and use `pool − {current}`. If that's still empty (a pool of 1), use `pool`. Pick at random and append it to `shown`.
- In order: if `current` is in the pool, take the next index and wrap at the end. Otherwise take the first pool item whose path sorts after `current` (`localizedStandardCompare`), or `pool[0]` if there is none or `current` is nil.
- [ ] **Step 1: Write the failing tests** (use a seeded RNG struct, SplitMix64, in the test file):
  - `shuffleVisitsWholePoolBeforeRepeating`: a 5-item pool with 5 advances gives 5 distinct items, and the 6th is never equal to the 5th.
  - `shuffleSingleItemPool`: a pool of `["a"]` with 3 advances gives `"a"` each time and terminates.
  - `emptyPoolReturnsNil`: `advance` on `[]` returns `nil` and the state is unchanged.
  - `inOrderWraps`: pool `[a,b,c]` starting from current `c` gives `a`.
  - `inOrderContinuesAfterPoolChange`: current `"bjarneo/Nord/b.jpg"`, new pool `["bjarneo/Nord/a.jpg","bjarneo/Nord/c.jpg","tc/X/1.png"]` gives `"bjarneo/Nord/c.jpg"`.
  - `reconcileDropsRemovedThemes`: shown `[x, y]` with pool `[y, z]` gives shown `[y]`.
  - `poolOrderAndSelection`: a selection that includes an unknown key (deleted theme) just ignores it, and the order is by theme key then file.
  - `intervalLabels`: `RotationInterval.min30.label == "Every 30 minutes"` and `.loginWake.nextChange(after:) == nil`.
  - `isDueAfterLongSleep`: nextChange = t0+1800 and now = t0+10000 gives `isDue == true`. After one advance with `nextChange = interval.nextChange(after: now)`, `isDue(now) == false`.
- [ ] **Step 2:** Run `swift test --filter Rotation`. Expected: FAIL.
- [ ] **Step 3:** Implement `Rotation.swift`.
- [ ] **Step 4:** Run `swift test`. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: rotation engine and schedule`.

### Task 5: Settings persistence and the rotation controller

**Files:**
- Create: `app/Sources/BackgroundsCore/Settings.swift`, `app/Sources/BackgroundsCore/RotationController.swift`, `app/Tests/BackgroundsCoreTests/ControllerTests.swift`

**Interfaces:**
```swift
public struct RotationSettings: Codable, Equatable, Sendable {
  public var selected: Set<String> = []; public var mode: RotationMode = .shuffle
  public var interval: RotationInterval = .min30; public var running = false
  public var launchAtLogin = true
}
public final class SettingsStore: @unchecked Sendable {     // UserDefaults-backed JSON blobs
  public init(defaults: UserDefaults)
  public var settings: RotationSettings { get set }          // key "rotation.settings"
  public var state: RotationState { get set }                // key "rotation.state"
}
public protocol WallpaperSetting: Sendable { func set(_ url: URL) throws }
@MainActor public final class RotationController: ObservableObject {
  public init(store: SettingsStore, setter: WallpaperSetting, root: URL, now: @escaping () -> Date = Date.init)
  @Published public private(set) var settings: RotationSettings
  @Published public private(set) var current: String?
  public func update(themes: [Theme])              // replaces library, reconciles state
  public func setSelected(_ keys: Set<String>); public func setMode(_ m: RotationMode); public func setInterval(_ i: RotationInterval)
  public func start(); public func pause()          // start: advance now if no current; schedule
  public func next()                                // advance once; works while paused (stays paused)
  public func setSingle(_ w: Wallpaper)             // set immediately, pause, current = w.relPath
  public func handleLaunchOrWake()                  // loginWake → advance if running; else advance if isDue
  public var canStart: Bool { get }                 // pool non-empty
}
```
- Timer: a single `Timer` scheduled at `state.nextChange`. It's recreated after every advance and on start, and invalidated on pause. Its callback calls the same path as `handleLaunchOrWake` and doesn't advance blindly.
- Missing-file skip: when advancing, if `FileManager.fileExists(root/relPath)` is false, advance again, at most `pool.count` tries. If every file is missing, leave things unchanged.
- Every mutation persists both settings and state to `SettingsStore`.
- [ ] **Step 1: Write the failing tests**, using `UserDefaults(suiteName: UUID().uuidString)`, a `FakeSetter` that records URLs, a controllable clock, and the Task 3 temp library helper (move it to `TestSupport.swift`):
  - `startSetsWallpaperAndPersists`: select Nord, then `start()`. The setter gets 1 URL under Nord. A new `SettingsStore` on the same defaults reads `running == true` with the same `current`.
  - `nextWhilePausedStaysPaused`: after `next()`, the setter is called and `settings.running == false`.
  - `setSingleStopsRotation`: running, then `setSingle(w)`, gives `running == false`, `current == w.relPath`, and the setter's last URL equal to `w.url`.
  - `skipsMissingFile`: delete one of Nord's 2 files on disk without rescanning, then `next()` repeatedly. The setter never receives the deleted path.
  - `wakeAfterLongSleepAdvancesOnce`: running at 30 min, clock +5 h, then `handleLaunchOrWake()`. The setter is called exactly once and `state.nextChange == now + 1800`.
  - `canStartFalseWithNoSelection`.
  - `selectionChangeKeepsHistory`: shown has 1 Nord item, adding the tcballard theme leaves shown still containing it.
- [ ] **Step 2:** Run `swift test`. Expected: FAIL.
- [ ] **Step 3:** Implement both files.
- [ ] **Step 4:** Run `swift test`. Expected: all PASS.
- [ ] **Step 5:** Commit: `feat: settings store and rotation controller`.

### Task 6: Thumbnail cache

**Files:**
- Create: `app/Sources/BackgroundsCore/Thumbnails.swift`, `app/Tests/BackgroundsCoreTests/ThumbnailTests.swift`

**Interfaces:**
- Produces: `public actor ThumbnailCache { public init(dir: URL); public func thumbnail(for url: URL, maxPixel: Int) async -> CGImage? }`. The disk cache is JPEG at quality 0.85 in `dir`, named by the SHA-256 of `path|mtime|size|maxPixel`, with an in-memory `NSCache` in front. Generation uses `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailFromImageAlways` and `kCGImageSourceThumbnailMaxPixelSize`.
- Sizes used by the UI: 720 for card mosaics and detail tiles, 2560 for the viewer preview (the viewer then loads the original).
- [ ] **Step 1: Write the failing tests:** a 2000×1000 generated image with `maxPixel: 400` gives a width of 400. Exactly 1 file exists in `dir` afterwards. A second call returns a non-nil result and still only 1 file exists. A nonexistent URL gives nil.
- [ ] **Step 2:** Run `swift test`. Expected: FAIL. Implement. Run again. Expected: PASS.
- [ ] **Step 3:** Commit: `feat: thumbnail cache`.

### Task 7: App shell, wallpaper setter, menu bar, packaging

**Files:**
- Delete: `app/Sources/Backgrounds/main.swift`
- Create: `app/Sources/Backgrounds/BackgroundsApp.swift`, `app/Sources/Backgrounds/AppModel.swift`, `app/Sources/Backgrounds/SystemWallpaper.swift`, `app/Sources/Backgrounds/MenuBarView.swift`, `app/Sources/Backgrounds/Style.swift`, `app/Resources/Info.plist`, `app/Resources/AppIcon.icns` (generated), `app/scripts/build.sh`, `app/scripts/make_icon.swift`

**Interfaces:**
- `SystemWallpaper: WallpaperSetting` calls `NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])` for every `NSScreen.screens` (this is Fill Screen). It runs on the main thread.
- `@MainActor final class AppModel: ObservableObject` owns `themes: [Theme]`, `controller: RotationController`, `thumbs: ThumbnailCache`, filter state `query: String`, `source: String?` (nil = All), `tone: Tone (.all/.dark/.light)`, and `var filtered: [Theme]`, plus `func rescan()`. Scanning runs off the main actor. Rescan happens on launch, on `NSApplication.didBecomeActiveNotification`, and from the "Refresh Library" menu item (⌘R).
- `BackgroundsApp` has `Window("Backgrounds", id: "main")` plus `MenuBarExtra` (system image `photo.on.rectangle`). The menu shows: current title · theme (disabled), Next (also while paused), Pause/Resume, Open Backgrounds…, Launch at Login toggle, Quit. An `NSApplicationDelegate` with `applicationShouldTerminateAfterLastWindowClosed → false` sets the activation policy to `.accessory` when the main window closes and to `.regular` when it opens. It subscribes to `NSWorkspace.didWakeNotification` and calls `controller.handleLaunchOrWake()` there and at launch.
- Launch at login: `SMAppService.mainApp.register()` / `unregister()`, following `settings.launchAtLogin`. It's applied at launch and on toggle. Errors are logged, not fatal.
- `Info.plist`: `CFBundleIdentifier io.github.wbuf81.Backgrounds`, `CFBundleName Backgrounds`, `CFBundleExecutable Backgrounds`, `CFBundleIconFile AppIcon`, `LSMinimumSystemVersion 15.0`, `NSDocumentsFolderUsageDescription "Backgrounds reads your wallpaper collection in Documents/Backgrounds."`
- `build.sh`: `swift build -c release`, assemble `dist/Backgrounds.app/Contents/{MacOS,Resources,Info.plist}`, `codesign --force --options runtime --sign "$SIGN_IDENTITY"`, quit any running copy (`osascript -e 'quit app "Backgrounds"'`), replace `/Applications/Backgrounds.app`, and `open` it.
- Icon: `make_icon.swift` draws a 1024 px rounded square in `#141417` with a 2×2 mosaic of 4 swatch colors (Nord, Tokyo Night, Gruvbox, Rosé Pine first colors), runs `iconutil`, and outputs `AppIcon.icns`.
- About panel (`NSApp.orderFrontStandardAboutPanel` with `.credits`): "Wallpapers from ~/Documents/Backgrounds. macOS applies the wallpaper to the current Space on each display."
- The main window content for this task is a placeholder list of theme names with checkboxes and a Start button (replaced in Task 8).

- [ ] **Step 1:** Implement the files above.
- [ ] **Step 2:** Run `app/scripts/build.sh`. Expected: exit 0, `codesign -dv /Applications/Backgrounds.app` shows `Authority=Apple Development: <you>`, and the app opens with 59 themes listed.
- [ ] **Step 3: Verify it sets the wallpaper.** Tick Nord, click Start, then run `osascript -e 'tell application "System Events" to get picture of current desktop'`. Expected: a path under `Documents/Backgrounds/bjarneo/Nord/`. Click the menu bar's Next and the path changes. Close the window: the Dock icon disappears and the menu bar item stays.
- [ ] **Step 4:** Verify `SMAppService.mainApp.status == .enabled`, either by logging it at launch or with `sfltool dumpbtm | grep -i backgrounds`.
- [ ] **Step 5:** Commit: `feat: app shell, menu bar, wallpaper setter, packaging`.

### Task 8: Gallery UI and rotation bar

**Files:**
- Create: `app/Sources/Backgrounds/Gallery/GalleryView.swift`, `HeaderBar.swift`, `ThemeCard.swift`, `MosaicView.swift`, `Swatches.swift`, `RotationBar.swift`, `ThumbImage.swift`

**Interfaces:**
- `ThumbImage(url:maxPixel:)` loads asynchronously from `AppModel.thumbs` and shows the `panel` color while loading.
- Layout copies the HTML:
  - A header (sticky, `.ultraThinMaterial` over bg) with the "Backgrounds" title, a "N themes · M wallpapers" subtitle (tabular numbers), a search field (focused by `/`, cleared by Esc), a source segmented control (All / bjarneo / tcballard) and a tone segmented control (All / Dark / Light).
  - Sections per source with the uppercase name, the "N themes · M wallpapers" count, and a source link on the right (`bjarneo.github.io/pristine ↗`, `github.com/tcballard ↗`).
  - An adaptive `LazyVGrid` (min 310, spacing 22).
  - Cards (radius 14, 1 px line border) with a 16:10 mosaic. The layouts are n1/n2/n3/n4, matching the HTML's grid: for 3 or 4 images, the first tile spans the full height on the left at 2fr. A "+N" overlay goes on the 4th tile when there are more than 4. Below the mosaic: the name, "N wallpapers · Dark/Light", and overlapping 14 px swatches.
  - Hover: lift 3 pt, a brighter border, image scale 1.035, animated.
  - Top-left of the card: a circular **checkbox** toggling `controller.setSelected`. Selected cards get a 2 px border in the theme's first color.
  - Clicking the card body opens the detail view (Task 9).
- `RotationBar` is pinned to the bottom. It shows "N themes selected" (with a popover listing them and Clear), a mode segmented control (Shuffle / In order), an interval `Picker` with the exact labels, a Start/Pause button (disabled when `!canStart`), Next, and on the right the current wallpaper's title · theme. The "Every 30 minutes" style labels come from `RotationInterval.label`.
- Empty states: "No wallpapers found." and "Nothing matches “q”." (the HTML's copy).
- [ ] **Step 1:** Implement the views and replace the Task 7 placeholder.
- [ ] **Step 2:** Run `build.sh`, then screenshot the window with `screencapture -l <windowid>` (or `-R`). Compare it side by side with the HTML open in a browser (Playwright screenshot of `the original Backgrounds Gallery.html`). Expected: the same structure, colors and card anatomy. Fix any obvious differences.
- [ ] **Step 3:** Check the behaviour by hand. Search "rose" shows Rosé Pine and Rosé Pine Dawn. Light gives only light themes. Tick 2 themes, choose Shuffle and Every 5 minutes, Start, and the wallpaper changes to one of the 2 themes. Relaunch the app: the selection, mode, interval and running state are restored.
- [ ] **Step 4:** Commit: `feat: gallery UI and rotation bar`.

### Task 9: Theme detail view and full-screen viewer

**Files:**
- Create: `app/Sources/Backgrounds/Detail/ThemeDetailView.swift`, `app/Sources/Backgrounds/Detail/ViewerView.swift`

**Interfaces:**
- Detail view (in the same window, pushed with `NavigationStack`, back button "All themes", Esc to go back):
  - A soft radial glow from the theme's colors[0] and colors[2] at the top, like the HTML's `.sheet-glow`.
  - The name in large type, "source · N wallpapers · Dark/Light", and swatches.
  - Actions: **"Rotate this theme"** (primary), which calls `setSelected([key])`, `setMode` unchanged, and `start()`; **"Add to rotation"** / **"Remove from rotation"**, which toggles membership; and "GitHub ↗" when `repo` is set.
  - A grid of wallpapers (adaptive, min 420) with a caption of the title and "W × H". A "Set as wallpaper" glass button appears on hover and calls `controller.setSingle`.
- Viewer: an overlay over the window (black at 92%) with a top bar (title, "Theme · W × H · i / n", "Set as wallpaper", "Show in Finder", ✕). It shows the 2560 px thumbnail first, then the original with a "Loading full resolution…" label. ←/→ wrap around and Esc closes. Clicking the backdrop closes it.
- [ ] **Step 1:** Implement both views.
- [ ] **Step 2:** Run `build.sh` and check by hand. Open Cosmos and click a picture: the viewer opens, the arrows cycle with wrap-around, and Set as wallpaper makes `osascript ... get picture of current desktop` return that file while the rotation bar shows paused. Press Esc twice to get back to the gallery. Check that "Rotate this theme" starts rotation with only that theme ticked.
- [ ] **Step 3:** Run `swift test`. Expected: all core tests still PASS.
- [ ] **Step 4:** Commit: `feat: theme detail and viewer`.
