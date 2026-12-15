import Foundation
import XCTest
@testable import KakeiboCore

/// 試験用の日時（日本時間）
func jst(_ s: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian)
    f.timeZone = TimeZone(identifier: "Asia/Tokyo")
    for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
        f.dateFormat = format
        if let d = f.date(from: s) { return d }
    }
    fatalError("日付の形式が不正: \(s)")
}

/// 通知を記録するだけの Notifier
actor RecordingNotifier: Notifier {
    var recorded: [RecordedNotice] = []
    var unparsed: [UnparsedNotice] = []
    var budgets: [BudgetNotice] = []
    var reminders: [Date?] = []

    func notifyRecorded(_ notice: RecordedNotice) async { recorded.append(notice) }
    func notifyUnparsed(_ notice: UnparsedNotice) async { unparsed.append(notice) }
    func notifyBudget(_ notice: BudgetNotice) async { budgets.append(notice) }
    func scheduleBackupReminder(at date: Date?) async { reminders.append(date) }
}

/// 連番の UUID を作る（試験の再現性のため）
final class SequentialIds: @unchecked Sendable {
    private var n = 0
    private let lock = NSLock()
    func next() -> UUID {
        lock.lock(); defer { lock.unlock() }
        n += 1
        return UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!
    }
}

enum Fixtures {
    static let catalog: TemplateCatalog = {
        switch TemplateCatalog.bundled() {
        case .success(let c): return c
        case .failure(let e): fatalError("同梱テンプレートを読めない: \(e)")
        }
    }()

    static func sample(_ id: String) -> MailInput {
        guard let s = SampleMails.sample(id) else { fatalError("見本がない: \(id)") }
        return s.mailInput
    }

    static func mail(sender: String = "statement@vpass.ne.jp", subject: String = "ご利用のお知らせ【三井住友カード】",
                     body: String, at: Date = jst("2026-12-14 12:00")) -> MailInput {
        MailInput(body: body, subject: subject, sender: sender, receivedAt: at)
    }

    static func parsed(_ mail: MailInput) -> ParsedMail {
        guard case .parsed(let p) = TemplateEngine.parse(mail, catalog: catalog) else {
            fatalError("解析できない: \(mail.subject)")
        }
        return p
    }

    static let categories = DefaultCategories.all

    static func category(_ key: String) -> UUID { DefaultCategories.id(forKey: key) }

    static let oliveCard = Account(id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!, name: "Olive",
                                   kind: .card, issuerKey: "smbc-card", mailAliases: ["Olive/クレジット"],
                                   debitLabels: ["ミツイスミトモカード"], sortOrder: 0)
    static let jreCard = Account(id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!, name: "JRE CARD",
                                 kind: .card, issuerKey: "jre-card", mailAliases: ["JRE CARD"],
                                 debitLabels: ["ビユーカード"], sortOrder: 1)
    static let bank = Account(id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!, name: "三井住友銀行",
                              kind: .bank, issuerKey: "smbc-bank", sortOrder: 2)
    static let otherBank = Account(id: UUID(uuidString: "10000000-0000-0000-0000-000000000004")!, name: "別の銀行",
                                   kind: .bank, sortOrder: 3)
}

func tx(_ type: TransactionType, _ amount: Yen, at: String, effective: String? = nil,
        status: TransactionStatus = .confirmed, account: UUID? = nil, transfer: UUID? = nil,
        category: UUID? = nil, excluded: Bool = false, template: String? = nil, label: String? = nil,
        id: UUID = UUID()) -> Transaction {
    Transaction(id: id, occurredAt: jst(at), effectiveAt: effective.map(jst), amount: amount, type: type,
                status: status, accountId: account, transferAccountId: transfer, debitLabel: label,
                categoryId: category, excluded: excluded, templateId: template)
}
