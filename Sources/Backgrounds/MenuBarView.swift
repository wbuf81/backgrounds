import BackgroundsCore
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let (w, t) = model.lookup(controller.current) {
            Text("\(w.title) · \(t.name)")
        } else {
            Text("No wallpaper set by Backgrounds")
        }
        Text(controller.settings.running ? "\(controller.settings.mode.label) · \(controller.settings.interval.label)" : "Paused")
        Divider()
        Button("Next Wallpaper") { controller.next() }.disabled(!controller.canStart)
        if controller.settings.running {
            Button("Pause Rotation") { controller.pause() }
        } else {
            Button("Resume Rotation") { controller.start() }.disabled(!controller.canStart)
        }
        Divider()
        Button("Open Backgrounds…") { openMain() }
        Button("Rescan Library") { model.rescan() }
        SettingsLink { Text("Settings…") }
        Toggle("Launch at Login", isOn: Binding(get: { controller.settings.launchAtLogin },
                                                set: { model.setLaunchAtLogin($0) }))
        Divider()
        Button("About Backgrounds") { showAbout() }
        Button("Quit Backgrounds") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func openMain() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "main")
        NSApp.activate()
    }
}

@MainActor func showAbout() {
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: [
        .credits: NSAttributedString(
            string: "Wallpapers from ~/Documents/Backgrounds. macOS applies the wallpaper to the current Space on each display.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]),
    ])
}
