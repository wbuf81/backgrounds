import BackgroundsCore
import SwiftUI

struct ThemeDetailView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController
    let themeKey: String

    var body: some View {
        if let t = model.themes.first(where: { $0.key == themeKey }) {
            content(t)
        } else {
            Text("This theme is no longer in the library.").foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.bg)
        }
    }

    private func content(_ t: Theme) -> some View {
        let inRotation = controller.settings.selected.contains(t.key)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(t.name).font(.system(size: 40, weight: .bold)).tracking(-0.8).foregroundStyle(Palette.text)
                        HStack(spacing: 12) {
                            Text("\(t.source) · \(t.wallpapers.count) wallpapers · \(t.isLight ? "Light" : "Dark")")
                                .font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.muted)
                            Swatches(colors: t.colors)
                        }
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Button { model.rotateOnly(t.key) } label: {
                            Label("Rotate this theme", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(PanelButtonStyle(primary: true))
                        .help("Rotate only this theme, starting now")
                        Button { model.toggle(t.key) } label: {
                            Label(inRotation ? "Remove from rotation" : "Add to rotation",
                                  systemImage: inRotation ? "minus" : "plus")
                        }
                        .buttonStyle(PanelButtonStyle())
                        if let repo = t.repo {
                            Link(destination: repo) { Text("GitHub ↗") }.buttonStyle(PanelButtonStyle())
                        }
                    }
                }
                .padding(.bottom, 30)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 22)], spacing: 26) {
                    ForEach(Array(t.wallpapers.enumerated()), id: \.element.id) { i, w in
                        WallTile(wallpaper: w, isCurrent: controller.current == w.relPath,
                                 onOpen: { model.viewer = ViewerState(themeKey: t.key, index: i) },
                                 onSet: { controller.setSingle(w) })
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 24).padding(.bottom, 40)
            .frame(maxWidth: 1680).frame(maxWidth: .infinity)
        }
        .background(alignment: .top) { glow(t) }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { model.path.removeAll() } label: {
                    Label("All themes", systemImage: "chevron.left").labelStyle(.titleAndIcon)
                        .font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
                .buttonStyle(.plain)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .navigationBarBackButtonHidden(true)
    }

    /// Soft color wash behind the header, like the HTML's .sheet-glow.
    private func glow(_ t: Theme) -> some View {
        let a = Color(hex: t.colors.first ?? "#444444")
        let b = Color(hex: t.colors.count > 2 ? t.colors[2] : (t.colors.first ?? "#333333"))
        return ZStack {
            RadialGradient(colors: [a.opacity(0.35), .clear], center: UnitPoint(x: 0.25, y: 0.2), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [b.opacity(0.28), .clear], center: UnitPoint(x: 0.8, y: 0.3), startRadius: 0, endRadius: 480)
        }
        .frame(height: 560)
        .blur(radius: 40)
        .allowsHitTesting(false)
    }
}

private struct WallTile: View {
    let wallpaper: Wallpaper
    let isCurrent: Bool
    let onOpen: () -> Void
    let onSet: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ThumbImage(url: wallpaper.url)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isCurrent ? Palette.text : (hovering ? Palette.line2 : Palette.line), lineWidth: isCurrent ? 2 : 1))
                .overlay(alignment: .bottomTrailing) {
                    Button(action: onSet) { Text("Set as wallpaper").font(.system(size: 12, weight: .medium)) }
                        .buttonStyle(GlassButtonStyle())
                        .padding(12)
                        .opacity(hovering || voiceOver ? 1 : 0)
                }
                .overlay(alignment: .topLeading) {
                    if isCurrent {
                        Text("On your desktop").font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Palette.text, in: Capsule()).foregroundStyle(.black).padding(12)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpen)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(wallpaper.title)\(isCurrent ? ", on your desktop" : "")")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onOpen() }
                .accessibilityAction(named: "Set as wallpaper") { onSet() }
            HStack {
                Text(wallpaper.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
                Spacer()
                Text(verbatim: "\(wallpaper.pixelWidth) × \(wallpaper.pixelHeight)").font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(Palette.faint)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}
