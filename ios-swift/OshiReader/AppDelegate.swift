import UIKit
import UserNotifications

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationManager.shared.registerNotificationCategories()
        application.setMinimumBackgroundFetchInterval(BackgroundRefreshManager.minimumInterval)
        BackgroundRefreshManager.shared.register()
        // Queue an initial opportunity immediately. The scene-background hook
        // submits again at the lifecycle boundary where iOS can run the work.
        BackgroundRefreshManager.shared.schedule()
        // Eagerly instantiate so its Combine subscription to LocalDB's
        // dataRevision starts this launch — otherwise a session that never
        // opens Settings (the only other place this singleton is touched)
        // would never auto-push local changes to iCloud.
        _ = CloudSyncManager.shared
        observeAppBecameActive()
        return true
    }

    private var didBecomeActiveObserver: NSObjectProtocol?

    /// The feed already contains matches found while away. Turn pending local
    /// alerts into one in-app catch-up notice on return, and mark the app
    /// foreground so new matches only raise that notice.
    ///
    /// Not `applicationDidBecomeActive`: this is a scene-based app, so UIKit
    /// never calls the app delegate's lifecycle methods (confirmed with
    /// breakpoints — 0 calls across launch and a background round trip),
    /// which left `NotificationManager` believing it was always in the
    /// background. The app-level notification is still posted, including on
    /// a cold launch, because the observer is registered before activation.
    private func observeAppBecameActive() {
        guard !OshiReaderApp.isUnitTesting, didBecomeActiveObserver == nil else { return }
        didBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                await NotificationManager.shared.handleAppBecameActive()
                LocalDB.shared.importWidgetFeedItems()
                await LocalDB.shared.updateSchedule()
                await NotificationManager.shared.refreshAuthorizationStatus()
            }
        }
    }

    // Backgrounding work (flush pending writes, queue the next refresh) is
    // driven from `OshiReaderApp`'s `scenePhase` observer — the single path,
    // since scene-based SwiftUI apps do not reliably deliver
    // `applicationDidEnterBackground` here.

    func application(
        _ application: UIApplication,
        performFetchWithCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        AppLogger.network.notice("Legacy background fetch started")
        Task { @MainActor in
            let outcome = await BackgroundRefreshManager.shared.refreshNow()
            AppLogger.network.notice("Legacy background fetch completed outcome=\(String(describing: outcome))")
            switch outcome {
            case .newData: completionHandler(.newData)
            case .noData: completionHandler(.noData)
            case .failed: completionHandler(.failed)
            }
        }
    }

    // Local matches are already visible in the feed while the app is open, so
    // a local alert gets no banner or sound; it only bumps the in-app
    // "N new matches" notice. A review update stays in the list silently.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.identifier.hasPrefix("oshireader-new-term-") {
            guard !NotificationManager.isReviewUpdate(notification.request) else {
                completionHandler([.list])
                return
            }
            completionHandler([])
            Task { @MainActor in
                NotificationManager.shared.handleForegroundLocalDelivery(notification.request)
            }
        } else {
            completionHandler([.banner, .list, .sound, .badge])
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            let userInfo = response.notification.request.content.userInfo
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
               response.notification.request.identifier.hasPrefix(EventReminderScheduler.identifierPrefix),
               userInfo["url"] == nil {
                AppIntentNavigationManager.shared.pendingSchedule = true
            }
            switch response.actionIdentifier {
            case NotificationManager.saveActionIdentifier:
                NotificationNavigationManager.shared.save(userInfo: userInfo)
            case NotificationManager.openActionIdentifier, UNNotificationDefaultActionIdentifier:
                NotificationNavigationManager.shared.open(userInfo: userInfo)
            default:
                break
            }
            // Tell the system the interaction is handled before queue draining,
            // which may suspend while preparing notification attachments.
            completionHandler()
            await NotificationManager.shared.drainQueuedIndividualNotifications()
        }
    }
}
