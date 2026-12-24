import BackgroundsCore
import SwiftUI

/// One marketplace theme in the Discover grid, styled like the Library's ThemeCard.
struct DiscoverCard: View {
    let theme: CatalogTheme
    let inLibrary: Bool
    let hasUpdate: Bool
    let bookmarked: Bool
    /// New from an artist the user follows, not yet seen.
    var isNew = false
    let onOpen: () -> Void
    let onBookmark: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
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
        .overlay(alignment: .topLeading) { bookmarkButton.padding(10) }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                if isNew { newBadge }
                // An update matters more than already having the theme.
                if hasUpdate || inLibrary {
                    Label(hasUpdate ? "Update available" : "In library",
                          systemImage: hasUpdate ? "arrow.triangle.2.circlepath" : "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .foregroundStyle(Palette.text)
                        .background(.ultraThinMaterial, in: Capsule())
                        .background(Color(hex: "#0a0a0c").opacity(0.62), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18)))
                }
            }
            .padding(10)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(theme.name) by \(theme.author), \(count) wallpapers, \(theme.stars) stars\(isNew ? ", new from an artist you follow" : "")\(hasUpdate ? ", update available" : inLibrary ? ", in library" : "")\(bookmarked ? ", bookmarked" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
        .accessibilityAction(named: bookmarked ? "Remove Bookmark" : "Bookmark") { onBookmark() }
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

    private var newBadge: some View {
        Text("NEW")
            .font(.system(size: 10.5, weight: .bold)).tracking(0.8)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(.black)
            .background(Color(hex: "#8fd19e"), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25)))
            .help("New from an artist you follow")
    }

    /// Shown on hover, and always once bookmarked or while VoiceOver is on.
    private var bookmarkButton: some View {
        Button(action: onBookmark) {
            Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text)
                .frame(width: 28, height: 28)
                .background(.ultraThinMaterial, in: Circle())
                .background(Color(hex: "#0a0a0c").opacity(0.62), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(bookmarked || hovering || voiceOver ? 1 : 0)
        .allowsHitTesting(bookmarked || hovering || voiceOver)
        .help(bookmarked ? "Remove bookmark" : "Bookmark this theme for later")
        .accessibilityLabel(bookmarked ? "Remove bookmark from \(theme.name)" : "Bookmark \(theme.name)")
    }
}
