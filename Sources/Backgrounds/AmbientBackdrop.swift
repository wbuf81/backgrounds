import AppKit
import BackgroundsCore
import SwiftUI

/// The current desktop wallpaper, heavily blurred and darkened, behind the whole window
/// (like Apple Music's backdrop behind album art). Crossfades when the wallpaper changes.
struct AmbientBackdrop: View {
    let url: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Palette.bg
            if let url {
                BackdropImage(url: url).id(url).transition(.opacity)
            }
            // Scrim: keeps text readable; a little darker toward the bottom bar.
            LinearGradient(colors: [Palette.bg.opacity(0.30), Palette.bg.opacity(0.48), Palette.bg.opacity(0.72)],
                           startPoint: .top, endPoint: .bottom)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: url)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct BackdropImage: View {
    let url: URL
    @EnvironmentObject private var model: AppModel
    @State private var image: CGImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .saturation(1.25)
                        .blur(radius: 80, opaque: true)
                        .scaleEffect(1.2)
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: url) {
                let img = await model.thumbs.thumbnail(for: url, maxPixel: 720)
                withAnimation(.easeInOut(duration: 0.8)) { image = img }
            }
    }
}

extension AppModel {
    /// What the backdrop should show: the wallpaper this app last set, otherwise the main
    /// screen's current desktop picture if it's a plain image file (not a folder or dynamic set).
    func backdropURL(current: String?) -> URL? {
        if let (w, _) = lookup(current) { return w.url }
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        return isFile && ["jpg", "jpeg", "png", "webp", "heic"].contains(url.pathExtension.lowercased()) ? url : nil
    }
}
