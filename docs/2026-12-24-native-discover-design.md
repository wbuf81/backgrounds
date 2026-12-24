# Native Discover: catalog grid, search, updates, bookmarks and following — design

Date: 2026-12-24
Status: built

## Intent

Make Discover part of the app instead of a website inside it. Today Discover is a web view on
themes.omarchy.org with an "Add" bar, and it finds each theme's repo by reading the page's HTML.
The marketplace now publishes a JSON catalog, so the app can show its own grid of themes with
search, sorting and filters, tell when an added theme has changed, and remember themes and
artists the user cares about.

The ideas come from [tahayvr/omarchy-theme-marketplace-plugin](https://github.com/tahayvr/omarchy-theme-marketplace-plugin),
which does this for the Omarchy desktop. Wes asked for five of them:

1. A native Discover grid built from the catalog
2. Search, sort and filter in Discover
3. Updates for themes already added
4. Search by color
5. Bookmarks and following artists

## What we found

Checked against the live catalog on 2026-12-24.

- `https://cdn.themes.omarchy.org/v1/catalog.json` is public (`access-control-allow-origin: *`,
  `cache-control: public, max-age=300`, sends an ETag). It is 412 KB and lists 1,013 themes.
  `schema_version` is 1. No usage terms are published; `robots.txt` allows everything but `/random`.
- Each theme has: `slug`, `name`, `repo` (GitHub URL), `author.login`, `description`, `license`,
  `mode` (`dark`/`light`), `hue` (one of red, orange, yellow, green, teal, blue, purple, pink, gray),
  `colors` (accent, background, foreground and terminal colors), `backgrounds.count`,
  `backgrounds.has_video`, `backgrounds.total_bytes`, `installed_files` (every file path),
  `commit` (the commit the marketplace validated), `preview.thumb` (480 px webp), `preview.src`
  (1200 px webp), `preview.placeholder` (a color), `stars`, `added_at`, `pushed_at`, `tags`,
  `featured`, `archived`.
- **The previews are screenshots of a themed Linux desktop**, with terminal windows over a
  wallpaper. They are not clean wallpapers.
- Wallpapers are the image files directly inside `backgrounds/`. Sub-folders (`intros/`, `loops/`)
  hold videos. One listed theme has no still image at the top level of `backgrounds/`.
- `https://themes.omarchy.org/api/metrics.json` (13 KB) gives install counts per slug:
  `total`, `week`, `month`. Only 294 themes have an entry and the numbers are small.
- `catalog.json` also has a top-level `collections` list (four today, each a slug, title,
  description and ordered theme slugs). Collections are out of scope for this work.
- In Wes's own library, 60 of 67 themes have a repo that is in the catalog, but most were not
  added through Discover: 46 are hand-curated `bjarneo` folders whose file names share nothing
  with the repo's. Anything that matched those by repo and compared file names would offer 48
  false updates and download duplicate pictures.
- 481 distinct authors. 410 themes have no license recorded.

How the app works today:

- `DiscoverModel` owns a `WKWebView`; `Marketplace.listing(fromHTML:)` scrapes the repo, name and
  author from a theme page. `ThemeInstaller.inspect` calls the GitHub tree API (60 calls an hour
  without sign-in) to list `backgrounds/`, then `install` downloads each image from
  `raw.githubusercontent.com/<owner>/<repo>/HEAD/…` into `<library>/<owner>/<Theme Name>/` and
  writes an entry in `<library>/themes.json` (`ThemeMeta`).
- Nothing records which commit was downloaded, so the app cannot tell when a theme has changed.
- Library sort/filter is `BrowseOptions` in `BackgroundsCore`; favorites and browse options are
  stored through `SettingsStore` (UserDefaults).
- The app goes online for: Discover, GitHub repo details on theme pages, and the daily app update check.

## Approaches

**A. Native Discover replaces the web view.** *Chosen by Wes.* One look across the app, every
feature here has a natural home, and the HTML scraping goes away. The cost is that the
marketplace's own theme pages are one click away in the browser instead of inside the app.

**B. Native grid, with theme pages still shown in the web view.** Less to build, but two looks in
one screen, the scraping stays, and Bookmark and Follow have nowhere to live on a web page.

**C. Keep the web view and add catalog data around it.** Dropped: search, color and updates all
need the app's own list of themes anyway.

## Goals

- Browse all marketplace themes in a native grid that looks like the Library.
- Find a theme by name, artist, tag, description or color.
- Add a theme without spending a GitHub API call.
- See when an added theme has changed, and update it without losing the user's own choices.
- Save themes for later, and follow artists.

## Non-goals

- Video wallpapers, intros and loops. They are never downloaded.
- Installing the Omarchy theme itself (terminal colors and so on).
- Curated collections.
- Accounts, sign-in or GitHub tokens.
- Sending anything about the user to the marketplace.

## Anti-goals

- An update must never delete a picture the user added to a theme folder by hand, and must never
  undo a "Skip in rotation" choice.
- The app must not contact the marketplace in the background unless the user turned on release alerts.
- Discover must not become unusable when the catalog cannot be fetched or its format changes.

## Design

Decisions marked *(call)* were made by Claude, not by Wes; they are listed again at the end.

### Catalog

- A `Catalog` type in `BackgroundsCore` fetches and parses `catalog.json` and `metrics.json`
  through the existing `HTTPClient`, so tests can inject fixtures.
- Both files are cached in the app's Caches folder. The catalog is re-fetched when Discover opens
  and the cached copy is older than six hours, or when the user presses Refresh; requests send
  `If-None-Match` with the stored ETag. Metrics follow the same rule and are optional: without
  them the install-based sorts are not offered. *(call)*
- Offline or on an error, the cached copy is shown with a one-line notice and a Retry button.
  With no cached copy, Discover shows an error state with Retry and "Open marketplace in browser".
- If `schema_version` is not 1, Discover says an app update is needed and offers the browser. *(call)*
- Themes are hidden when they are `archived` or have no still image directly in `backgrounds/`. *(call)*
- A theme's wallpapers are the `installed_files` matching `backgrounds/<file>` with extension
  jpg, jpeg, png or webp. Nothing in a sub-folder. This is narrower than today's installer, which
  takes images at any depth.

### Discover grid

```
 Library | Discover     [ Search name, artist, tag or color ]   Sort: Trending ▾   Filter ▾   ↻
 1,012 themes                                                            [ Paste a GitHub link ]
 ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐
 │ preview  │ │ preview  │ │ preview  │ │ preview  │
 │          │ │    ✓     │ │    ↑     │ │    🔖    │   ✓ in library   ↑ update   🔖 bookmarked
 └──────────┘ └──────────┘ └──────────┘ └──────────┘
 Kanso         Last Horizon  Dune          Nord
 author · 12 wallpapers · ★41
```

- Tiles reuse the Library card's look: preview image, name, author, wallpaper count, stars, and
  the accent/background/foreground colors as swatches. A corner badge shows In library, Update
  available, or Bookmarked. Hovering shows a bookmark button, like the heart in the Library.
- The tile image is `preview.thumb`, loaded lazily, cached on disk by slug and commit, with
  `preview.placeholder` as the background while it loads.
- Clicking a tile opens the Discover theme page. Back and Esc return to the grid at the same
  scroll position.
- The web view, `Marketplace.listing(fromHTML:)`, its fixture and its tests are removed.
- The link box stays, for themes that are not listed. A GitHub link uses today's path (tree API
  at `HEAD`). A themes.omarchy.org theme link opens that theme's native page if the slug is in
  the catalog, otherwise opens the browser. *(call)*

