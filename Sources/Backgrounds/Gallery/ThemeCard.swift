import BackgroundsCore
import SwiftUI

struct ThemeCard: View {
    let theme: Theme
    let selected: Bool
    let onToggle: () -> Void
    let onRotate: () -> Void
    let onOpen: () -> Void
    @EnvironmentObject private var model: AppModel
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    /// Hover-only controls are always shown to VoiceOver users.
    private var showControls: Bool { hovering || voiceOver }

    var body: some View {
        VStack(spacing: 0) {
            MosaicView(wallpapers: theme.wallpapers, hovering: hovering && !reduceMotion)
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipped()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(theme.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(Palette.text)
                    Text("\(theme.wallpapers.count) wallpaper\(theme.wallpapers.count == 1 ? "" : "s") · \(theme.isLight ? "Light" : "Dark")")
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
                Swatches(colors: theme.colors)
                heart
            }
            .padding(.horizontal, 16).padding(.top, 13).padding(.bottom, 15)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(theme.name), \(theme.wallpapers.count) wallpapers, \(theme.isLight ? "light" : "dark")\(model.isFavorite(theme.key) ? ", favorite" : "")\(selected ? ", in rotation" : "")\(model.newKeys.contains(theme.key) ? ", new" : "")\(model.updateAvailable(for: theme) ? ", update available" : "")")
        .accessibilityAction(named: model.isFavorite(theme.key) ? "Remove from Favorites" : "Add to Favorites") { model.toggleFavorite(theme.key) }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
        .background(Palette.panel)
        .clipShape(RoundedRectangle(cornerRadius: Palette.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Palette.radius, style: .continuous)
                .strokeBorder(selected ? Color(hex: theme.colors.first ?? "#ffffff") : (hovering ? Palette.line2 : Palette.line),
                              lineWidth: selected ? 2 : 1)
        )
        .overlay(alignment: .topLeading) { checkbox.padding(10) }
        .overlay(alignment: .bottomLeading) {
            // Both badges sit on the mosaic, above the name row.
            HStack(spacing: 6) {
                if model.newKeys.contains(theme.key) {
                    badge("NEW", color: "#9fd8a6")
                        .help("Added \(theme.added.formatted(date: .abbreviated, time: .omitted))")
                }
                if model.updateAvailable(for: theme) {
                    badge("UPDATE AVAILABLE", color: "#9cc4f2")
                        .help("The marketplace has a newer version of this theme")
                }
            }
            .padding(10)
            .padding(.bottom, 64)
            .accessibilityHidden(true)
        }
        .contextMenu { ThemeActions(theme: theme, selected: selected, onToggle: onToggle, onRotate: onRotate) }
        .overlay(alignment: .topTrailing) {
            Button(action: onRotate) {
                Label("Rotate only this", systemImage: "arrow.clockwise").font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(GlassButtonStyle())
            .padding(10)
            .opacity(showControls ? 1 : 0)
            .offset(y: showControls || reduceMotion ? 0 : -4)
            .help("Replace your rotation with just this theme")
            .accessibilityLabel("Rotate only \(theme.name)")
        }
        .shadow(color: .black.opacity(hovering ? 0.9 : 0), radius: 22, y: 22)
        .offset(y: hovering && !reduceMotion ? -3 : 0)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .focusable()
        .onKeyPress(.return) { onOpen(); return .handled }
        .onKeyPress(.space) { onToggle(); return .handled }
        .onHover { h in
            withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.7, 0.2, 1, duration: 0.25)) { hovering = h }
        }
    }

    private func badge(_ text: String, color: String) -> some View {
        Text(text).font(.system(size: 10, weight: .bold)).tracking(0.8)
            .foregroundStyle(.black)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Color(hex: color), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private var heart: some View {
        let fav = model.isFavorite(theme.key)
        return Button { model.toggleFavorite(theme.key) } label: {
            Image(systemName: fav ? "heart.fill" : "heart")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(fav ? Color(hex: "#ff6b81") : Palette.muted)
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(fav || showControls ? 1 : 0)
        .help(fav ? "Remove from Favorites" : "Add to Favorites")
        .accessibilityLabel(fav ? "Remove \(theme.name) from Favorites" : "Add \(theme.name) to Favorites")
    }

    private var checkbox: some View {
        Button(action: onToggle) {
            ZStack {
                Circle().fill(selected ? Color(hex: theme.colors.first ?? "#ffffff") : Color.black.opacity(0.45))
                Circle().strokeBorder(Color.white.opacity(selected ? 0 : 0.55), lineWidth: 1.5)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                }
            }
            .frame(width: 24, height: 24)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(selected || showControls ? 1 : 0.55)
        .help(selected ? "Remove from rotation" : "Add to rotation")
        .accessibilityLabel(selected ? "Remove \(theme.name) from rotation" : "Add \(theme.name) to rotation")
    }
}

/// Translucent dark pill, like the HTML's .quick / .btn.glass.
struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(Palette.text)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .background(Color(hex: "#0a0a0c").opacity(0.62), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.18)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Bordered dark button (.btn) and the light primary variant (.btn.primary).
struct PanelButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(primary ? Color.black : Palette.text)
            .background(primary ? Palette.text : Palette.panel2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(primary ? .clear : Palette.line2))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
    }
}
