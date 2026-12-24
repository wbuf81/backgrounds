import BackgroundsCore
import SwiftUI

/// One marketplace theme in the Discover grid, styled like the Library's ThemeCard.
struct DiscoverCard: View {
    let theme: CatalogTheme
    let inLibrary: Bool
    let onOpen: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False while a theme page covers the grid; the card then can't take keyboard focus.
    @Environment(\.isEnabled) private var isEnabled

    private var swatches: [String] { [theme.accent, theme.background, theme.foreground].compactMap { $0 } }
    private var count: Int { theme.wallpaperPaths.count }
    private var subtitle: String {
        "\(theme.author) · \(count) wallpaper\(count == 1 ? "" : "s") · ★\(theme.stars)"
    }

    var body: some View {
        VStack(spacing: 0) {
            RemoteImage(url: theme.thumb, cacheKey: "\(theme.slug)-\(theme.commit)-480.webp", maxPixel: 480,
                        placeholder: Color(hex: theme.placeholder ?? theme.background ?? "#151518"))
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipped()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(theme.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(Palette.text)
                    Text(subtitle).font(.system(size: 12)).monospacedDigit().lineLimit(1)
                        .foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
                Swatches(colors: swatches)
            }
            .padding(.horizontal, 16).padding(.top, 13).padding(.bottom, 15)
        }
        .background(Palette.panel)
        .clipShape(RoundedRectangle(cornerRadius: Palette.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Palette.radius, style: .continuous)
                .strokeBorder(hovering ? Palette.line2 : Palette.line, lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            if inLibrary {
                Label("In library", systemImage: "checkmark").font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(Palette.text)
                    .background(.ultraThinMaterial, in: Capsule())
                    .background(Color(hex: "#0a0a0c").opacity(0.62), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18)))
                    .padding(10)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(theme.name) by \(theme.author), \(count) wallpapers, \(theme.stars) stars\(inLibrary ? ", in library" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
        .shadow(color: .black.opacity(hovering ? 0.9 : 0), radius: 22, y: 22)
        .offset(y: hovering && !reduceMotion ? -3 : 0)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .focusable(isEnabled)
        .onKeyPress(.return) {
            guard isEnabled else { return .ignored }
            onOpen()
            return .handled
        }
        .onHover { h in
            withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.7, 0.2, 1, duration: 0.25)) { hovering = h }
        }
    }
}
