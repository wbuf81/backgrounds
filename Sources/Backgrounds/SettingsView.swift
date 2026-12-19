import AppKit
import BackgroundsCore
import ServiceManagement
import SwiftUI

/// Small settings window (⌘,): library folder + rescan, and launch at login.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController
    @AppStorage(AppModel.showRepoInfoKey) private var showRepoInfo = true

    var body: some View {
        Form {
            Section("Library") {
                LabeledContent("Folder") {
                    HStack(spacing: 8) {
                        Text(model.root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                        Button("Choose…") { model.chooseFolder() }
                        Button("Show in Finder") { NSWorkspace.shared.open(model.root) }.disabled(!model.rootExists)
                    }
                }
                LabeledContent("Contents") {
                    Text("\(model.themes.count) themes · \(model.themes.reduce(0) { $0 + $1.wallpapers.count }) wallpapers")
                        .monospacedDigit()
                }
                LabeledContent("Last scanned") {
                    HStack(spacing: 8) {
                        if model.scanning {
                            ProgressView().controlSize(.small)
                            Text("Scanning…")
                        } else {
                            Text(model.lastScan.map { $0.formatted(date: .omitted, time: .standard) } ?? "Not yet")
                        }
                        Button("Rescan Now") { model.rescan() }.disabled(model.scanning)
                    }
                }
                Text("Add a theme by putting a folder of images in a source folder, e.g. Backgrounds/bjarneo/My Theme. The library also rescans whenever you switch to the app.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("General") {
                Toggle("Launch at login", isOn: Binding(get: { controller.settings.launchAtLogin },
                                                        set: { model.setLaunchAtLogin($0) }))
                if controller.settings.launchAtLogin && model.loginItemStatus == .requiresApproval {
                    HStack(spacing: 8) {
                        Label("macOS needs you to allow Backgrounds in Login Items.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color(hex: "#e5b567"))
                        Spacer()
                        Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    .font(.callout)
                } else if controller.settings.launchAtLogin && model.loginItemStatus != .enabled {
                    Label("macOS hasn't turned on the login item. Try switching this off and on again.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(Color(hex: "#e5b567"))
                }
                Text("Keeps rotation running after you restart your Mac. Backgrounds lives in the menu bar when its window is closed.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Theme pages") {
                Toggle("Show GitHub info", isOn: $showRepoInfo)
                Text("Theme pages show the author, description, stars and license from the theme's GitHub repo. Backgrounds looks each repo up at most once a day and remembers it. Turn this off to keep theme pages offline.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
    }
}
