import BackgroundsCore
import SwiftUI

/// Up to four tiles: 1 → full, 2 → halves, 3/4 → big left tile (2fr) + stacked right column. "+N" on the 4th.
struct MosaicView: View {
    let wallpapers: [Wallpaper]
    var hovering = false

    var body: some View {
        let shown = Array(wallpapers.prefix(4))
        let extra = wallpapers.count - 4
        GeometryReader { geo in
            let gap: CGFloat = 2
            Group {
                switch shown.count {
                case 0: Color.black
                case 1: tile(shown[0])
                case 2:
                    HStack(spacing: gap) { tile(shown[0]); tile(shown[1]) }
                default:
                    HStack(spacing: gap) {
                        tile(shown[0]).frame(width: (geo.size.width - gap) * 2 / 3)
                        VStack(spacing: gap) {
                            ForEach(Array(shown.dropFirst().enumerated()), id: \.element.id) { i, w in
                                tile(w).overlay {
                                    if i == 2 && extra > 0 {
                                        Color.black.opacity(0.56)
                                            .overlay(Text("+\(extra)").font(.system(size: 15, weight: .semibold))
                                                .monospacedDigit().foregroundStyle(Palette.text))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .background(Color.black)
    }

    private func tile(_ w: Wallpaper) -> some View {
        ThumbImage(url: w.url)
            .scaleEffect(hovering ? 1.035 : 1)
            .clipped()
    }
}
