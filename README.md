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

It's a small, native SwiftUI app. It has no accounts and no tracking, and it only goes online for the few things listed under [Privacy and network](#privacy-and-network).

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

Open **Discover** for a grid of every theme on [themes.omarchy.org](https://themes.omarchy.org), built into the app.
Each tile shows a preview, the theme's name, author, wallpaper count, ★ stars and colors. Click one to open its page:
the wallpapers, the author's description, tags, palette and license. Click **Add to Backgrounds** and the app downloads
its wallpapers, colors and GitHub link straight into your library. It shows up in the gallery right away. Themes you
already have are marked **In library**, and adding never replaces a folder you put there yourself; if it has to replace its own earlier copy, the old one goes to the Trash. Wallpapers on a theme page load by themselves unless the theme is large, in which
case a **Load wallpapers** button shows the size first. Click one to see it full screen.

Search by name, artist, tag or color. You can search by color two ways: type a hex color
(`#ff8800`, `#f80`, or six digits like `ff8800`) and the closest accent colors come first; or type a color
name such as `teal`, `violet` or `gray`. **More like this** on a theme page finds themes with a similar accent. The
**link** button still takes any themes.omarchy.org or GitHub link, for themes the grid doesn't list.

- **Bookmark** a theme (the bookmark on a tile, or on its page) to save it for later. The **Bookmarked** filter shows
  just those.
- **Follow** an artist from their page, a theme page, or a Library theme page's **About** sidebar. New themes from artists you
  follow get a **NEW** badge, and the **Following** filter shows how many there are. A theme you were already able to see
  when you followed the artist is never new.
- **Artists** (the people button in the toolbar) lists everyone you follow, then **Suggested for you**: artists whose
  themes you already have or bookmarked come first, then the most installed. Click an artist, or an author's name on any
  theme page, for their page: their picture, bio, location and website from GitHub, how many themes, wallpapers,
  installs and stars they have, and every theme they've published.
- **Release alerts** are off by default. Turn on **Notify me about new themes from artists I follow**, in **Settings**
  or at the top of the Following view, and macOS notifies you when someone you follow publishes. Clicking the notification
  opens Discover on Following.
- **Updates** appear for themes you added from Discover. When the artist changes a theme's wallpapers, its tile and its
  page in the Library show **Update available**. Click **Update** to download the new and changed pictures, or turn on the
  **Updates Available** filter and click **Update All**. Pictures the artist removed are moved to the Trash, never deleted outright, and only if Backgrounds downloaded them and they're still in the folder under the name it saved them with. When the artist changes a picture you had edited, your version goes to the Trash before the new one takes its place. Anything it isn't sure it put there is left alone. An update never
  deletes a picture you added yourself, never undoes **Skip in rotation**, and never touches themes you added any other way.

<img src="docs/images/discover.jpg" alt="The Discover screen: a grid of themes from the Omarchy marketplace, each with a desktop preview, name, author, wallpaper count and stars, under a toolbar with search, sort, filter and refresh" width="100%">

<img src="docs/images/artist.jpg" alt="An artist page in Discover: the artist's picture, name and bio, counts of themes, wallpapers, installs, stars and GitHub followers, Following and GitHub buttons, and a grid of every theme they've published" width="100%">

### 🔎 Sort and filter

In the Library, sort by **Recently Added**, **Name**, **Most Wallpapers** or **Author**. Filter to your favorites, what's
in rotation, what you added from Discover, Dark or Light themes, or any set of authors. Newly added themes get a **NEW**
badge.

Discover has its own sort and filters. Sort by **Trending**, **Most Installed**, **Most Stars**, **Newest**,
**Recently Updated**, **Most Wallpapers** or **Name**. Filter by Dark or Light, **Featured**, **New** (listed in the last
two weeks), **Updates Available**, **Bookmarked**, **Following**, **In Library** or **Not in Library**, and **Color**.
Your choices are remembered, and **Clear Filters** resets them.

<table>
  <tr>
    <td valign="top"><img src="docs/images/sort.png" alt="Discover's Sort menu: Trending, Most Installed, Most Stars, Newest, Recently Updated, Most Wallpapers, Name"></td>
    <td valign="top"><img src="docs/images/filter.png" alt="Discover's Filter menu: Appearance, Featured, New, Updates Available, Bookmarked, Following, In Library or not, and Color"></td>
  </tr>
</table>

### 🔁 See what's in rotation

The bar at the bottom always says how much is in rotation, like **33 wallpapers · 8 themes**. Click it and a drawer
slides up with everything in one place:

- **Up next:** what's on your desktop now and the next twelve pictures, in the order they'll appear. Click one to show
  it now, or **Reshuffle** for a new random order.
- **Themes in rotation:** every theme you've picked, side by side, with all of its wallpapers. Click a picture to show
  it now, hover for the eye button to skip it (skipped ones are greyed out), or **Remove** the whole theme.
  Right-click for **View Full Size** and **Show in Finder**.

**Clear All** empties the rotation, with Undo. Press `Esc` or click outside to close the drawer.

<img src="docs/images/rotation.jpg" alt="The In rotation drawer over the library: a header reading 33 wallpapers, 8 themes, 9 skipped; an Up next grid starting with the picture on the desktop and twelve numbered pictures after it; and below, each theme in rotation as a card with its wallpapers" width="100%">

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
- Right-click any theme to favorite it, add it to or remove it from rotation, rotate only that theme, Show in Finder, Open on GitHub or Move to Trash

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

To run the tests before every push, turn on the repo's git hook once: `git config core.hooksPath .githooks`.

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
| `/` or `⌘F` | Search (in the Library or Discover) |
| `Esc` | Clear search, close the viewer or the rotation drawer, or go back |
| `←` `→` | Previous / next wallpaper in the viewer |
| `⌘R` | Rescan the library |
| `⌘[`, mouse back button, swipe right | Go back |
| `Return` / `Space` on a focused card | Open the theme / add it to or remove it from rotation (Library). `Return` opens a theme in Discover |
| `⌘,` | Settings |

Backgrounds works with VoiceOver and respects Reduce Motion.

## How it works

- **`Sources/BackgroundsCore`** holds the logic: library scanning, metadata, palette and brightness analysis, thumbnails,
  the rotation engine and schedule, sorting and filtering, the marketplace catalog, Discover search, the theme installer and updater and the GitHub repo info cache. It's covered by tests (`swift test`).
- **`Sources/Backgrounds`** is the SwiftUI/AppKit app: the gallery, theme pages, viewer, the native Discover grid and theme pages, settings, the menu bar
  and the `NSWorkspace` wallpaper setter.
- The app rotates the wallpaper itself rather than using macOS's folder rotation, so it needs to be running. That's why it
  starts at login. macOS applies the wallpaper to the current Space on each display.

### Privacy and network

Backgrounds goes online in a few places, and nowhere else:

- **Discover** loads the marketplace's theme list and preview images from cdn.themes.omarchy.org, and the install counts
  from themes.omarchy.org. It does this when you open Discover, if the saved copy is more than six hours old or missing,
  and whenever you press ↻. Wallpapers come from raw.githubusercontent.com, and every download is checked to be a real
  image before it's kept. Adding a theme from the grid makes no GitHub API call, but adding one from a pasted GitHub link
  makes one.
- **Checking for theme updates** happens when Backgrounds starts and when the Library rescans, using the saved theme list,
  even if you haven't opened Discover. When a theme you added from Discover has a newer version listed, the app asks
  GitHub (api.github.com) for that theme's file list to see what changed. That's one call per theme (GitHub allows 60 an
  hour), tried again at the next Library rescan if it fails, only for themes added from Discover, and it never contacts
  the marketplace.
- **Theme pages** look up the theme's GitHub repo for the About sidebar, at most once a day per repo. The answer is cached,
  so pages still work offline. Turn this off in **Settings → Theme pages → Show GitHub info**.
- **Artists**: the artists list loads each artist's picture from github.com as it scrolls into view, and an artist's page
  asks GitHub (api.github.com) for their profile, at most once a day per artist. Both are cached, and the same
  **Show GitHub info** switch turns them off; artists then show an initial instead of a picture.
- **Update check**: once a day, one request for this repo's latest release. Nothing about you or your library is sent.
  Turn it off in **Settings → Updates**.
- **Release alerts**: only if you turn them on. Backgrounds then loads the marketplace's theme list and install counts
  (from the same two hosts) when it starts and every six hours, even when only the menu bar is running. Turn them off and it stops.

Your bookmarks, the artists you follow and your alert state stay on your Mac, and nothing about you is sent anywhere.
Settings stay in the app's preferences, and thumbnails and the saved theme list are cached in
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
