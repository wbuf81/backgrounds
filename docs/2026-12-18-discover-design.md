# Discover: browse themes.omarchy.org and add themes — design

Date: 2026-12-18

## Intent

Find new wallpaper themes without leaving the app. Browse the Omarchy theme marketplace inside
Backgrounds, and add any theme's wallpapers to the library with one click. Today that takes
finding the GitHub repo, downloading its `backgrounds/` folder by hand, and editing `themes.json`.

## What we found

- themes.omarchy.org is a Rails/Turbo site with about 850 themes, a sitemap, and no JSON API.
- Its preview images are screenshots of a themed desktop, not wallpapers.
- Each theme page names its GitHub repo, in the `omarchy theme install https://github.com/<owner>/<repo>` command and in its links.
- The wallpapers live in the repo's `backgrounds/` folder. `colors.toml` holds the palette and `mode = "dark" | "light"`.

## Approaches considered

1. **Built-in browser of the real site, plus a native "Add" bar.** *Chosen.* Search, filters and artist
   pages come from the site for free. The app only needs to find the GitHub link on a theme page,
   so a redesign of the site is unlikely to break it.
2. Native browse screen built by scraping the site's list pages. It would match the app's style,
   but breaks whenever the site's HTML changes, and it duplicates search and filtering.
3. "Add from link" only. Smallest, but no browsing. **Included** as the link box inside Discover, since it
   uses the same downloader.

## Behaviour

- A **Discover** button in the toolbar swaps the gallery for a built-in browser (WKWebView) at
  `https://themes.omarchy.org`. Its bar has Library (back to the gallery), ← → ↻, and a field for
  pasting "a theme or GitHub link".
- On a marketplace theme page (`/themes/<slug>`), or after pasting a GitHub or marketplace link, a bottom bar
  shows the theme name, author and wallpaper count, and one of these states:
  - **Add to Backgrounds**
  - **✓ In your library** with a *Show* button
  - *No wallpapers in this theme*
  - *Couldn't reach GitHub: …*
- Adding a theme downloads every image in the repo's `backgrounds/` folder into
  `<library>/<owner>/<Theme Name>/`. Each file is checked to be a real image before it's kept. The app then
  writes the theme's name, Dark/Light, five colors and repo URL into `<library>/themes.json`
  (merged, existing entries kept), rescans, and offers **Show** to jump to the theme.
- Network use: one GitHub API call per theme looked at (`git/trees/HEAD?recursive=1`, cached
  per repo), plus raw.githubusercontent.com downloads. Unauthenticated GitHub allows 60 API calls an
  hour. When the limit is hit, the bar says when it resets.
- The theme name comes from the marketplace page title ("Last Horizon by HANCORE-linux"). Otherwise it
  comes from the repo name, with `omarchy-` and `-theme` stripped and the rest prettified.
- Files keep their original names.

## Non-goals

- Installing the Omarchy theme itself (terminal colors and so on). Only wallpapers.
- Updating or removing downloaded themes. To remove one, delete its folder in Finder.
- GitHub sign-in or tokens.

## Testing

`BackgroundsCore` gets `ThemeInstaller` with an injected HTTP client. Tests cover:

- parsing GitHub and marketplace URLs
- reading the repo and name from a saved marketplace page
- reading `colors.toml`
- install success, non-image files skipped, a theme with no wallpapers, the rate limit, "already installed"
- merging into `themes.json`, including bjarneo's keys

The WKWebView view is checked by hand in the running app.
