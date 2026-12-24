import SwiftUI
import UserNotifications
import KakeiboCore

@main
struct KakeiboApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var data = LedgerData()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(data)
                .environment(AppRouter.shared)
                .task {
                    await AppEnvironment.shared.prepare()
                    await MailReceiver.retryUnfinished(env: .shared)
                    await data.reload()
                }
                .onReceive(NotificationCenter.default.publisher(for: .ledgerDidChange)) { _ in
                    Task { await data.reload() }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await AppEnvironment.shared.runMaintenance()
                await MailReceiver.retryUnfinished(env: .shared)
                await data.reload()
            }
        }
    }
}

/// 通知の設定（DD-APP-01, DD-NTF-01）
final class AppDelegate: NSObject, UIApplicationDelegate {
    private let responder = NotificationResponder()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = responder
        UserNotificationNotifier.registerCategories()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        return true
    }
}