### Search, sort and filter

- **Search** matches every typed word against name, slug, author, tags, description and hue.
- **Sort**: Trending (installs this week, then stars), Most Installed, Most Stars, Newest
  (`added_at`), Recently Updated (`pushed_at`), Most Wallpapers, Name. Default is Trending;
  when metrics are missing the default is Most Stars. *(call)*
- **Filter**: Dark / Light, Featured, New (listed in the last 14 days), In Library / Not in
  Library, Updates Available, Bookmarked, Following, and a row of nine hue chips.
- Sort and filters are remembered between launches, as the Library's are. Search text is not.
- The count above the grid reflects the current search and filters. An empty result says why and
  offers "Clear filters".

### Color search

- A search word that is a hex color (`#ff8800` or `ff8800`) finds themes whose accent is near it,
  nearest first, replacing the chosen sort while it is in the search box. Distance is measured in
  OKLab. A cutoff keeps clearly unrelated colors out. *(call: the cutoff value is the builder's.)*
- A color name finds themes with that `hue`. Common synonyms map to the nine hues (cyan → teal,
  violet → purple, grey → gray, and so on). Color names combine with other words.
- **More like this** on a theme page searches by that theme's accent.
- Color search is Discover only. The Library's stored colors are mostly the terminal palette
  (red, green, blue…), so nearly every theme would match every color name there. *(call)*

### Discover theme page

Laid out like the Library theme page: pictures on the left, an About sidebar on the right.

- Left: the large preview (`preview.src`), labelled as a desktop preview, then the theme's actual
  wallpapers. Wallpapers are fetched from GitHub at the catalog commit, downsampled and cached.
  They load automatically when `backgrounds.total_bytes` is 40 MB or less; above that a button
  "Load wallpapers (about N MB)" loads them. Clicking one opens the existing full-screen viewer
  without the Set/Skip actions. *(call)*
- Sidebar: name, author (click to see everything by them), description, tags (click to search),
  the palette (click a color to copy, as today), stars, license, listed date, last updated,
  wallpaper count and approximate size, and "Includes video, which Backgrounds doesn't download"
  when `has_video` is true.
- Actions: **Add to Backgrounds** (then progress with Cancel, then **In your library · Show**),
  **Update** when one is waiting, **Bookmark**, **Follow <author>**, **More like this**,
  **Open on marketplace**, **Open on GitHub**.

### Adding a theme

- For a catalog theme the installer takes the file list and commit from the catalog and downloads
  from `raw.githubusercontent.com/<owner>/<repo>/<commit>/<path>`. No GitHub API call.
- Everything else stays: staging folder, each file checked to be a real image, nothing added if a
  download fails, destination `<library>/<owner>/<Theme Name>/`, palette from `colors.toml`.
- The `themes.json` entry also records the marketplace `slug`, the `commit`, and one record per
  wallpaper the catalog listed: its path in the repo, its git blob hash (SHA-1 of
  `"blob <size>\0"` + contents, computed locally), and the local file name, or a marker that it
  was not kept (it failed the real-image check). These fields are optional, so existing libraries
  keep working.
- The app does not request `/v1/themes/<slug>.json` on install. That request is how the
  marketplace counts Omarchy installs, and adding wallpapers to a Mac is not one. *(call)*

### Updates

- **Only themes the app added through Discover can be updated**: those with a recorded slug, or
  marked `discover` in `themes.json`. Themes the user put in the library by hand are never
  offered an update and never changed, even when their repo is in the catalog. *(call)*
- Under `bjarneo`, whose `themes.json` entries are shared by every folder whose name normalizes
  the same, the `discover` mark alone does not make a theme updatable. An install records the
  exact folder name in the entry (`folder`), and the slug, commit and file records count only
  for that folder; an entry without `folder` gives them to no folder. Adding a `bjarneo` theme
  is refused when its entry already exists and was not written for that theme.
- "In library" on a Discover tile is wider: it is shown for any library theme whose repo matches. *(call)*
- A theme has an update when the catalog commit differs from the recorded one **and** the
  wallpapers differ from the recorded ones: a path was added or removed, or a blob hash changed.
  The comparison is against the records, not against what is on disk, so a picture the user
  deleted does not come back unless the artist changes it. The new commit's paths come from the
  catalog; its hashes come from one GitHub tree API call, made only for updatable themes whose
  commit changed, and cached per commit. If the wallpapers are identical and the hashes were fetched, the new commit is
  recorded quietly. If the API call fails, only added and removed paths count, and a commit that then looks unchanged is not recorded, so the theme is checked again later. *(call)*
- A Discover theme added before this release has no records. On first sight it is adopted
  quietly, with no update offered: the current catalog commit is recorded, each local file whose
  name matches a catalog wallpaper is hashed and recorded, and catalog wallpapers missing from
  the folder are recorded as not kept. Later changes by the artist then show up normally. *(call)*
- **Update** downloads added and changed wallpapers, then:
  - replaces a changed file in place under its recorded local name, so "Skip in rotation"
    choices survive;
  - saves an added file under its own name, or under a numbered name (`sunset-2.jpg`) if a file
    the app has no record of already has that name; *(call)*
  - moves a file to the Trash only if the app downloaded it in this release or later and the
    theme no longer includes it; files adopted from before this release are replaced when they
    change but never removed; *(call)*
  - never touches files the app has no record of.
  It then shows a notice such as "Last Horizon updated: 3 new, 1 removed".
- Updates appear as: a badge on the tile and theme page in Discover, the Updates Available filter
  with **Update All**, and an "Update available" badge on the theme's card and page in the Library.
- Update checks use whichever catalog is cached. They add no network use of their own beyond the
  tree API call above.

### Bookmarks and following

- **Bookmarks** are a set of slugs; **follows** are a set of author logins (compared without case).
  Both are stored through `SettingsStore`, like favorites. A bookmark whose theme leaves the
  catalog is kept but not shown.
- Bookmarking works from the tile and the theme page. Following works from the Discover theme
  page, and from the Library theme page's About sidebar when that theme's author is in the catalog. *(call)*
- The Bookmarked and Following filters show just those themes and combine with search and the
  other filters.
- The app keeps two sets of slugs. **Known** is every slug it has seen in the catalog; it is
  filled on the first catalog load, and following an artist adds that artist's current themes, so themes already
  listed never count as new and another followed artist's unseen new themes stay new. A theme by a followed artist that is not in Known is **new from
  someone you follow**: it gets a NEW badge and the Following filter shows a count. It joins
  Known, and the badge goes, once the user has opened its page or left the Following view after
  seeing it there. **Announced** is every slug a notification has covered, so the six-hourly
  check never notifies about the same theme twice. *(call)*
- **Release alerts** are off by default, with a switch in Settings and in the Following view.
  While on, the app refreshes the catalog at launch and every six hours, including when only the
  menu bar is running, and posts one macOS notification when followed artists have published new
  themes ("2 new themes from HANCORE-linux and TammyX44"; with three or more artists, "… from A and 2 others"). Clicking it opens Discover filtered to
  Following. Turning alerts on asks for notification permission; if it is refused the switch
  turns back off and says why. A failed check is retried within the hour. Unfollowing the last
  artist turns alerts off. *(call: same behaviour as the plugin.)*

### Privacy

- Requests go to `cdn.themes.omarchy.org`, `themes.omarchy.org/api/metrics.json`,
  `raw.githubusercontent.com` and `api.github.com`, with the existing `Backgrounds-macOS`
  User-Agent and nothing else about the user.
- Bookmarks, follows and alert state stay on the Mac.
- The README's "only goes online when you open Discover" line is rewritten to describe what the
  app actually does, including release alerts.

## Build order

Each stage leaves the app working and could ship alone.

1. Catalog, native grid, theme page, adding from the catalog; web view removed.
2. Search, sort and filter; color search.
3. Bookmarks.
4. Updates.
5. Following and release alerts.

Then README and screenshots, and release as 1.2.

## Testing

Logic goes in `BackgroundsCore` with tests, as today; views stay thin.

- Catalog parsing from a trimmed copy of the real catalog, including a missing optional field, an
  archived theme, a theme with no still images, and an unknown `schema_version`.
- Caching: fresh, stale, 304 Not Modified, offline with and without a cached copy.
- Search, each sort and each filter, alone and combined; missing metrics.
- Color: hex parsing, OKLab distance ordering, name synonyms.
- Installer: URLs use the catalog commit; only top-level still images; recorded slug, commit and
  per-file records, including files not kept; older `themes.json` entries still load.
- Updates: added, removed and changed files; unchanged wallpapers under a new commit; hand-added
  themes never offered an update (including `bjarneo` entries and folders with no images);
  adopting a pre-release Discover theme; a user-deleted file not returning; a name collision with
  a user file; adopted files never trashed; user-added files untouched; skipped wallpapers still
  skipped; tree API failure.
- Following: new-theme detection, nothing announced on first load or for themes listed before the
  follow, the badge clearing after viewing, no repeat notification, alerts switching off with the
  last unfollow.

## Left to the builder

- Type and file names, and how `DiscoverModel` is restructured.
- Grid column sizing, image loading concurrency and cache pruning.
- Keyboard shortcuts beyond Back/Esc and ⌘F for search.
- The color distance cutoff and the synonym list.
- Exact wording of notices and empty states, in the app's existing voice.

## Calls made by Claude, for Wes to check

1. Only themes added through Discover get updates. Hand-curated folders are never touched.
2. The app does not ping the marketplace's install counter when a theme is added.
3. On update, wallpapers the artist removed go to the Trash; your own files are never touched,
   and a picture you deleted stays deleted.
4. An update is only shown when wallpapers actually changed, not for every new commit.
5. Discover themes you already have are adopted quietly, with no update offered on day one.
6. The Discover theme page loads the real wallpapers from GitHub (automatically up to 40 MB).
7. Release alerts are off by default, and background catalog checks happen only while they are on.
8. A NEW badge from a followed artist stays until you have looked at it.
9. Themes with only video, and archived themes, are hidden.
10. Default sort is Trending.
11. Color search is in Discover only, not the Library.
12. Following is offered on Library theme pages too.
13. Pasted GitHub links still work the old way, for unlisted themes.
