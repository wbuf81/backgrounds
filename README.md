<div align="center">

# Backgrounds

**A native macOS gallery and rotator for wallpaper themes.**
Browse your collection, discover new themes, and let your desktop change on its own.

[![Tests](https://github.com/wbuf81/backgrounds/actions/workflows/test.yml/badge.svg)](https://github.com/wbuf81/backgrounds/actions/workflows/test.yml)
![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/images/gallery.jpg" alt="The Backgrounds gallery: a grid of wallpaper themes, each with a mosaic preview, name, wallpaper count and color swatches" width="100%">

</div>

Backgrounds turns a folder of wallpaper themes into something you can browse. Pick one or more themes, choose
**Shuffle** or **In order** and how often to change, and the app rotates your desktop from the menu bar. It was
built for [Omarchy](https://omarchy.org)-style theme wallpapers, and it includes a browser for the
[Omarchy theme marketplace](https://themes.omarchy.org). It also works with any folders of images.

It's a small, native SwiftUI app. It has no accounts and no tracking, and it only goes online when you open Discover.

## Highlights

### 🖼 Themes, your way

Every theme gets its own page with its wallpapers and an **About** sidebar. It shows the author's avatar and profile,
the repo's description, ★ stars, license, last update and tags from GitHub, the palette (click a color to copy it),
and what's in your library. Click ♥ to favorite a theme. **Add to rotation**
mixes it into the pool, and **Rotate this theme** shows nothing else.

Don't like one picture in a theme you otherwise love? **Skip it.** Click the check next to any wallpaper and it
stays out of rotation while the rest of the theme keeps playing.

<img src="docs/images/theme.jpg" alt="The Last Horizon theme page: four wallpapers, two greyed out and labelled 'Skipped in rotation', and an About sidebar with the author's avatar, the repo description, stars, license, tags, GitHub and Marketplace buttons, the color palette and library facts" width="100%">

### 🧭 Discover new themes

Open **Discover** to browse [themes.omarchy.org](https://themes.omarchy.org) inside the app. On any theme, click
**Add to Backgrounds** and the app downloads its wallpapers, colors and GitHub link straight into your library. It shows up
in the gallery right away. You can also paste any theme or GitHub link.

<img src="docs/images/discover.jpg" alt="The Discover screen showing the Kanso theme on the Omarchy marketplace, with an 'Add to Backgrounds' bar at the bottom" width="100%">

### 🔎 Sort and filter

Sort by **Recently Added**, **Name**, **Most Wallpapers** or **Author**. Filter to your favorites, what's in rotation,
what you added from Discover, Dark or Light themes, or any set of authors. Newly added themes get a **NEW** badge.

<table>
  <tr>
    <td valign="top"><img src="docs/images/sort.png" alt="The Sort menu: Recently Added, Name, Most Wallpapers, Author"></td>
    <td valign="top"><img src="docs/images/filter.png" alt="The Filter menu: Favorites, In Rotation, Added from Discover, Appearance and Authors"></td>
  </tr>
</table>

### 🖥 Full-screen viewer

Click a wallpaper to see it full size. Press ← → to page through, **Set as wallpaper** to use it now, and
**Skip in Rotation** to drop it from the pool.

<img src="docs/images/viewer.jpg" alt="The full-screen viewer showing a wallpaper of a figure on a mountain in front of a huge orange sun" width="100%">

### ⏱ Lives in your menu bar

<img src="docs/images/menubar.png" alt="The menu bar panel: a large preview of the current wallpaper with a 'Next in 3 min' badge and a countdown bar, back, pause and next buttons, a shuffle toggle and interval menu, three 'Up next' thumbnails, and an Open Backgrounds button" width="300" align="right">

Close the window and Backgrounds keeps rotating from the menu bar. Its icon is a tiny live thumbnail of your
current wallpaper, and clicking it opens a panel with:

- **Now showing:** a big preview with the theme's colors and a countdown to the next change. Click it to open that theme
- **⏮ ⏸ ⏭** to go back, pause or skip ahead, plus quick toggles for Shuffle and the interval
- **Up next:** the next three wallpapers. Click one to show it now
- A big **Open Backgrounds** button (⌘O)

It starts at login, so your desktop keeps changing after a restart.

- **Shuffle** never repeats a picture until it has shown them all
- Intervals from **every 5 minutes** to **every day**, or **on login/wake**
- The window's background is a soft, blurred copy of your current wallpaper
- Right-click any theme for Show in Finder, Open on GitHub or Move to Trash

<br clear="right">

## Install

You need **macOS 26** or later. It runs on Apple silicon and Intel Macs.

### Download

1. Get **Backgrounds-x.y.zip** from the [latest release](https://github.com/wbuf81/backgrounds/releases/latest).
2. Unzip it and drag **Backgrounds** into **Applications**.
3. Open it. The app isn't notarized by Apple, so macOS blocks the first launch: go to **System Settings → Privacy &
   Security** and click **Open Anyway**. (Or run `xattr -dr com.apple.quarantine /Applications/Backgrounds.app`.)

### Build from source

With **Xcode 26** (Swift 6.2):

```sh
git clone https://github.com/wbuf81/backgrounds.git
cd backgrounds
scripts/build.sh        # builds a release, installs /Applications/Backgrounds.app and opens it
```

### Updates

Backgrounds checks GitHub for a new release once a day. When there is one, an **Update** button appears in the toolbar
and in the menu bar panel. Download the new zip and drag the app into Applications, replacing the old one. Your library,
rotation and settings are kept. You can check by hand, or turn the daily check off, in **Settings → Updates**.

If you built from source, `git pull` and run `scripts/build.sh` again.

On first launch macOS asks whether Backgrounds may read your Documents folder. That's where your library lives by
default.

<details>
<summary><b>Signing with your own certificate (optional)</b></summary>

<br>

The script signs the app ad-hoc by default. If you have an Apple Development certificate, sign with it so macOS
remembers the app's Documents permission across rebuilds:

```sh
security find-identity -v -p codesigning           # find your certificate's SHA-1
echo 'SIGN_IDENTITY=<sha1>' > scripts/signing.local # git-ignored
```
</details>

<details>
<summary><b>Publishing a release (maintainers)</b></summary>

<br>

```sh
scripts/release.sh 1.2
```

From a clean, pushed `main`, this:
- bumps the version in `Resources/Info.plist`
- runs the tests
- builds a universal, ad-hoc-signed app and zips it
- commits and tags `v1.2`, then pushes
- creates the GitHub release with the zip and install notes

Apps that are already installed find out about it on their next daily check.
</details>

## Your wallpaper library

By default Backgrounds reads `~/Documents/Backgrounds`. You can choose any other folder in **Settings (⌘,)**. Each *author*
folder holds *theme* folders of images:

```
Backgrounds/
├── bjarneo/
│   ├── Nord/            borealis-6k.jpg, drift-6k.jpg, …
│   └── Tokyo Night/     …
├── HANCORE-linux/
│   └── Last Horizon/    last-horizon-1.jpeg, …
└── themes.json          (optional)
```

JPEG, PNG and WebP are supported. The easiest way to fill the library is **Discover**, but you can also drop folders in by
hand. Backgrounds notices new folders when you switch back to it, or press ↻ / ⌘R.

<details>
<summary><b>Optional <code>themes.json</code> metadata</b></summary>

<br>

Without metadata, Backgrounds takes a theme's colors from its images, decides Dark or Light from their brightness, and
turns file names into titles. To set these yourself, add a `themes.json` at the library root. Discover writes entries
here for you.

```json
{
  "HANCORE-linux": {
    "Last Horizon": {
      "display": "Last Horizon",
      "light": false,
      "colors": ["#c38b7b", "#87a9b0", "#b59790", "#c4d8e2", "#a5a0b6"],
      "repo": "https://github.com/HANCORE-linux/omarchy-lasthorizon-theme",
      "works": { "last-horizon-1": "Gaze" }
    }
  }
}
```

Every author except `bjarneo` is keyed by folder name. `bjarneo` is keyed by the folder name lowercased, with accents
and punctuation removed, for example `rosepinedawn`. `works` maps a file name, without its extension or a `-6k` suffix,
to a title. `scripts/extract_meta.py` is a one-time helper that built the original metadata from an HTML gallery.
</details>

## Keyboard and mouse

| Shortcut | Action |
|---|---|
| `/` | Search |
| `Esc` | Clear search, close the viewer, or go back |
| `←` `→` | Previous / next wallpaper in the viewer |
| `⌘R` | Rescan the library |
| `⌘[`, mouse back button, swipe right | Go back |
| `Return` / `Space` on a focused card | Open the theme / add it to or remove it from rotation |
| `⌘,` | Settings |

Backgrounds works with VoiceOver and respects Reduce Motion.

## How it works

- **`Sources/BackgroundsCore`** holds the logic: library scanning, metadata, palette and brightness analysis, thumbnails,
  the rotation engine and schedule, sorting and filtering, the theme installer and the GitHub repo info cache. It's covered by tests (`swift test`).
- **`Sources/Backgrounds`** is the SwiftUI/AppKit app: the gallery, theme pages, viewer, Discover, settings, the menu bar
  and the `NSWorkspace` wallpaper setter.
- The app rotates the wallpaper itself rather than using macOS's folder rotation, so it needs to be running. That's why it
  starts at login. macOS applies the wallpaper to the current Space on each display.

### Privacy and network

Backgrounds goes online in three places, and nowhere else:

- **Discover** loads themes.omarchy.org, makes one unauthenticated GitHub API call per theme you open (GitHub allows 60
  an hour), and downloads wallpapers from raw.githubusercontent.com. Every download is checked to be a real image before
  it's kept.
- **Theme pages** look up the theme's GitHub repo for the About sidebar, at most once a day per repo. The answer is cached,
  so pages still work offline. Turn this off in **Settings → Theme pages → Show GitHub info**.
- **Update check**: once a day, one request for this repo's latest release. Nothing about you or your library is sent.
  Turn it off in **Settings → Updates**.

 Settings stay in the app's preferences, and thumbnails are cached in
`~/Library/Caches/io.github.wbuf81.Backgrounds`.

Design notes and the original implementation plan are in [`docs/`](docs/).

## Credits

The wallpapers belong to their artists and theme authors, and none are included in this repository. The screenshots
show themes by [bjarneo](https://bjarneo.github.io/pristine/), [tcballard](https://github.com/tcballard?tab=repositories),
[HANCORE-linux](https://github.com/HANCORE-linux), [TammyX44](https://github.com/TammyX44),
[OldJobobo](https://github.com/OldJobobo) and others from the [Omarchy theme marketplace](https://themes.omarchy.org).
Go give them a star.

## License

[MIT](LICENSE)
