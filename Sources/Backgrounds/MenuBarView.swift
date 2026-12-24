import BackgroundsCore
import ImageIO
import SwiftUI

/// The menu bar panel: the current wallpaper big, back / play-pause / next, the next few up, and a way into the app.
struct MenuBarView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    private var found: (Wallpaper, Theme)? { model.lookup(controller.current) }
    private var accent: Color { Color(hex: found?.1.colors.first ?? "#8d8d96") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero
            if let err = controller.lastError {
                Label("Couldn't set the wallpaper: \(err)", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11.5)).foregroundStyle(Color(hex: "#e5b567")).lineLimit(2)
                    .padding(.top, 10)
            }
            progress.padding(.top, 10)
            transport.padding(.top, 12)
            upNext.padding(.top, 16)
            if let u = model.visibleUpdate { updateRow(u).padding(.top, 14) }
            openButton.padding(.top, 16)
            footer.padding(.top, 12)
        }
        .padding(14)
        .frame(width: 340)
        .background { AmbientBackdrop(url: found?.0.url) }
        .environmentObject(model)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Current wallpaper

    private var hero: some View {
        let f = found
        return ZStack(alignment: .bottomLeading) {
            if let (w, _) = f {
                ThumbImage(url: w.url, maxPixel: 900)
            } else {
                Palette.panel.overlay {
                    Image(systemName: "photo.stack").font(.system(size: 34, weight: .light)).foregroundStyle(Palette.faint)
                }
            }
            LinearGradient(colors: [.clear, .clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(f?.0.title ?? "Nothing showing yet")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Text(f.map { "\($0.1.name) · \($0.1.source)" } ?? (controller.poolProblem == .allSkipped ? "Every wallpaper in your themes is skipped" : "Pick themes in Backgrounds to start"))
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let t = f?.1 { Swatches(colors: Array(t.colors.prefix(5)), size: 11) }
            }
            .padding(12)
        }
        .frame(width: 312, height: 195)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.16)))
        .overlay(alignment: .topLeading) { statusPill.padding(10) }
        .shadow(color: accent.opacity(0.55), radius: 22, y: 8)
        .contentShape(Rectangle())
        .onTapGesture {
            dismiss()
            openMain()
            if let t = f?.1 { model.open(themeKey: t.key) }
        }
        .help("Open this theme in Backgrounds")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(f.map { "Now showing \($0.0.title) from \($0.1.name)" } ?? "No wallpaper set")
        .accessibilityAddTraits(.isButton)
    }

    private var statusPill: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            HStack(spacing: 5) {
                Image(systemName: controller.settings.running ? (controller.settings.mode == .shuffle ? "shuffle" : "list.number") : "pause.fill")
                    .font(.system(size: 9, weight: .heavy))
                Text(statusText(now: ctx.date)).monospacedDigit()
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .background(Color.black.opacity(0.3), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
            .fixedSize()
        }
    }

    private func statusText(now: Date) -> String {
        guard controller.settings.running else { return "Paused" }
        guard let next = controller.nextChange else { return "Changes on login and wake" }
        let mins = Int((next.timeIntervalSince(now) / 60).rounded(.up))
        if mins <= 1 { return "Next in under a minute" }
        if mins < 60 { return "Next in \(mins) min" }
        let h = Int((Double(mins) / 60).rounded())
        return h < 24 ? "Next in \(h) hr" : "Next \(next.formatted(date: .abbreviated, time: .shortened))"
    }

    /// Thin bar counting down to the next change, in the theme's color.
    private var progress: some View {
        TimelineView(.periodic(from: .now, by: 2)) { ctx in
            let s = controller.settings
            let total = Double(s.interval.rawValue)
            let frac: Double = {
                guard s.running, total > 0, let next = controller.nextChange else { return 0 }
                return min(max(1 - next.timeIntervalSince(ctx.date) / total, 0), 1)
            }()
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule().fill(LinearGradient(colors: [accent.opacity(0.7), accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(g.size.width * frac, frac > 0 ? 4 : 0))
                        .shadow(color: accent.opacity(0.8), radius: 4)
                }
            }
            .frame(height: 3)
            .animation(.linear(duration: 2), value: frac)
        }
        .accessibilityHidden(true)
    }

    // MARK: - Transport

    private var transport: some View {
        let s = controller.settings
        return HStack(spacing: 10) {
            Button { controller.previous() } label: { Image(systemName: "backward.fill") }
                .buttonStyle(GlassCircleStyle())
                .disabled(!controller.canGoBack)
                .help("Previous wallpaper")
                .accessibilityLabel("Previous wallpaper")
            Button { s.running ? controller.pause() : controller.start() } label: {
                Image(systemName: s.running ? "pause.fill" : "play.fill")
            }
            .buttonStyle(GlassCircleStyle(prominent: true))
            .disabled(!s.running && !controller.canStart)
            .help(s.running ? "Pause rotation" : "Resume rotation")
            .accessibilityLabel(s.running ? "Pause rotation" : "Resume rotation")
            Button { controller.next() } label: { Image(systemName: "forward.fill") }
                .buttonStyle(GlassCircleStyle())
                .disabled(!controller.canStart)
                .help("Next wallpaper")
                .accessibilityLabel("Next wallpaper")
            Spacer()
            Button { controller.setMode(s.mode == .shuffle ? .inOrder : .shuffle) } label: {
                Image(systemName: s.mode == .shuffle ? "shuffle" : "list.number")
            }
            .buttonStyle(GlassCircleStyle(small: true))
            .help(s.mode == .shuffle ? "Shuffle (click for In order)" : "In order (click for Shuffle)")
            .accessibilityLabel(s.mode == .shuffle ? "Shuffle, switch to in order" : "In order, switch to shuffle")
            Menu {
                ForEach(RotationInterval.allCases, id: \.self) { i in
                    Button { controller.setInterval(i) } label: {
                        if i == s.interval { Label(i.label, systemImage: "checkmark") } else { Text(i.label) }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "timer")
                    Text(shortInterval(s.interval))
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).frame(height: 30)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("How often the wallpaper changes")
        }
    }

    private func shortInterval(_ i: RotationInterval) -> String {
        switch i {
        case .min5: "5 min"
        case .min15: "15 min"
        case .min30: "30 min"
        case .hour1: "1 hr"
        case .day1: "Daily"
        case .loginWake: "Wake"
        }
    }

    // MARK: - Up next

    @ViewBuilder private var upNext: some View {
        let items = controller.upNext.compactMap { model.lookup($0) }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("UP NEXT").font(.system(size: 10.5, weight: .bold)).tracking(1.4).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Text("click to show now").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6))
                }
                HStack(spacing: 9) {
                    ForEach(Array(items.enumerated()), id: \.element.0.id) { i, item in
                        UpNextTile(wallpaper: item.0, theme: item.1, first: i == 0) {
                            controller.jump(to: item.0.relPath)
                        }
                    }
                    ForEach(items.count..<3, id: \.self) { _ in Color.clear.frame(width: 98, height: 61) }
                }
            }
        }
    }

    private func updateRow(_ u: AvailableUpdate) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Color(hex: "#8fd19e")).frame(width: 7, height: 7)
            Text("Version \(u.version) is available").foregroundStyle(.white)
            Spacer()
            Button("Download") { dismiss(); model.openUpdate(download: true) }
                .buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Color(hex: "#8fd19e"))
            Button { model.skipUpdate() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                .buttonStyle(.plain).foregroundStyle(.white.opacity(0.6))
                .help("Skip this version").accessibilityLabel("Skip this version")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }

    // MARK: - Open + footer

    private var openButton: some View {
        Button { dismiss(); openMain() } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.grid.2x2.fill")
                Text("Open Backgrounds")
                Spacer()
                Text("⌘O").font(.system(size: 11, weight: .medium)).foregroundStyle(.black.opacity(0.45))
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold))
            }
            .font(.system(size: 13.5, weight: .semibold))
            .padding(.horizontal, 14)
        }
        .buttonStyle(WideButtonStyle())
        .keyboardShortcut("o")
    }

    private var footer: some View {
        HStack(spacing: 2) {
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(GlassCircleStyle(small: true, bare: true)).help("Settings").accessibilityLabel("Settings")
            Button { model.rescan() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(GlassCircleStyle(small: true, bare: true)).help("Rescan library").accessibilityLabel("Rescan library")
            Button { showAbout(root: model.root) } label: { Image(systemName: "info.circle") }
                .buttonStyle(GlassCircleStyle(small: true, bare: true)).help("About Backgrounds").accessibilityLabel("About Backgrounds")
            Spacer()
            Text("\(controller.pool.count) wallpapers in rotation").font(.system(size: 11)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.6))
            Spacer()
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .buttonStyle(GlassCircleStyle(small: true, bare: true)).keyboardShortcut("q")
                .help("Quit Backgrounds (⌘Q)").accessibilityLabel("Quit Backgrounds")
        }
    }

    private func openMain() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "main")
        NSApp.activate()
    }
}

