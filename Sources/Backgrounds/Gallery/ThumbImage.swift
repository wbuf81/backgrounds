import BackgroundsCore
import SwiftUI

/// Async, cached, downsampled image that fills its frame (cropping like CSS object-fit: cover).
struct ThumbImage: View {
    let url: URL
    var maxPixel = 720
    @EnvironmentObject private var model: AppModel
    @State private var image: CGImage?

    var body: some View {
        Palette.panel
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: url) {
                let img = await model.thumbs.thumbnail(for: url, maxPixel: maxPixel)
                withAnimation(.easeOut(duration: 0.2)) { image = img }
            }
    }
}
