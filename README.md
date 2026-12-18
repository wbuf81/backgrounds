# Backgrounds

A native macOS app for browsing a local collection of wallpaper themes and putting them on your desktop. Pick one or more themes, choose **Shuffle** or **In order** and an interval, and Backgrounds rotates your wallpaper from the menu bar. It was built for [Omarchy](https://omarchy.org)-style theme wallpapers, but works with any folders of images.

![Backgrounds gallery](docs/screenshot.png)

## Features

- **Gallery** of every theme with mosaic previews and color swatches. Search (`/`), sort by Recently Added, Name, Most Wallpapers or Author, and filter by favorites, rotation, Discover, Dark/Light or author. New arrivals get a **NEW** badge
- **Favorites** (♥) and a right-click menu on every theme: Show in Finder, Open on GitHub, Move to Trash
- **Skip individual wallpapers**: keep a theme in rotation but leave out the pictures you don't like, from the theme page or the viewer
- **Rotation**: tick any number of themes to mix them into one pool. Shuffle never repeats a picture until it has shown them all. Intervals run from every 5 minutes to every day, or on login/wake
- **Menu bar** item with the current picture, Next and Pause, so the app keeps rotating with its window closed. It starts at login
- **Discover**: browse the [Omarchy theme marketplace](https://themes.omarchy.org) inside the app and click **Add to Backgrounds** on any theme to download its wallpapers, colors and link into your library. You can also paste a theme or GitHub link
- **Theme pages** and a full-screen **viewer** (← → Esc) with one-click *Set as wallpaper*
- **Ambient backdrop**: the window's background is a blurred, darkened copy of your current wallpaper
- Picks up new theme folders automatically, or press ↻ / ⌘R
- Mouse back button, ⌘[ and a swipe right go back. Works with VoiceOver and Reduce Motion

## Requirements

- macOS 26 or later
- Xcode 26 (Swift 6.2) to build

## Build and install

```sh
git clone https://github.com/wbuf81/backgrounds.git
cd backgrounds
scripts/build.sh        # builds a release, installs /Applications/Backgrounds.app and opens it
```

The script signs the app ad-hoc by default. If you have an Apple Development certificate, sign with it so macOS remembers the app's Documents permission across rebuilds:

```sh
security find-identity -v -p codesigning           # find your certificate's SHA-1
echo 'SIGN_IDENTITY=<sha1>' > scripts/signing.local # git-ignored
```

Run the tests with `swift test`.

## Your wallpaper library

By default Backgrounds reads `~/Documents/Backgrounds`. You can choose any other folder in **Settings (⌘,)**. Inside it, each *source* folder holds *theme* folders of images:

```
Backgrounds/
├── bjarneo/
│   ├── Nord/            borealis-6k.jpg, drift-6k.jpg, …
│   └── Tokyo Night/     …
├── someuser/
│   └── Last Horizon/    last-horizon-1.jpeg, …
└── themes.json          (optional)
```

Supported formats are JPEG, PNG and WebP. The easiest way to add Omarchy themes is **Discover** (above): it downloads the images in a theme repo's `backgrounds/` folder into `Backgrounds/<owner>/<Theme Name>/` and adds the theme to `themes.json`. You can also copy folders in by hand.

### Optional `themes.json`

Without metadata, Backgrounds takes a theme's colors from its images, decides Dark or Light from their brightness, and turns file names into titles. To set these yourself, add a `themes.json` at the library root:

```json
{
  "someuser": {
    "Last Horizon": {
      "display": "Last Horizon",
      "light": false,
      "colors": ["#c38b7b", "#87a9b0", "#b59790", "#c4d8e2", "#a5a0b6"],
      "repo": "https://github.com/someuser/omarchy-lasthorizon-theme",
      "works": { "last-horizon-1": "Gaze" }
    }
  }
}
```

Every source except `bjarneo` is keyed by folder name. `bjarneo` is keyed by the folder name lowercased, with accents and punctuation removed, for example `rosepinedawn`. `works` maps a file name, without its extension or a `-6k` suffix, to a title. `scripts/extract_meta.py` is a one-time helper that built the original metadata from an HTML gallery.

## How it works

- `Sources/BackgroundsCore` holds all the logic: library scanning, metadata, palette and brightness analysis, thumbnails, the rotation engine and schedule, and persistence. It's covered by tests in `Tests/`.
- `Sources/Backgrounds` holds the SwiftUI/AppKit app: the gallery, theme pages, viewer, settings, menu bar and the `NSWorkspace` wallpaper setter.
- The app rotates the wallpaper itself; it doesn't use macOS's built-in folder rotation. It must be running to rotate, and it starts at login for that reason.
- macOS applies the wallpaper to the current Space on each display.
- The app only goes online in **Discover**: it loads themes.omarchy.org, makes one unauthenticated GitHub API call per theme you open (GitHub allows 60 an hour), and downloads wallpapers from raw.githubusercontent.com. Every download is checked to be a real image before it is kept. Thumbnails are cached in `~/Library/Caches/io.github.wbuf81.Backgrounds`.

Design notes and the original implementation plan are in [`docs/`](docs/).

## Credits

The wallpapers belong to their artists and theme authors, and none are included in this repository. See [bjarneo's Pristine themes](https://bjarneo.github.io/pristine/), [tcballard's themes](https://github.com/tcballard?tab=repositories) and the [Omarchy theme marketplace](https://themes.omarchy.org).

## License

[MIT](LICENSE)
