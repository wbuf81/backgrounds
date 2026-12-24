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
    /// One check at a time, so two can never post about the same themes.
    private var checking = false
    /// A check asked for while one ran; it runs once that one ends.
    private var checkQueued = false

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
    /// next check. Does nothing while alerts are off. Themes are marked announced only once the notification is
    /// posted. A failed load marks nothing and retries sooner. A call while a check runs is folded into one more
    /// check once it ends.
    func check() async {
        guard app.discover.follow.alerts else { return }
        guard !checking else { checkQueued = true; return }
        checking = true
        let loaded = await runCheck()
        checking = false
        if checkQueued {
            checkQueued = false
            if app.discover.follow.alerts { schedule(after: 0) }
            return
        }
        // Turned off during the check: nothing is scheduled (turning alerts on again starts its own check).
        guard let loaded, !Task.isCancelled, app.discover.follow.alerts else { return }
        schedule(after: ReleaseSchedule.nextDelay(succeeded: loaded))
    }

    /// True when the catalog loaded, false when the load failed, nil when alerts were turned off (or the check
    /// cancelled) part way.
    private func runCheck() async -> Bool? {
        let discover = app.discover
        let result = await app.catalogStore.load(force: true)
        guard !Task.isCancelled, discover.follow.alerts else { return nil }
        // Computed against the latest announced set, with no wait before the post; only this check is running.
        guard let fresh = discover.alertCheckLoaded(result) else { return false }
        guard !fresh.isEmpty else { return true }
        let posted = await post(fresh)
        guard !Task.isCancelled, discover.follow.alerts else { return nil }
        discover.recordAlertPost(fresh, posted: posted)
        return true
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

    /// True once macOS has accepted the notification.
    private func post(_ themes: [CatalogTheme]) async -> Bool {
        guard let center = Self.center else { return false }
        let content = UNMutableNotificationContent()
        content.title = "New themes from artists you follow"
        content.body = FollowState.alertText(for: themes)
        content.sound = .default
        let request = UNNotificationRequest(identifier: "release-alert-\(UUID().uuidString)", content: content, trigger: nil)
        do {
            try await center.add(request)
            return true
        } catch {
            NSLog("Backgrounds: couldn't post the release alert: \(error)")
            return false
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
