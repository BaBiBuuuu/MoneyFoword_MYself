import Foundation
import UserNotifications
import KakeiboCore

/// DD-NTF-01 通知ポートの実装（C-11）
struct UserNotificationNotifier: Notifier {
    enum CategoryId {
        static let recorded = "kakeibo.recorded"
        static let unparsed = "kakeibo.unparsed"
        static let budget = "kakeibo.budget"
        static let backup = "kakeibo.backup"
    }

    enum ActionId {
        static let note = "kakeibo.action.note"
        static let category = "kakeibo.action.category"
    }

    enum UserInfoKey {
        static let transactionId = "transactionId"
        static let rawMailId = "rawMailId"
    }

    static let backupRequestId = "backup-reminder"

    static func registerCategories() {
        let note = UNTextInputNotificationAction(
            identifier: ActionId.note, title: "タグ・メモ追加", options: [],
            textInputButtonTitle: "保存", textInputPlaceholder: "#タグ メモ（金額・店名も入力できます）")
        let category = UNNotificationAction(identifier: ActionId.category, title: "カテゴリ変更", options: [.foreground])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: CategoryId.recorded, actions: [note, category], intentIdentifiers: []),
            UNNotificationCategory(identifier: CategoryId.unparsed, actions: [], intentIdentifiers: []),
            UNNotificationCategory(identifier: CategoryId.budget, actions: [], intentIdentifiers: []),
            UNNotificationCategory(identifier: CategoryId.backup, actions: [], intentIdentifiers: [])
        ])
    }

    /// 記録の通知の中身（結合試験でも使う）
    static func content(for notice: RecordedNotice) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = notice.title
        c.body = notice.body
        c.sound = .default
        c.categoryIdentifier = CategoryId.recorded
        c.userInfo = [UserInfoKey.transactionId: notice.transactionId.uuidString]
        return c
    }

    func notifyRecorded(_ notice: RecordedNotice) async {
        await add(id: "tx-\(notice.transactionId.uuidString)", content: Self.content(for: notice))
    }

    func notifyUnparsed(_ notice: UnparsedNotice) async {
        let c = UNMutableNotificationContent()
        c.title = notice.title
        c.body = notice.body
        c.sound = .default
        c.categoryIdentifier = CategoryId.unparsed
        c.userInfo = [UserInfoKey.rawMailId: notice.rawMailId.uuidString]
        await add(id: "raw-\(notice.rawMailId.uuidString)", content: c)
    }

    func notifyBudget(_ notice: BudgetNotice) async {
        let c = UNMutableNotificationContent()
        c.title = notice.title
        c.body = notice.body
        c.sound = .default
        c.categoryIdentifier = CategoryId.budget
        await add(id: "budget-\(notice.budgetId.uuidString)-\(notice.month)-\(notice.threshold)", content: c)
    }

    func scheduleBackupReminder(at date: Date?) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.backupRequestId])
        guard let date else { return }
        let c = UNMutableNotificationContent()
        c.title = "バックアップを書き出しましょう"
        c.body = "その他 → バックアップ から JSON を書き出して、ファイル App などに保存してください。"
        c.categoryIdentifier = CategoryId.backup
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.backupRequestId, content: c, trigger: trigger))
    }

    private func add(id: String, content: UNMutableNotificationContent) async {
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
