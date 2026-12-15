import Foundation
import UserNotifications
import KakeiboCore

/// DD-NTF-02 通知への応答（C-11）
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {

    /// 応答の中身（UNNotificationResponse から取り出したもの。結合試験で直接渡す）
    struct Response: Equatable {
        var categoryId: String
        var actionId: String
        var userInfo: [String: String]
        var text: String?
    }

    enum Action: Equatable {
        case appliedNote(UUID)
        case open(Route)
        case none
    }

    /// 応答を処理する。画面の移動は呼び出し側（メインスレッド）で行う
    static func handle(_ r: Response, updater: TransactionUpdater) async -> Action {
        let txId = r.userInfo[UserNotificationNotifier.UserInfoKey.transactionId].flatMap(UUID.init(uuidString:))
        switch r.actionId {
        case UserNotificationNotifier.ActionId.note:
            guard let id = txId, let text = r.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .none
            }
            do {
                try await updater.applyNoteInput(transactionId: id, text: text)
                return .appliedNote(id)
            } catch {
                return .none
            }
        case UserNotificationNotifier.ActionId.category:
            return txId.map { .open(.categoryPicker($0)) } ?? .none
        case UNNotificationDefaultActionIdentifier:
            switch r.categoryId {
            case UserNotificationNotifier.CategoryId.recorded:
                return txId.map { .open(.transaction($0)) } ?? .none
            case UserNotificationNotifier.CategoryId.unparsed:
                return .open(.inbox)
            case UserNotificationNotifier.CategoryId.budget:
                return .open(.budget)
            case UserNotificationNotifier.CategoryId.backup:
                return .open(.backup)
            default:
                return .none
            }
        default:
            return .none
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        var info: [String: String] = [:]
        for (k, v) in content.userInfo {
            if let key = k as? String, let value = v as? String { info[key] = value }
        }
        let r = Response(categoryId: content.categoryIdentifier, actionId: response.actionIdentifier, userInfo: info,
                         text: (response as? UNTextInputNotificationResponse)?.userText)
        Task {
            let action = await Self.handle(r, updater: AppEnvironment.shared.updater)
            if case .open(let route) = action {
                await MainActor.run { AppRouter.shared.open(route) }
            }
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
