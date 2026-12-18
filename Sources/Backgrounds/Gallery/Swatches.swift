import SwiftUI

/// Overlapping color dots, like the HTML's .swatches.
struct Swatches: View {
    let colors: [String]
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: -3) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                Circle().fill(Color(hex: c)).frame(width: size, height: size)
                    .overlay(Circle().stroke(Palette.panel, lineWidth: 1.5))
                    .overlay(Circle().inset(by: -1.5).stroke(Color.white.opacity(0.08), lineWidth: 1))
            }
        }
        .accessibilityHidden(true)
    }
}
