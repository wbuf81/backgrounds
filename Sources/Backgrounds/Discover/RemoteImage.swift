import BackgroundsCore
import ImageIO
import SwiftUI

/// A remote image, downloaded once and downsampled; shows `placeholder` until it arrives.
/// Fills its frame, cropping like ThumbImage. With `retryable`, a failed load shows "Couldn't load" and Retry.
struct RemoteImage: View {
    let url: URL?
    let cacheKey: String
    let maxPixel: Int
    let placeholder: Color
    let retryable: Bool
    @EnvironmentObject private var model: AppModel
    @State private var image: CGImage?
    @State private var failed = false
    @State private var attempt = 0

    init(url: URL?, cacheKey: String, maxPixel: Int, placeholder: Color, retryable: Bool = false) {
        self.url = url
        self.cacheKey = cacheKey
        self.maxPixel = maxPixel
        self.placeholder = placeholder
        self.retryable = retryable
    }

    var body: some View {
        placeholder
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .transition(.opacity)
                } else if failed && retryable {
                    LoadFailed { attempt += 1 }
                }
            }
            .clipped()
            .task(id: "\(cacheKey)#\(attempt)") {
                image = nil
                failed = false
                guard let url else { return }
                let file = await RemoteImages.file(for: url, key: cacheKey, cache: model.remoteFiles)
                var img: CGImage?
                if let file {
                    img = await model.thumbs.thumbnail(for: file, maxPixel: maxPixel)
                    // Something that isn't an image (an error page served with 200) must not stay cached, or Retry
                    // and every later visit would fail until the commit changes.
                    if img == nil { try? FileManager.default.removeItem(at: file) }
                }
                guard !Task.isCancelled else { return }
                if let img { withAnimation(.easeOut(duration: 0.2)) { image = img } } else { failed = true }
            }
    }
}

/// "Couldn't load" with a Retry button, over a picture that didn't arrive.
struct LoadFailed: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Label("Couldn't load", systemImage: "exclamationmark.triangle")
                .font(.system(size: 12)).foregroundStyle(Palette.muted)
            Button("Retry", action: retry).buttonStyle(PanelButtonStyle())
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Local copies of remote images, in the shared cache folder.
@MainActor enum RemoteImages {
    /// Where `key` is cached; nil for a key the cache would refuse.
    static func local(_ key: String) -> URL? {
        RemoteFileCache.isValidKey(key) ? AppModel.remoteDir.appendingPathComponent(key) : nil
    }

    /// The local copy, downloading it if needed. Downloads wait their turn so a fast scroll doesn't open
    /// hundreds of connections; a tile that scrolls away before its turn never downloads.
    static func file(for url: URL, key: String, cache: RemoteFileCache) async -> URL? {
        guard let local = local(key) else { return nil }
        if FileManager.default.fileExists(atPath: local.path) { return local }
        await DownloadGate.shared.enter()
        let file = Task.isCancelled ? nil : try? await cache.file(for: url, key: key)
        await DownloadGate.shared.leave()
        return file
    }
}

/// Lets a fixed number of image downloads run at once; the rest wait in order.
private actor DownloadGate {
    static let shared = DownloadGate(limit: 6)
    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func enter() async {
        if running < limit { running += 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Hands the slot to the next waiter, if any.
    func leave() {
        if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() }
    }
}

struct RemoteViewerState: Equatable {
    var slug: String
    var index: Int
}

/// Full-window lightbox for a Discover theme's wallpapers, laid out like ViewerView without Set or Skip.
/// Shows the page's thumbnail first, then the same downloaded file decoded at full size. ←/→ wrap, Esc or backdrop click closes.
struct RemoteViewer: View {
    @ObservedObject var discover: DiscoverModel
    let state: RemoteViewerState
    @EnvironmentObject private var model: AppModel
    @State private var full: CGImage?
    @State private var preview: CGImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        if let t = discover.catalog?.theme(slug: state.slug), case let walls = t.wallpapers, !walls.isEmpty {
            let i = ((state.index % walls.count) + walls.count) % walls.count
            let w = walls[i]
            let key = DiscoverModel.cacheKey(t, w)
            ZStack {
                Color.black.opacity(0.92).ignoresSafeArea()
                    .onTapGesture { discover.viewer = nil }
                VStack(spacing: 0) {
                    topBar(t, w, i, walls.count)
                    ZStack {
                        if let img = full ?? preview {
                            Image(decorative: img, scale: 1).resizable().scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .shadow(color: .black.opacity(0.6), radius: 30)
                        }
                        if failed {
                            LoadFailed { attempt += 1 }
                        } else if full == nil {
                            Text(preview == nil ? "Loading…" : "Loading full resolution…")
                                .font(.system(size: 12)).foregroundStyle(Palette.muted)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(.ultraThinMaterial, in: Capsule())
                                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 8)
                        }
                    }
                    .padding(.horizontal, 80).padding(.vertical, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .leading) { nav("chevron.left", "Previous wallpaper") { discover.stepViewer(-1) } }
                    .overlay(alignment: .trailing) { nav("chevron.right", "Next wallpaper") { discover.stepViewer(1) } }
                }
            }
            .task(id: "\(key)#\(attempt)") { await load(w.url, key: key) }
        }
    }

    private func topBar(_ t: CatalogTheme, _ w: CatalogWallpaper, _ i: Int, _ n: Int) -> some View {
        HStack(spacing: 12) {
            Text(DiscoverModel.title(w)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text)
            Text(verbatim: "\(t.name) · \(i + 1) of \(n)")
                .font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.muted)
            Spacer()
            Button { discover.viewer = nil } label: { Image(systemName: "xmark") }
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

    /// The page's 720 px thumbnail (usually in memory already), then the original from the same downloaded file.
    private func load(_ url: URL, key: String) async {
        full = nil
        preview = nil
        failed = false
        // The viewer was asked for, so it doesn't queue behind the page's thumbnails.
        // Every await is followed by a cancellation check, so a load the user paged away from writes nothing.
        let downloaded = try? await model.remoteFiles.file(for: url, key: key)
        guard !Task.isCancelled else { return }
        guard let file = downloaded else { failed = true; return }
        let thumb = await model.thumbs.thumbnail(for: file, maxPixel: DiscoverModel.wallpaperPixels)
        guard !Task.isCancelled else { return }
        preview = thumb
        let original = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let src = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }.value
        guard !Task.isCancelled else { return }
        full = original
        if original == nil && preview == nil {
            failed = true
            try? FileManager.default.removeItem(at: file)   // not an image: let Retry download it again
        }
    }
}
