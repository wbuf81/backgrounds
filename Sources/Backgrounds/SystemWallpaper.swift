import AppKit
import BackgroundsCore

/// Sets the same picture on every screen, scaled to fill (macOS "Fill Screen").
/// macOS applies it to the current Space on each display.
struct SystemWallpaper: WallpaperSetting {
    func set(_ url: URL) throws {
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
        ]
        // Try every screen even if one fails, so displays don't end up out of step; report the first error.
        var firstError: Error?
        let want = url.standardizedFileURL.path
        // Skip screens already showing it, so re-applying on every Space switch is cheap.
        for screen in NSScreen.screens where NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL.path != want {
            do { try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options) }
            catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
    }
}