private struct UpNextTile: View {
    let wallpaper: Wallpaper
    let theme: Theme
    let first: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ThumbImage(url: wallpaper.url, maxPixel: 360)
                .frame(width: 98, height: 61)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(hovering ? Color(hex: theme.colors.first ?? "#ffffff") : Color.white.opacity(0.14), lineWidth: hovering ? 2 : 1))
                .overlay {
                    if hovering {
                        Image(systemName: "play.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            .padding(7).background(.black.opacity(0.55), in: Circle())
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if first && !hovering {
                        Text("NEXT").font(.system(size: 8.5, weight: .bold)).tracking(0.6).foregroundStyle(.black)
                            .padding(.horizontal, 4).padding(.vertical, 2)
                            .background(.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 3))
                            .padding(5)
                    }
                }
                .shadow(color: hovering ? Color(hex: theme.colors.first ?? "#ffffff").opacity(0.6) : .clear, radius: 10)
                .scaleEffect(hovering ? 1.05 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .help("\(wallpaper.title) · \(theme.name). Click to show it now")
        .accessibilityLabel("Show \(wallpaper.title) from \(theme.name) now")
    }
}

/// Round glass button for the panel.
private struct GlassCircleStyle: ButtonStyle {
    var prominent = false
    var small = false
    var bare = false

