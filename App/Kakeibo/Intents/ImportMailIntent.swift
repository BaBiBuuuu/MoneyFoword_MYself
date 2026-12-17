import AppIntents
import Foundation
import KakeiboCore

/// DD-INT-01 ショートカットから利用通知メールを渡す（IF-01）
struct ImportMailIntent: AppIntent {
    static let title: LocalizedStringResource = "利用通知を取り込む"
    static let description = IntentDescription("メールの本文・件名・差出人・受信日時を家計簿に取り込みます。")
    static let openAppWhenRun = false

    @Parameter(title: "本文")
    var body: String

    @Parameter(title: "件名")
    var subject: String

    @Parameter(title: "差出人")
    var sender: String

    @Parameter(title: "受信日時")
    var receivedAt: Date

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$body) を取り込む") {
            \.$subject
            \.$sender
            \.$receivedAt
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let mail = MailInput(body: body, subject: subject, sender: sender, receivedAt: receivedAt)
        // 何より先に「届いた」ことを書く（DD-INT-02）
        let logId = ImportLog.begin(mail, at: Date())
        // アプリを一度も開かずに呼ばれても、初期カテゴリを入れてから取り込む
        await AppEnvironment.shared.prepare()
        let outcome = await AppEnvironment.shared.importService.importMail(mail)
        ImportLog.finish(logId, message: outcome.message)
        return .result(value: outcome.message)
    }
}
