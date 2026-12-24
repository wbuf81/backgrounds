import BackgroundsCore
import SwiftUI

/// Slides up from the rotation bar: what's on the desktop, what's planned next, and every wallpaper in rotation
/// grouped by theme.
struct RotationDrawer: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController

    var body: some View {
        let summary = controller.rotation
        let planned = controller.planned
        let order = Dictionary(planned.enumerated().map { ($1, $0) }) { a, _ in a }
        let accent = Color(hex: model.lookup(controller.current)?.1.colors.first ?? "#8d8d96")
        VStack(spacing: 0) {
            Capsule().fill(.white.opacity(0.28)).frame(width: 44, height: 5).padding(.top, 8)
                .accessibilityHidden(true)
            header(summary)
            Rectangle().fill(Palette.line2).frame(height: 1)
            if summary.groups.isEmpty {
                empty
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 30) {
                        upNext(planned)
                        VStack(alignment: .leading, spacing: 12) {
                            label("Themes in rotation")
                            // Themes sit side by side, each with its own block of wallpapers.
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 400), spacing: 16, alignment: .top)], spacing: 16) {
                                ForEach(summary.groups) { g in section(g, order: order) }
                            }
                        }
                    }
                    .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 28)
                }
                .scrollContentBackground(.hidden)
            }
        }
        // Lighter than the window and tinted by what's on the desktop, so it reads as a sheet on top.
        .background {
            ZStack(alignment: .top) {
                Color(hex: "#1d1d24")
                LinearGradient(colors: [accent.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom).frame(height: 150)
            }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20, style: .continuous))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20, style: .continuous)
            .strokeBorder(LinearGradient(colors: [accent.opacity(0.9), .white.opacity(0.16), .white.opacity(0.08)],
                                         startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.7), radius: 34, y: -10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("In rotation")
    }

    // MARK: Header

    private func header(_ summary: RotationSummary) -> some View {
        let s = controller.settings
        var facts = [summary.label ?? "Nothing in rotation"]
        if summary.skippedCount > 0 { facts.append("\(summary.skippedCount) skipped") }
        facts.append(s.mode.label)
        facts.append(s.interval.label)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("In rotation").font(.system(size: 20, weight: .bold)).foregroundStyle(Palette.text)
                Text(facts.joined(separator: " · ")).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 12)
            if !summary.groups.isEmpty {
                Button("Clear All") { clearAll() }.buttonStyle(PanelButtonStyle())
                    .help("Take every theme out of rotation")
            }
            Button { model.showRotation = false } label: { Image(systemName: "chevron.down") }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("Close")
                .help("Close (Esc)")
        }
        .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 16)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text("Nothing in rotation yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
            Text("Click the circle on any theme in your library to add its wallpapers.")
                .font(.system(size: 13)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Up next

    @ViewBuilder private func upNext(_ planned: [String]) -> some View {
        let now = model.lookup(controller.current)
        let items = planned.compactMap { model.lookup($0) }
        if now != nil || !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    label("Up next")
                    Text(items.isEmpty ? "" : "Click a picture to show it now")
                        .font(.system(size: 11.5)).foregroundStyle(Palette.faint)
                    Spacer()
                    if controller.settings.mode == .shuffle && items.count > 1 {
                        Button { controller.reshuffle() } label: { Label("Reshuffle", systemImage: "shuffle") }
                            .buttonStyle(PanelButtonStyle())
                            .help("Pick a new random order for what's next")
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 12, alignment: .top)], spacing: 14) {
                    if let (w, t) = now {
                        QueueTile(wallpaper: w, theme: t, badge: "ON YOUR DESKTOP", current: true, action: nil)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.0.id) { i, item in
                        QueueTile(wallpaper: item.0, theme: item.1, badge: i == 0 ? "NEXT" : "\(i + 1)", current: false) {
                            controller.jump(to: item.0.relPath)
                        }
                    }
                }
            }
        }
    }

    // MARK: Themes

    private func section(_ g: RotationSummary.Group, order: [String: Int]) -> some View {
        let total = g.included.count + g.skipped.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Swatches(colors: Array(g.theme.colors.prefix(3)), size: 11)
                Button { model.open(themeKey: g.theme.key) } label: {
                    Text(g.theme.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text)
                }
                .buttonStyle(.plain)
                .help("Open \(g.theme.name)")
                Text(g.skipped.isEmpty ? "\(total) wallpaper\(total == 1 ? "" : "s")" : "\(g.included.count) of \(total) in rotation")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted)
                Spacer()
                Button("Remove") { remove(g.theme) }.buttonStyle(.plain)
                    .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    .help("Take \(g.theme.name) out of rotation")
                    .accessibilityLabel("Remove \(g.theme.name) from rotation")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 8)], spacing: 8) {
                ForEach(Array(g.theme.wallpapers.enumerated()), id: \.element.id) { i, w in
                    let skipped = controller.isExcluded(w.relPath)
                    RotationTile(wallpaper: w, current: controller.current == w.relPath, skipped: skipped,
                                 position: order[w.relPath],
                                 onShow: { skipped ? controller.setExcluded(w.relPath, false) : controller.jump(to: w.relPath) },
                                 onSkip: { controller.setExcluded(w.relPath, !skipped) },
                                 onView: { model.viewer = ViewerState(themeKey: g.theme.key, index: i) },
                                 onReveal: { NSWorkspace.shared.activateFileViewerSelecting([w.url]) })
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
    }

    private func label(_ s: String) -> some View {
        Text(s.uppercased()).font(.system(size: 10.5, weight: .bold)).tracking(1.3).foregroundStyle(Palette.faint)
    }

    private func remove(_ theme: Theme) {
        model.toggle(theme.key)
        model.show(Toast(message: "Removed \(theme.name) from rotation", actionTitle: "Undo") { [weak model] in
            guard let model, !model.controller.settings.selected.contains(theme.key) else { return }
            model.toggle(theme.key)
        })
    }

    private func clearAll() {
        let before = controller.settings.selected
        let wasRunning = controller.settings.running
        controller.setSelected([])
        model.show(Toast(message: "Rotation cleared", actionTitle: "Undo") { [weak model] in
            guard let model else { return }
            model.controller.setSelected(before)
            if wasRunning { model.controller.start() }
        })
    }
}

