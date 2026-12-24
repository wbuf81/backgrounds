import AppKit
import BackgroundsCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var controller: RotationController
    @FocusState private var searchFocused: Bool
    @State private var keyMonitor: Any?
    @State private var mouseMonitor: Any?

    var body: some View {
        NavigationStack(path: $model.path) {
            Group {
                if model.screen == .library {
                    GalleryView(model: model, controller: controller)
                } else {
                    DiscoverView(discover: model.discover)
                }
            }
                .toolbar {
                    ToolbarItem(placement: .navigation) { HeaderTitle(model: model) }
                        .sharedBackgroundVisibility(.hidden)
                    ToolbarSpacer(.flexible)
                    ToolbarItem(placement: .primaryAction) { HeaderControls(model: model, searchFocused: $searchFocused) }
                        .sharedBackgroundVisibility(.hidden)
                }
                .navigationDestination(for: String.self) { key in
                    ThemeDetailView(model: model, controller: controller, themeKey: key)
                }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < AppModel.compactBelow } action: { compact in
            if model.compactToolbar != compact { model.compactToolbar = compact }
        }
        .overlay { rotationDrawer }
        .animation(.easeOut(duration: 0.22), value: model.showRotation)
        .safeAreaInset(edge: .bottom, spacing: 0) { RotationBar(model: model, controller: controller) }
        .overlay(alignment: .bottom) {
            if let t = model.toast {
                ToastView(toast: t, dismiss: model.dismissToast)
                    .padding(.bottom, 72)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .overlay {
            if let v = model.viewer {
                ViewerView(model: model, controller: controller, state: v).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.viewer)
        .overlay {
            if model.screen == .discover { DiscoverViewerOverlay(discover: model.discover) }
        }
        .background { AmbientBackdrop(url: model.backdropURL(current: controller.current)) }
        .toolbarBackground(.regularMaterial, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .environmentObject(model)
        .frame(minWidth: 900, minHeight: 600)
        .onAppear {
            installKeys()
            DispatchQueue.main.async {
                // Don't start with the search field focused, so "/" works as the shortcut.
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        .onDisappear {
            if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
            if let m = mouseMonitor { NSEvent.removeMonitor(m); mouseMonitor = nil }
        }
    }

    /// The "In rotation" drawer, sitting on top of the rotation bar with the rest of the window dimmed.
    @ViewBuilder private var rotationDrawer: some View {
        if model.showRotation {
            GeometryReader { g in
                VStack(spacing: 0) {
                    Color.black.opacity(0.62)
                        .contentShape(Rectangle())
                        .onTapGesture { model.showRotation = false }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    RotationDrawer(model: model, controller: controller)
                        .frame(height: max(300, min(g.size.height - 60, g.size.height * 0.7)))
                        .background(Color.black.opacity(0.62))
                        .transition(.move(edge: .bottom))
                }
            }
            .transition(.opacity)
        }
    }

    /// "/" and ⌘F focus search, Esc clears search / goes back. The viewer handles its own keys first.
    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if model.handleViewerKey(e) { return nil }
            let typing = NSApp.keyWindow?.firstResponder is NSTextView
            let key = e.charactersIgnoringModifiers
            let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let onGrid = model.screen == .library ? model.path.isEmpty : model.discover.path.isEmpty
            if onGrid && ((key == "/" && !typing) || (key?.lowercased() == "f" && mods == .command)) {
                searchFocused = true
                return nil
            }
            if e.keyCode == 53 { // Esc
                if model.screen == .discover {
                    // Clear the search first, then go back from a theme page.
                    let discover = model.discover
                    if typing && searchFocused && !discover.query.isEmpty { discover.query = ""; return nil }
                } else if typing && searchFocused {
                    model.query = ""; searchFocused = false; return nil
                }
                if model.goBack() { return nil }
            }
            // ⌘[ goes back, like Finder and Safari.
            if e.modifierFlags.contains(.command) && e.charactersIgnoringModifiers == "[" && model.goBack() { return nil }
            return e
        }
        // Mouse back button (button 3) and a trackpad swipe right go back too.
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .swipe]) { e in
            let isBack = (e.type == .otherMouseDown && e.buttonNumber == 3) || (e.type == .swipe && e.deltaX > 0)
            return isBack && model.goBack() ? nil : e
        }
    }
}

/// Discover's full-screen viewer, over the whole window like the library's.
private struct DiscoverViewerOverlay: View {
    @ObservedObject var discover: DiscoverModel

    var body: some View {
        ZStack {
            if let v = discover.viewer { RemoteViewer(discover: discover, state: v).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.18), value: discover.viewer)
    }
}

/// The notice pill: message, optional action, close.
struct ToastView: View {
    let toast: Toast
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(toast.message).foregroundStyle(Palette.text)
            if let title = toast.actionTitle, let action = toast.action {
                Button(title) { action(); dismiss() }
                    .buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Color(hex: "#8fc1ff"))
            }
            Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                .buttonStyle(.plain).foregroundStyle(Palette.muted).accessibilityLabel("Dismiss")
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Palette.panel.opacity(0.9), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.line2))
        .shadow(color: .black.opacity(0.5), radius: 18, y: 6)
        .accessibilityElement(children: .contain)
    }
}
