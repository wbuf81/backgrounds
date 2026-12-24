import AppKit
import BackgroundsCore
import Combine
import UserNotifications

/// Release alerts: while the user has them on, checks the marketplace at launch and every six hours (an hour after
/// a failed check) and posts one notification about new themes from followed artists. While they are off nothing
/// is scheduled and nothing is fetched. Clicking the notification opens Discover's Following view.
@MainActor final class ReleaseAlerts: NSObject, UNUserNotificationCenterDelegate {
    private let app: AppModel
    /// The next check, sleeping until it is due. One at a time; cancelled when alerts are turned off.
    private var next: Task<Void, Never>?
    private var subscription: AnyCancellable?

    /// Nil when notifications are unavailable: `UNUserNotificationCenter.current()` crashes outside an app bundle
    /// (for example `swift run`).
    static var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier != nil ? .current() : nil
    }

    /// Make this before the app finishes launching, so a click on a notification that launched the app is handled.
    init(app: AppModel) {
        self.app = app
        super.init()
        Self.center?.delegate = self
    }

    /// Call once at launch. Checks now if alerts are on, then follows the switch: on checks now and schedules
    /// the next check, off cancels it.
    func start() {
        guard subscription == nil else { return }
        // Publishes the current value first, then each change.
        subscription = app.discover.$follow.map(\.alerts).removeDuplicates()
            .sink { [weak self] on in
                if on { self?.schedule(after: 0) } else { self?.stop() }
            }
    }

    /// Force-loads the catalog and posts one notification for themes not announced before, then schedules the
    /// next check. Does nothing while alerts are off. A failed load marks nothing and retries sooner.
    func check() async {
        let discover = app.discover
        guard discover.follow.alerts else { return }
        let result = await app.catalogStore.load(force: true)
        // Alerts were turned off (or off and on again, which starts its own check) during the load.
        guard !Task.isCancelled, discover.follow.alerts else { return }
        let fresh = discover.alertCheckLoaded(result)
        if let fresh, !fresh.isEmpty { await post(fresh) }
        schedule(after: ReleaseSchedule.nextDelay(succeeded: fresh != nil))
    }

    private func schedule(after delay: TimeInterval) {
        next?.cancel()
        next = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            await self?.check()
        }
    }

    private func stop() {
        next?.cancel()
        next = nil
    }

    private func post(_ themes: [CatalogTheme]) async {
        guard let center = Self.center else { return }
        let content = UNMutableNotificationContent()
        content.title = "New themes from artists you follow"
        content.body = FollowState.alertText(for: themes)
        content.sound = .default
        let request = UNNotificationRequest(identifier: "release-alert-\(UUID().uuidString)", content: content, trigger: nil)
        do { try await center.add(request) } catch {
            NSLog("Backgrounds: couldn't post the release alert: \(error)")
        }
    }

    // MARK: Permission

    /// Asks once; later calls return the user's earlier answer. False when notifications are unavailable.
    static func requestPermission() async -> Bool {
        guard let center else { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// True when notifications are turned off for Backgrounds in System Settings, or unavailable.
    static func permissionDenied() async -> Bool {
        guard let center else { return true }
        let status = await withCheckedContinuation { (done: CheckedContinuation<UNAuthorizationStatus, Never>) in
            center.getNotificationSettings { done.resume(returning: $0.authorizationStatus) }
        }
        return status == .denied
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        await openFollowing()
    }

    /// Shows the banner even while Backgrounds is frontmost.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Activates the app, opens the main window like the menu bar's Open Backgrounds, and shows Following.
    private func openFollowing() {
        NSApp.setActivationPolicy(.regular)
        if let open = app.openMainWindow {
            open()
        } else {
            NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
        app.path.removeAll()
        app.screen = .discover
        app.discover.showFollowing()
    }
}
