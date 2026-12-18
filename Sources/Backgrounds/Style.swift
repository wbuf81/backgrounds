import SwiftUI

extension Color {
    /// "#rrggbb" → Color (black on bad input).
    init(hex: String) {
        let v = Int(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}

/// Colors and metrics copied from Backgrounds Gallery.html.
enum Palette {
    static let bg = Color(hex: "#0b0b0d")
    static let panel = Color(hex: "#141417")
    static let panel2 = Color(hex: "#1a1a1e")
    static let control = Color(hex: "#2d2d33")
    static let text = Color(hex: "#ececef")
    static let muted = Color(hex: "#8d8d96")
    static let faint = Color(hex: "#7f7f89")   // ≥4.5:1 on bg and panel
    static let line = Color.white.opacity(0.075)
    static let line2 = Color.white.opacity(0.14)
    static let radius: CGFloat = 14
}
