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
        .safeAreaInset(edge: .bottom, spacing: 0) { RotationBar(model: model, controller: controller) }
        .overlay {
            if let v = model.viewer {
                ViewerView(model: model, controller: controller, state: v).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.viewer)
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

    /// "/" focuses search, Esc clears search / goes back. The viewer handles its own keys first.
    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if model.handleViewerKey(e) { return nil }
            let typing = NSApp.keyWindow?.firstResponder is NSTextView
            if e.charactersIgnoringModifiers == "/" && !typing && model.path.isEmpty && model.screen == .library {
                searchFocused = true
                return nil
            }
            if e.keyCode == 53 { // Esc
                if typing && searchFocused { model.query = ""; searchFocused = false; return nil }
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
