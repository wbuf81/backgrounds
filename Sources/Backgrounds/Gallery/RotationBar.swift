import BackgroundsCore
import SwiftUI

/// Pinned bottom bar: what's selected, mode, interval, Start/Pause, Next, and what's showing now.
struct RotationBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController
    @State private var showSelection = false

    var body: some View {
        let s = controller.settings
        let selectedThemes = model.themes.filter { s.selected.contains($0.key) }
        HStack(spacing: 12) {
            Button { showSelection.toggle() } label: {
                HStack(spacing: 6) {
                    HStack(spacing: -4) {
                        ForEach(selectedThemes.prefix(4)) { t in
                            Circle().fill(Color(hex: t.colors.first ?? "#444")).frame(width: 12, height: 12)
                                .overlay(Circle().stroke(Palette.panel, lineWidth: 1.5))
                        }
                    }
                    Text(selectedThemes.isEmpty ? "No themes selected"
                         : "\(selectedThemes.count) theme\(selectedThemes.count == 1 ? "" : "s") selected")
                        .monospacedDigit()
                    Image(systemName: "chevron.up").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
                }
            }
            .buttonStyle(PanelButtonStyle())
            .popover(isPresented: $showSelection, arrowEdge: .top) { selectionList(selectedThemes) }

            Seg(options: RotationMode.allCases.map { ($0, $0.label) },
                value: Binding(get: { s.mode }, set: { controller.setMode($0) }))

            Menu {
                ForEach(RotationInterval.allCases, id: \.self) { i in
                    Button { controller.setInterval(i) } label: {
                        if i == s.interval { Label(i.label, systemImage: "checkmark") } else { Text(i.label) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "clock").foregroundStyle(Palette.muted)
                    Text(s.interval.label)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                }
            }
            .menuStyle(.button).buttonStyle(PanelButtonStyle()).menuIndicator(.hidden).fixedSize()

            Button {
                s.running ? controller.pause() : controller.start()
            } label: {
                Label(s.running ? "Pause" : "Start", systemImage: s.running ? "pause.fill" : "play.fill")
            }
            .buttonStyle(PanelButtonStyle(primary: true))
            .disabled(!s.running && !controller.canStart)

            Button { controller.next() } label: { Label("Next", systemImage: "forward.fill") }
                .buttonStyle(PanelButtonStyle())
                .disabled(!controller.canStart)

            Spacer(minLength: 12)

            if let err = controller.lastError {
                Label("Couldn't set wallpaper", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(Color(hex: "#e5b567"))
                    .help(err)
                    .accessibilityLabel("Couldn't set the wallpaper: \(err)")
            }

            nowShowing
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .background(Palette.bg.opacity(0.74))
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    @ViewBuilder private var nowShowing: some View {
        if let (w, t) = model.lookup(controller.current) {
            HStack(spacing: 10) {
                ThumbImage(url: w.url, maxPixel: 720).frame(width: 48, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.text).lineLimit(1)
                    Text(statusLine(t)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1)
                }
            }
        } else {
            Text(emptyText)
                .font(.system(size: 12)).foregroundStyle(Palette.muted)
        }
    }

    private var emptyText: String {
        switch controller.poolProblem {
        case .nothingSelected: "Select themes to build a rotation"
        case .allSkipped: "Every wallpaper in your selected themes is skipped"
        case nil: "Press Start to begin"
        }
    }

    private func statusLine(_ t: Theme) -> String {
        guard controller.settings.running else { return "\(t.name) · Paused" }
        if let next = controller.nextChange {
            return "\(t.name) · next at \(next.formatted(date: .omitted, time: .shortened))"
        }
        return "\(t.name) · changes on login and wake"
    }

    private func selectionList(_ themes: [Theme]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if themes.isEmpty {
                Text("Click the circle on any theme to add it.").foregroundStyle(Palette.muted)
            } else {
                ForEach(themes) { t in
                    HStack {
                        Swatches(colors: Array(t.colors.prefix(3)), size: 10)
                        Text(t.name)
                        Spacer()
                        Text("\(t.wallpapers.count)").monospacedDigit().foregroundStyle(Palette.muted)
                        Button { model.toggle(t.key) } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                            .foregroundStyle(Palette.muted)
                    }
                }
                Divider()
                Button("Clear all") { controller.setSelected([]) }.buttonStyle(.plain).foregroundStyle(Palette.muted)
            }
        }
        .font(.system(size: 13))
        .padding(14).frame(width: 280)
    }
}
