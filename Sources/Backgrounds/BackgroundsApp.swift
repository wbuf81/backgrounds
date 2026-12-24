import AppKit
import BackgroundsCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Owned here so the first scan and rotation start at launch, whether or not any window or menu ever appears.
    let model = AppModel()
    private var launchedAsLoginItem = false
    /// Made before launch finishes so a click on a release alert that launched the app is handled.
    private var releaseAlerts: ReleaseAlerts?

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAsLoginItem = event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        releaseAlerts = ReleaseAlerts(app: model)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.rescan()   // also runs the first handleLaunchOrWake once the library is loaded
        model.checkForUpdates()
        releaseAlerts?.start()
        // The app can sit in the menu bar for weeks; look again now and then (still at most once a day).
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [model] _ in
            MainActor.assumeIsolated { model.checkForUpdates() }
        }
        if launchedAsLoginItem {
            NSApp.setActivationPolicy(.accessory)
            DispatchQueue.main.async { NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") == true }.forEach { $0.close() } }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)),
                                               name: NSWindow.willCloseNotification, object: nil)
        // macOS only sets the wallpaper on the Space that was showing, so set it again on new Spaces and displays.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(reapply),
                                                          name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reapply),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc func reapply() { model.controller.reapplyCurrent() }

    @objc func didWake() {
        model.rescan()
        model.controller.handleLaunchOrWake()
        model.checkForUpdates()
    }

    @objc func windowWillClose(_ note: Notification) {
        guard let w = note.object as? NSWindow, w.identifier?.rawValue.hasPrefix("main") == true else { return }
        NSApp.setActivationPolicy(.accessory)
        model.discover.leftDiscover()
        let thumbs = model.thumbs
        Task { await thumbs.purgeMemory() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.setActivationPolicy(.regular)
        return true
    }
}

@main
struct BackgroundsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var model: AppModel { delegate.model }

    var body: some Scene {
        Window("Backgrounds", id: "main") {
            ContentView(model: model, controller: model.controller)
                .onAppear { NSApp.setActivationPolicy(.regular) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    model.rescanIfChanged()
                    model.checkForUpdates()
                }
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1320, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Backgrounds") { showAbout(root: model.root) }
                CheckForUpdatesButton(model: model)
            }
            CommandGroup(replacing: .help) {
                Link("Backgrounds Help", destination: AppLinks.help).keyboardShortcut("?")
                Link("Keyboard Shortcuts", destination: AppLinks.shortcuts)
                Link("Privacy and Network Use", destination: AppLinks.privacy)
                Divider()
                Link("What\u{2019}s New", destination: AppLinks.releases)
                Link("Report an Issue\u{2026}", destination: AppLinks.issues)
                Divider()
                Link("Backgrounds on GitHub", destination: AppLinks.repo)
                Link("Wesley Bard on GitHub", destination: AppLinks.author)
                Link("Omarchy Theme Marketplace", destination: Marketplace.home)
            }
            CommandGroup(after: .toolbar) {
                Button("Rescan Library") { model.rescan() }.keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView(model: model, controller: model.controller)
        }

        MenuBarExtra {
            MenuBarView(model: model, controller: model.controller)
        } label: {
            MenuBarLabel(model: model, controller: model.controller)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Checks now and opens Settings, where the result is shown.
private struct CheckForUpdatesButton: View {
    @ObservedObject var model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Check for Updates\u{2026}") {
            model.checkForUpdates(manual: true)
            openSettings()
        }
        .disabled(model.checkingForUpdates)
    }
}
