import BackgroundsCore
import SwiftUI

/// Right-click menu for a theme card (also mirrored by the theme page's buttons).
struct ThemeActions: View {
    @EnvironmentObject private var model: AppModel
    let theme: Theme
    let selected: Bool
    let onToggle: () -> Void
    let onRotate: () -> Void

    var body: some View {
        Button(model.isFavorite(theme.key) ? "Remove from Favorites" : "Add to Favorites",
               systemImage: model.isFavorite(theme.key) ? "heart.slash" : "heart") { model.toggleFavorite(theme.key) }
        Button(selected ? "Remove from Rotation" : "Add to Rotation",
               systemImage: selected ? "minus.circle" : "plus.circle", action: onToggle)
        Button("Rotate Only This Theme", systemImage: "arrow.clockwise", action: onRotate)
        Divider()
        Button("Show in Finder", systemImage: "folder") { model.showInFinder(theme) }
        if let repo = theme.repo {
            Button("Open on GitHub", systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(repo) }
        }
        Divider()
        Button("Move to Trash…", systemImage: "trash", role: .destructive) { model.moveToTrash(theme) }
    }
}
