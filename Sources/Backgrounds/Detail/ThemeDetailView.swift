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
        let skipped = t.wallpapers.filter { controller.isExcluded($0.relPath) }.count
        let fav = model.isFavorite(t.key)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(t.name).font(.system(size: 40, weight: .bold)).tracking(-0.8).foregroundStyle(Palette.text)
                        HStack(spacing: 12) {
                            Text("\(t.source) · \(t.wallpapers.count) wallpapers · \(t.isLight ? "Light" : "Dark")\(t.added > .distantPast ? " · Added \(t.added.formatted(date: .abbreviated, time: .omitted))" : "")")
                                .font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.muted)
                            Swatches(colors: t.colors)
                            if model.updateAvailable(for: t) {
                                Text("UPDATE AVAILABLE").font(.system(size: 10, weight: .bold)).tracking(0.8)
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Color(hex: "#9cc4f2"), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                        }
                        if skipped > 0 {
                            HStack(spacing: 8) {
                                Image(systemName: "eye.slash").font(.system(size: 11))
                                Text("\(t.wallpapers.count - skipped) of \(t.wallpapers.count) wallpapers in rotation").monospacedDigit()
                                Button("Include All") {
                                    for w in t.wallpapers { controller.setExcluded(w.relPath, false) }
                                }
                                .buttonStyle(.plain).foregroundStyle(Palette.text)
                            }
                            .font(.system(size: 12.5)).foregroundStyle(Palette.muted)
                        }
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        if model.updateAvailable(for: t), let slug = model.discover.links.updatable[t.key] {
                            UpdateControls(discover: model.discover, slug: slug)
                        }
                        Button { model.toggleFavorite(t.key) } label: {
                            Image(systemName: fav ? "heart.fill" : "heart")
                                .foregroundStyle(fav ? Color(hex: "#ff6b81") : Palette.text)
                        }
                        .buttonStyle(PanelButtonStyle())
                        .help(fav ? "Remove from Favorites" : "Add to Favorites")
                        .accessibilityLabel(fav ? "Remove from Favorites" : "Add to Favorites")
                        Button { model.rotateOnly(t.key) } label: {
                            Label("Rotate only this", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(PanelButtonStyle(primary: true))
                        .help("Replace your rotation with just this theme, starting now")
                        Button { model.toggle(t.key) } label: {
                            Label(inRotation ? "Remove from rotation" : "Add to rotation",
                                  systemImage: inRotation ? "minus" : "plus")
                        }
                        .buttonStyle(PanelButtonStyle())
                        Menu {
                            Button("Show in Finder", systemImage: "folder") { model.showInFinder(t) }
                            Divider()
                            Button("Move to Trash…", systemImage: "trash", role: .destructive) { model.moveToTrash(t) }
                        } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.button).buttonStyle(PanelButtonStyle()).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("More actions")
                    }
                }
                .padding(.bottom, 30)

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 28) {
                        wallGrid(t).frame(minWidth: 640, maxWidth: .infinity, alignment: .topLeading)
                        AboutPanel(theme: t, controller: controller).frame(width: 330)
                    }
                    VStack(alignment: .leading, spacing: 28) {
                        wallGrid(t)
                        AboutPanel(theme: t, controller: controller)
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

    private func wallGrid(_ t: Theme) -> some View {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 22)], spacing: 26) {
                    ForEach(Array(t.wallpapers.enumerated()), id: \.element.id) { i, w in
                        WallTile(wallpaper: w, isCurrent: controller.current == w.relPath,
                                 included: !controller.isExcluded(w.relPath),
                                 onOpen: { model.viewer = ViewerState(themeKey: t.key, index: i) },
                                 onSet: { model.setSingle(w) },
                                 onInclude: { controller.setExcluded(w.relPath, !$0) },
                                 onReveal: { NSWorkspace.shared.activateFileViewerSelecting([w.url]) })
                    }
                }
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
    let included: Bool
    let onOpen: () -> Void
    let onSet: () -> Void
    let onInclude: (Bool) -> Void
    let onReveal: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ThumbImage(url: wallpaper.url)
                .aspectRatio(16 / 9, contentMode: .fit)
                .saturation(included ? 1 : 0.15)
                .opacity(included ? 1 : 0.45)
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
                    if !included {
                        Label("Skipped in rotation", systemImage: "eye.slash").font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .background(Color.black.opacity(0.5), in: Capsule())
                            .foregroundStyle(Palette.text).padding(12)
                    } else if isCurrent {
                        Text("On your desktop").font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Palette.text, in: Capsule()).foregroundStyle(.black).padding(12)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpen)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(wallpaper.title)\(isCurrent ? ", on your desktop" : "")\(included ? "" : ", skipped in rotation")")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onOpen() }
                .accessibilityAction(named: "Set as wallpaper") { onSet() }
                .accessibilityAction(named: included ? "Skip in rotation" : "Include in rotation") { onInclude(!included) }
            HStack(spacing: 8) {
                Button { onInclude(!included) } label: {
                    ZStack {
                        Circle().fill(included ? Palette.text : .clear)
                        Circle().strokeBorder(included ? .clear : Palette.muted, lineWidth: 1.5)
                        if included {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.black)
                        }
                    }
                    .frame(width: 18, height: 18).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(included ? "Included in rotation. Click to skip this wallpaper" : "Skipped in rotation. Click to include it")
                .accessibilityLabel(included ? "Skip \(wallpaper.title) in rotation" : "Include \(wallpaper.title) in rotation")
                Text(wallpaper.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
                Spacer()
                Text(verbatim: "\(wallpaper.pixelWidth) × \(wallpaper.pixelHeight)").font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(Palette.faint)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .contextMenu {
            Button("Set as Wallpaper", systemImage: "desktopcomputer", action: onSet)
            Button(included ? "Skip in Rotation" : "Include in Rotation",
                   systemImage: included ? "eye.slash" : "eye") { onInclude(!included) }
            Divider()
            Button("Show in Finder", systemImage: "folder", action: onReveal)
        }
    }
}
