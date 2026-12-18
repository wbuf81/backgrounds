import AppKit
import BackgroundsCore
import ImageIO
import SwiftUI

struct ViewerState: Equatable {
    var themeKey: String
    var index: Int
}

/// Full-window lightbox: preview first, then the original. ←/→ wrap, Esc or backdrop click closes.
struct ViewerView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController
    let state: ViewerState
    @State private var full: CGImage?
    @State private var preview: CGImage?

    var body: some View {
        if let t = model.themes.first(where: { $0.key == state.themeKey }), !t.wallpapers.isEmpty {
            let i = ((state.index % t.wallpapers.count) + t.wallpapers.count) % t.wallpapers.count
            let w = t.wallpapers[i]
            ZStack {
                Color.black.opacity(0.92).ignoresSafeArea()
                    .onTapGesture { model.viewer = nil }
                VStack(spacing: 0) {
                    topBar(t, w, i)
                    ZStack {
                        if let img = full ?? preview {
                            Image(decorative: img, scale: 1).resizable().scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .shadow(color: .black.opacity(0.6), radius: 30)
                        }
                        if full == nil {
                            Text("Loading full resolution…").font(.system(size: 12)).foregroundStyle(Palette.muted)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(.ultraThinMaterial, in: Capsule())
                                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 8)
                        }
                    }
                    .padding(.horizontal, 80).padding(.vertical, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .leading) { nav("chevron.left", "Previous wallpaper") { model.stepViewer(-1) } }
                    .overlay(alignment: .trailing) { nav("chevron.right", "Next wallpaper") { model.stepViewer(1) } }
                }
            }
            .task(id: w.url) { await load(w.url) }
        }
    }

    private func topBar(_ t: Theme, _ w: Wallpaper, _ i: Int) -> some View {
        HStack(spacing: 12) {
            Text(w.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text)
            Text(verbatim: "\(t.name) · \(w.pixelWidth) × \(w.pixelHeight) · \(i + 1) / \(t.wallpapers.count)\(controller.isExcluded(w.relPath) ? " · skipped in rotation" : "")")
                .font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.muted)
            Spacer()
            Button(controller.current == w.relPath ? "On your desktop" : "Set as wallpaper") { controller.setSingle(w) }
                .buttonStyle(PanelButtonStyle(primary: true))
            let skipped = controller.isExcluded(w.relPath)
            Button { controller.setExcluded(w.relPath, !skipped) } label: {
                Label(skipped ? "Skipped in Rotation" : "Skip in Rotation", systemImage: skipped ? "eye.slash.fill" : "eye.slash")
            }
            .buttonStyle(PanelButtonStyle())
            .help(skipped ? "This wallpaper is left out of rotation. Click to include it again" : "Leave this wallpaper out of rotation")
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([w.url]) }
                .buttonStyle(PanelButtonStyle())
            Button { model.viewer = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(PanelButtonStyle()).help("Close (Esc)").accessibilityLabel("Close viewer")
        }
        .padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 14)
    }

    private func nav(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.text)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain).padding(.horizontal, 20)
        .accessibilityLabel(label)
    }

    private func load(_ url: URL) async {
        full = nil
        preview = await model.thumbs.thumbnail(for: url, maxPixel: 2560, keepInMemory: false)
        let original = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }.value
        if !Task.isCancelled { full = original }
    }
}
