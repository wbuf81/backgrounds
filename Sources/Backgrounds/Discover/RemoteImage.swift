import BackgroundsCore
import SwiftUI

/// A remote image, downloaded once and downsampled; shows `placeholder` until it arrives.
/// Fills its frame, cropping like ThumbImage.
struct RemoteImage: View {
    let url: URL?
    let cacheKey: String
    let maxPixel: Int
    let placeholder: Color
    @EnvironmentObject private var model: AppModel
    @State private var image: CGImage?

    init(url: URL?, cacheKey: String, maxPixel: Int, placeholder: Color) {
        self.url = url
        self.cacheKey = cacheKey
        self.maxPixel = maxPixel
        self.placeholder = placeholder
    }

    var body: some View {
        placeholder
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: cacheKey) {
                image = nil
                guard let url, let file = await download(url) else { return }
                let img = await model.thumbs.thumbnail(for: file, maxPixel: maxPixel)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) { image = img }
            }
    }

    /// The local copy, downloading it if needed. Downloads wait their turn so a fast scroll doesn't open
    /// hundreds of connections; a tile that scrolls away before its turn never downloads.
    private func download(_ url: URL) async -> URL? {
        let local = AppModel.remoteDir.appendingPathComponent(cacheKey)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        await DownloadGate.shared.enter()
        let file = Task.isCancelled ? nil : try? await model.remoteFiles.file(for: url, key: cacheKey)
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