/// One picture in the "Up next" strip.
private struct QueueTile: View {
    let wallpaper: Wallpaper
    let theme: Theme
    let badge: String
    let current: Bool
    let action: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        Button { action?() } label: {
            VStack(alignment: .leading, spacing: 6) {
                ThumbImage(url: wallpaper.url, maxPixel: 480)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(current ? Palette.text : (hovering ? Palette.line2 : Palette.line), lineWidth: current ? 2 : 1))
                    .overlay {
                        if hovering && action != nil {
                            Image(systemName: "play.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                                .padding(9).background(.black.opacity(0.55), in: Circle())
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        Text(badge).font(.system(size: 9.5, weight: .bold)).tracking(0.6)
                            .foregroundStyle(current ? .black : Palette.text)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(current ? AnyShapeStyle(Palette.text) : AnyShapeStyle(Color.black.opacity(0.6)), in: Capsule())
                            .padding(7)
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(wallpaper.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.text).lineLimit(1)
                    Text(theme.name).font(.system(size: 11)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .onHover { hovering = $0 }
        .help(current ? "\(wallpaper.title) is on your desktop" : "Show \(wallpaper.title) now")
        .accessibilityLabel(current ? "\(wallpaper.title) from \(theme.name), on your desktop"
                            : "\(wallpaper.title) from \(theme.name), up next. Show now")
    }
}

/// One wallpaper of a theme in rotation: click to show it now, or skip it.
private struct RotationTile: View {
    let wallpaper: Wallpaper
    let current: Bool
    let skipped: Bool
    /// Its place in the plan (0 = next), when it's planned.
    let position: Int?
    let onShow: () -> Void
    let onSkip: () -> Void
    let onView: () -> Void
    let onReveal: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        ThumbImage(url: wallpaper.url, maxPixel: 480)
            .aspectRatio(16 / 10, contentMode: .fit)
            .saturation(skipped ? 0.15 : 1)
            .opacity(skipped ? 0.45 : 1)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(current ? Palette.text : (hovering ? Palette.line2 : Palette.line), lineWidth: current ? 2 : 1))
            .overlay(alignment: .topLeading) { badge.padding(6) }
            .overlay(alignment: .topTrailing) {
                Button(action: onSkip) {
                    Image(systemName: skipped ? "eye" : "eye.slash").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.text).frame(width: 24, height: 24)
                        .background(.black.opacity(0.6), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
                .opacity(hovering || voiceOver ? 1 : 0)
                .help(skipped ? "Include in rotation" : "Skip in rotation")
                .accessibilityLabel(skipped ? "Include \(wallpaper.title) in rotation" : "Skip \(wallpaper.title) in rotation")
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onShow)
            .onHover { hovering = $0 }
            .help(skipped ? "\(wallpaper.title) is skipped. Click to include it"
                  : current ? "\(wallpaper.title) is on your desktop" : "Show \(wallpaper.title) now")
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(wallpaper.title)\(current ? ", on your desktop" : "")\(skipped ? ", skipped" : "")")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onShow() }
            .contextMenu {
                if !skipped { Button("Show Now", systemImage: "desktopcomputer", action: onShow) }
                Button(skipped ? "Include in Rotation" : "Skip in Rotation", systemImage: skipped ? "eye" : "eye.slash", action: onSkip)
                Divider()
                Button("View Full Size", systemImage: "arrow.up.left.and.arrow.down.right", action: onView)
                Button("Show in Finder", systemImage: "folder", action: onReveal)
            }
    }

    @ViewBuilder private var badge: some View {
        if skipped {
            pill("SKIPPED", dark: true)
        } else if current {
            pill("NOW", dark: false)
        } else if let position {
            pill(position == 0 ? "NEXT" : "\(position + 1)", dark: true)
        }
    }

    private func pill(_ s: String, dark: Bool) -> some View {
        Text(s).font(.system(size: 9, weight: .bold)).tracking(0.5)
            .foregroundStyle(dark ? Palette.text : .black)
            .padding(.horizontal, 5).padding(.vertical, 2.5)
            .background(dark ? AnyShapeStyle(Color.black.opacity(0.6)) : AnyShapeStyle(Palette.text), in: Capsule())
    }
}
