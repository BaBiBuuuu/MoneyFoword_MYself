import Foundation
import KakeiboCore

/// DD-INT-03 ショートカットから届いたメールの受け取りと、途中で止まった取込のやり直し（FR-IMP-26）
///
/// 省電力モードや裏での動作の制限で、iPhone が取込の途中でアプリを止めることがある。
/// 先に控えを書き、結果まで書けなかったものは、次にアプリが開いたときに控えから取り込む。
enum MailReceiver {
    /// env は控えを書いてから取り出す（保存先を開く間に止められても、控えが残る）
    static func receive(_ mail: MailInput, at now: Date, env: () -> AppEnvironment,
                        defaults: UserDefaults = .standard) async -> String {
        // 何より先に「届いた」ことを書く（DD-INT-02）
        let logId = ImportLog.begin(mail, at: now, defaults: defaults)
        return await process(mail, logId: logId, env: env(), defaults: defaults)
    }

    /// 途中で止まった取込を、古い順にやり直す。やり直した件数を返す。
    /// 途中まで進んで記録が済んでいたメールは、重複の判定（FR-IMP-04）で二重にならない
    @discardableResult
    static func retryUnfinished(env: AppEnvironment, defaults: UserDefaults = .standard) async -> Int {
        guard env.storeError == nil else { return 0 }
        let entries = ImportLog.claimUnfinished(defaults)
        for e in entries {
            guard let mail = e.mail else { continue }
            _ = await process(mail, logId: e.id, env: env, defaults: defaults)
        }
        return entries.count
    }

    private static func process(_ mail: MailInput, logId: UUID, env: AppEnvironment, defaults: UserDefaults) async -> String {
        // 保存先を開けなかったときに取り込むと、メモリの上だけに記録されて消える。控えだけ残して次を待つ
        guard env.storeError == nil else {
            ImportLog.abandon(logId)
            return "家計簿のデータを開けませんでした。次にアプリを開いたときに取り込みます"
        }
        // アプリを一度も開かずに呼ばれても、初期カテゴリを入れてから取り込む
        await env.prepare()
        let outcome = await env.importService.importMail(mail)
        if case .failed(.storeError) = outcome {
            ImportLog.abandon(logId)
        } else {
            ImportLog.finish(logId, message: outcome.message, defaults: defaults)
        }
        return outcome.message
    }
}
