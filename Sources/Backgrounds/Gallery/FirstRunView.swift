import SwiftUI

/// Shown when the library folder is missing or has no themes yet.
struct FirstRunView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if model.rootExists && !model.rootReadable { noAccess } else { setup }
    }

    /// The folder exists but macOS denied access to it.
    private var noAccess: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill").font(.system(size: 40, weight: .light)).foregroundStyle(Palette.muted)
                .accessibilityHidden(true)
            Text("Backgrounds can't read your library folder").font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Palette.text)
            Text("Allow access in System Settings → Privacy & Security → Files & Folders → Backgrounds, then press Rescan. Or choose a folder outside Documents.")
                .font(.system(size: 13)).foregroundStyle(Palette.muted).multilineTextAlignment(.center).frame(maxWidth: 520)
            HStack(spacing: 10) {
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                }
                .buttonStyle(PanelButtonStyle(primary: true))
                Button("Choose Another Folder…") { model.chooseFolder() }.buttonStyle(PanelButtonStyle())
                Button("Rescan") { model.rescan() }.buttonStyle(PanelButtonStyle())
            }
        }
        .padding(.vertical, 90)
        .frame(maxWidth: .infinity)
    }

    private var setup: some View {
        VStack(spacing: 18) {
            Image(systemName: "photo.stack").font(.system(size: 44, weight: .light)).foregroundStyle(Palette.muted)
                .accessibilityHidden(true)
            Text(model.rootExists ? "No themes in your library yet" : "Set up your wallpaper library")
                .font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.text)
            VStack(spacing: 6) {
                Text("Backgrounds looks for folders of images laid out like this:")
                Text("\(model.root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))/<source>/<theme>/*.jpg")
                    .font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                Text("For example, copy the backgrounds folder of an Omarchy theme from GitHub into Backgrounds/someuser/My Theme.")
            }
            .font(.system(size: 13)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            .frame(maxWidth: 520)
            HStack(spacing: 10) {
                if model.rootExists {
                    Button("Open Folder") { NSWorkspace.shared.open(model.root) }.buttonStyle(PanelButtonStyle(primary: true))
                } else {
                    Button("Create Folder") { model.createDefaultFolder() }.buttonStyle(PanelButtonStyle(primary: true))
                }
                Button("Choose Another Folder…") { model.chooseFolder() }.buttonStyle(PanelButtonStyle())
                Button("Rescan") { model.rescan() }.buttonStyle(PanelButtonStyle())
            }
            if model.rootExists {
                Button("Find themes in Discover →") { model.screen = .discover }
                    .buttonStyle(.plain).font(.system(size: 12.5)).foregroundStyle(Palette.muted)
            }
        }
        .padding(.vertical, 90)
        .frame(maxWidth: .infinity)
    }
}
