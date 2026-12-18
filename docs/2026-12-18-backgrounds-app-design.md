# Backgrounds — native macOS wallpaper app — design

Date: 2026-12-18

## Intent

`Backgrounds Gallery.html` lets you browse a local wallpaper collection, but it can't
actually set a wallpaper. It copies a Terminal command or a folder path and sends you
to System Settings. The app should look and feel like that gallery while doing the
work itself: you pick one or more themes, choose shuffle or in-order rotation and an
interval, and the Mac's wallpaper changes. You can also set any single picture with
one click.

## Goals

- A native Mac app that recreates the gallery's look: the dark UI, theme cards with
  mosaic thumbnails and color swatches, search, source filter (All / bjarneo /
  tcballard), tone filter (All / Dark / Light), the theme detail view and the
  full-screen viewer with ←/→ navigation.
- Reads `~/Documents/Backgrounds/<source>/<theme>/*.{jpg,png,webp}` directly. A new
  theme folder shows up without rebuilding anything.
- **Pick themes:** each card has a checkbox. Every picture in the ticked themes goes
  into one rotation pool. Picking one theme is the common case.
- **Mode:** Shuffle (default) picks at random and won't repeat a picture until the
  whole pool has been shown. In order goes through the pool alphabetically by
  theme, then by file, and wraps around at the end.
- **Interval:** 5 min, 15 min, 30 min, 1 hour, 1 day, or "On login / wake".
- **Set as wallpaper** on any single picture (from the detail view or the viewer)
  sets it right away and pauses rotation.
- The same picture goes on every connected screen.
- A menu-bar item: current picture name and theme, Next, Pause/Resume, Open
  Backgrounds, Quit.
- Starts at login, so rotation keeps working.

## Non-goals

- A different picture on each screen.
- Downloading or updating themes from GitHub (the repo links stay as plain links).
- Mac App Store distribution, sandboxing, notarization.
- Turning on macOS's built-in folder rotation. It can't be controlled reliably from
  code, so the app rotates by itself instead.

## Anti-goals

- It must not feel like a web page in a box: native scrolling, native window, a fast start.
- Rotation must not quietly stop. After sleep or a restart it picks up where it left
  off. If a picture is missing (deleted folder) it skips it rather than getting stuck.
- It must not use noticeable CPU or memory while idle in the menu bar.

## Constraints

- macOS 27, Apple Silicon. Xcode with Swift 6.4 is installed.
- Setting the wallpaper uses `NSWorkspace.shared.setDesktopImageURL(_:for:options:)`
  for each `NSScreen`. Known limit: macOS applies it to the **current Space** on each
  screen. Accept that for v1 and mention it in the About/help text.
- The collection is about 1.6 GB, 256 images, some of them 6K and 8K. Thumbnails have
  to be generated (ImageIO downsampling) and cached in `~/Library/Caches`, and full
  images loaded only in the viewer.
- Theme metadata (display names, color swatches, light/dark, repo URL, artwork titles)
  lives only inside the HTML today, in the `BJ` and `DATA.tc` blobs. Pull it out once
  into `~/Documents/Backgrounds/themes.json`, which the app reads. Themes with no entry
  fall back the way the HTML does: palette taken from the images, light/dark from
  average brightness, title from a cleaned-up file name (same rules as `prettify()`).

## Approaches considered

1. **Native SwiftUI app.** *Chosen.* Real Mac feel, reads folders live, proper
   menu-bar item, small.
2. Wrap the existing HTML in a WKWebView with a native bridge. Fastest to build and
   looks exactly the same, but it keeps the 4.6 MB HTML with thumbnails baked in, so
   new folders need a rebuild. That defeats the point.
3. Electron or Tauri. Same drawbacks as option 2, plus a heavy runtime.

## Decided

- SwiftUI and AppKit where needed. One app, with the main window plus a `MenuBarExtra`.
- Closing the main window leaves the app running in the menu bar, and the Dock icon
  hides while no window is open. Quit only from the menu.
- Rotation runs inside the app on a timer. The next-change time is saved, and on wake
  or launch the app changes the picture if that time has passed.
- Saved between launches: ticked themes, mode, interval, paused state, shuffle
  "already shown" list, position for in-order mode, current picture.
- Start at login via `SMAppService.mainApp`, on by default, with a toggle in the
  rotation controls.
- Where the code lives: `~/Vibecoding/BackgroundsApp/` (moved out of `~/Documents` on 2026-12-18 because iCloud Drive sync created duplicate " 2" files that broke the build). The library scan ignores
  `app/`, `docs/`, dotfiles and anything that isn't a `<source>/<theme>/` folder
  with images.
- Build output is `Backgrounds.app`, signed with the installed "Apple Development"
  identity (not ad-hoc, so rebuilds keep the same identity and macOS doesn't ask for
  Documents access again or leave stale Login Items), copied to `/Applications`.
  *(Builder's call.)*
- When the ticked themes change, rotation carries on: the shuffle "already shown"
  list keeps entries that are still in the pool, and in-order mode continues from the
  current picture's place in the new pool. *(Builder's call.)*
- Ticking themes doesn't start rotation. The bottom bar's Start/Pause does. Next
  works while paused (it shows one picture and stays paused). Pictures fill the
  screen (macOS "Fill Screen" scaling). *(Builder's calls.)*

## Left to the builder

- Project structure (Xcode project vs. SwiftPM plus a bundling script), file layout,
  type names.
- Where the rotation controls sit. Suggested: a bar at the bottom of the main window
  showing "N themes selected · Shuffle · Every 30 min · ▶ Start", much like the
  HTML's sticky header.
- How it notices new folders: rescan on launch, on window focus, and from a Refresh
  menu item is enough. FSEvents is optional.
- Exact animations and hover effects, matching the HTML's CSS as closely as
  makes sense.
- App icon: something simple.