    func makeBody(configuration: Configuration) -> some View {
        GlassCircle(label: configuration.label, pressed: configuration.isPressed,
                    prominent: prominent, small: small, bare: bare)
    }
}

private struct GlassCircle<L: View>: View {
    let label: L
    let pressed: Bool
    let prominent: Bool
    let small: Bool
    let bare: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        let size: CGFloat = small ? 30 : (prominent ? 46 : 38)
        label
            .font(.system(size: small ? 12.5 : (prominent ? 17 : 14), weight: .semibold))
            .foregroundStyle(prominent ? Color.black : .white)
            .frame(width: size, height: size)
            .background {
                if prominent {
                    Circle().fill(.white).shadow(color: .white.opacity(hovering ? 0.5 : 0.3), radius: 10)
                } else if !bare || hovering {
                    ZStack {
                        Circle().fill(.ultraThinMaterial)
                        Circle().fill(.white.opacity(hovering ? 0.1 : 0))
                        Circle().strokeBorder(.white.opacity(0.14))
                    }
                }
            }
            .contentShape(Circle())
            .scaleEffect(pressed ? 0.92 : 1)
            .opacity(enabled ? (bare && !hovering ? 0.7 : 1) : 0.3)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: pressed)
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Full-width primary button.
private struct WideButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.black)
            .frame(height: 42)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .white.opacity(0.18), radius: 12)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

/// The menu bar icon: a tiny rounded thumbnail of the current wallpaper, or a symbol when there is none.
struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController
    @State private var icon: NSImage?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let icon { Image(nsImage: icon) } else { Image(systemName: "photo.stack.fill") }
        }
        .onAppear { model.openMainWindow = { [openWindow] in openWindow(id: "main") } }
        .task(id: controller.current) {
            guard let (w, _) = model.lookup(controller.current) else { icon = nil; return }
            icon = await Task.detached(priority: .utility) { MenuBarLabel.makeIcon(url: w.url) }.value
        }
        .task(id: model.themes.count) {
            // The library may load after the current wallpaper is known.
            if icon == nil, let (w, _) = model.lookup(controller.current) {
                icon = await Task.detached(priority: .utility) { MenuBarLabel.makeIcon(url: w.url) }.value
            }
        }
    }

    nonisolated static func makeIcon(url: URL) -> NSImage? {
        let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96,
                    kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        let size = NSSize(width: 25, height: 16)
        let img = NSImage(size: size, flipped: false) { rect in
            let r = rect.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            // Aspect-fill.
            let iw = CGFloat(cg.width), ih = CGFloat(cg.height)
            let scale = max(r.width / iw, r.height / ih)
            let dw = iw * scale, dh = ih * scale
            NSImage(cgImage: cg, size: .zero).draw(in: NSRect(x: r.midX - dw / 2, y: r.midY - dh / 2, width: dw, height: dh))
            NSGraphicsContext.restoreGraphicsState()
            NSColor.white.withAlphaComponent(0.55).setStroke()
            path.lineWidth = 1
            path.stroke()
            return true
        }
        img.isTemplate = false
        img.accessibilityDescription = "Backgrounds"
        return img
    }
}

/// Where the app's own pages live: the menus and the About window link here.
enum AppLinks {
    static let author = URL(string: "https://github.com/\(UpdateChecker.repo.owner)")!
    static let repo = UpdateChecker.repo.url
    static let help = URL(string: "\(repo.absoluteString)#readme")!
    static let shortcuts = URL(string: "\(repo.absoluteString)#keyboard-and-mouse")!
    static let privacy = URL(string: "\(repo.absoluteString)#privacy-and-network")!
    static let releases = URL(string: "\(repo.absoluteString)/releases")!
    static let issues = URL(string: "\(repo.absoluteString)/issues/new")!
    static let license = URL(string: "\(repo.absoluteString)/blob/main/LICENSE")!
}

@MainActor func showAbout(root: URL) {
    NSApp.activate()
    let folder = root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    let center = NSMutableParagraphStyle()
    center.alignment = .center
    center.paragraphSpacing = 6
    let plain: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: center,
    ]
    let credits = NSMutableAttributedString()
    func text(_ s: String) { credits.append(NSAttributedString(string: s, attributes: plain)) }
    func link(_ s: String, _ url: URL) {
        credits.append(NSAttributedString(string: s, attributes: plain.merging([.link: url]) { $1 }))
    }
    text("A wallpaper gallery and rotator for your Mac.\n")
    text("Made by "); link("Wesley Bard", AppLinks.author); text(" · "); link("Source on GitHub", AppLinks.repo); text("\n")
    text("Discover themes come from the "); link("Omarchy theme marketplace", Marketplace.home)
    text(" and belong to their authors.\n")
    text("Your library is at \(folder).\n")
    link("What\u{2019}s New", AppLinks.releases); text(" · "); link("Report an Issue", AppLinks.issues)
    text(" · "); link("MIT License", AppLinks.license)
    NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
}
