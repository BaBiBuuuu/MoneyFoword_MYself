import XCTest
import SwiftData
import UserNotifications
import KakeiboCore
@testable import Kakeibo

private typealias Transaction = KakeiboCore.Transaction

private func jst(_ s: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "Asia/Tokyo")
    f.dateFormat = s.count > 10 ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd"
    return f.date(from: s)!
}

private actor CapturingNotifier: Notifier {
    var recorded: [RecordedNotice] = []
    var unparsed: [UnparsedNotice] = []
    var budgets: [BudgetNotice] = []
    func notifyRecorded(_ notice: RecordedNotice) async { recorded.append(notice) }
    func notifyUnparsed(_ notice: UnparsedNotice) async { unparsed.append(notice) }
    func notifyBudget(_ notice: BudgetNotice) async { budgets.append(notice) }
    func scheduleBackupReminder(at date: Date?) async {}
}

/// 結合試験（IT）: SwiftData の保存先・アプリの部品と KakeiboCore を組み合わせる
final class IntegrationTests: XCTestCase {
    var container: ModelContainer!
    var store: SwiftDataLedgerStore!
    let now = jst("2026-12-15 09:00")

    override func setUpWithError() throws {
        container = try StoreLocation.makeContainer(inMemory: true)
        store = SwiftDataLedgerStore(modelContainer: container)
    }

    func sample(_ id: String) -> MailInput {
        SampleMails.sample(id)!.mailInput
    }

    func makeEnv(notifier: Notifier = SilentNotifier()) -> AppEnvironment {
        AppEnvironment(container: container, store: store, notifier: notifier, clock: FixedClock(now: now))
    }

    // MARK: IT-01 保存先（DD-DAT-01, 02）

    func test_IT001_全種類のデータを保存して読み戻せる() async throws {
        let account = Account(name: "テスト銀行", kind: .bank, issuerKey: "smbc-bank", mailAliases: ["A"], debitLabels: ["B"])
        let tag = Tag(name: "旅行")
        let t = Transaction(occurredAt: jst("2026-12-14 10:00"), amount: 1_280, type: .cardSpend, status: .provisional,
                            accountId: account.id, merchant: "店", tagIds: [tag.id], memo: "メモ", templateId: "x")
        let budget = Budget(month: YearMonth(year: 2026, month: 12), categoryId: nil, amount: 5_000)
        let log = BudgetAlertLog(budgetId: budget.id, month: YearMonth(year: 2026, month: 12), threshold: 80)
        let anchor = BalanceAnchor(accountId: account.id, at: now, amount: 100)
        let raw = RawMail(sender: "a@b.c", subject: "s", body: "本文", receivedAt: now, contentHash: "h", result: .success,
                          templateId: "x", transactionId: t.id)
        var c = ChangeSet()
        c.upsertAccounts = [account]
        c.upsertCategories = DefaultCategories.all
        c.upsertTags = [tag]
        c.upsertTransactions = [t]
        c.upsertBudgets = [budget]
        c.insertAlertLogs = [log]
        c.insertAnchors = [anchor]
        c.upsertRawMails = [raw]
        try await store.commit(c)

        let accounts = try await store.accounts()
        XCTAssertEqual(accounts, [account])
        let categories = try await store.categories()
        XCTAssertEqual(categories.count, DefaultCategories.all.count)
        let tags = try await store.tags()
        XCTAssertEqual(tags, [tag])
        let tx = try await store.transaction(id: t.id)
        XCTAssertEqual(tx, t)
        let budgets = try await store.budgets()
        XCTAssertEqual(budgets, [budget])
        let logs = try await store.alertLogs(month: YearMonth(year: 2026, month: 12))
        XCTAssertEqual(logs, [log])
        let anchors = try await store.anchors(accountId: account.id)
        XCTAssertEqual(anchors, [anchor])
        let r = try await store.rawMail(id: raw.id)
        XCTAssertEqual(r, raw)
        let exists = try await store.rawMailExists(contentHash: "h")
        XCTAssertTrue(exists)
    }

    func test_IT002_同じIDは上書きし削除もできる() async throws {
        var t = Transaction(occurredAt: now, amount: 1, type: .cardSpend)
        var c = ChangeSet()
        c.upsertTransactions = [t]
        try await store.commit(c)
        t.amount = 2
        c.upsertTransactions = [t]
        try await store.commit(c)
        var all = try await store.transactions(.all)
        XCTAssertEqual(all.map(\.amount), [2])
        var d = ChangeSet()
        d.deleteTransactionIds = [t.id]
        try await store.commit(d)
        all = try await store.transactions(.all)
        XCTAssertTrue(all.isEmpty)
    }

    func test_IT003_取引の絞り込み() async throws {
        let a = UUID()
        let txs = [
            Transaction(occurredAt: jst("2026-11-30 23:59"), amount: 1, type: .cardSpend, accountId: a),
            Transaction(occurredAt: jst("2026-12-01"), amount: 2, type: .cardSpend, status: .provisional, accountId: a, templateId: "t"),
            Transaction(occurredAt: jst("2026-12-31 23:59"), amount: 3, type: .deposit, transferAccountId: a),
            Transaction(occurredAt: jst("2027-01-01"), amount: 4, type: .cardSpend, accountId: a)
        ]
        var c = ChangeSet()
        c.upsertTransactions = txs
        try await store.commit(c)
        let dec = YearMonth(year: 2026, month: 12).interval(in: .japan)
        var r = try await store.transactions(TransactionQuery(occurredFrom: dec.start, occurredTo: dec.end))
        XCTAssertEqual(r.map(\.amount), [2, 3])
        r = try await store.transactions(TransactionQuery(accountIds: [a], statuses: [.provisional], templateIds: ["t"]))
        XCTAssertEqual(r.map(\.amount), [2])
        r = try await store.transactions(TransactionQuery(accountIds: [a], types: [.deposit]))
        XCTAssertEqual(r.map(\.amount), [3])
    }

    func test_IT004_復元で置き換え_書き出しと一致する() async throws {
        let env = makeEnv()
        await env.prepare()
        _ = await env.importService.importMail(sample("smbc-card-usage"))
        _ = await env.importService.importMail(sample("smbc-deposit"))
        let before = try await store.snapshot(exportedAt: now)
        let data = try BackupCodec.encode(before)

        let other = SwiftDataLedgerStore(modelContainer: try StoreLocation.makeContainer(inMemory: true))
        var c = ChangeSet()
        c.upsertTransactions = [Transaction(occurredAt: now, amount: 999, type: .cardSpend)]
        try await other.commit(c)
        try await other.replaceAll(try BackupCodec.decode(data).get())
        let after = try await other.snapshot(exportedAt: now)
        XCTAssertEqual(after, before)
    }

    func test_IT005_ファイルに保存したデータは開き直しても残る() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "it-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func open() throws -> SwiftDataLedgerStore {
            SwiftDataLedgerStore(modelContainer: try StoreLocation.makeContainer(url: dir.appending(path: "Kakeibo.store")))
        }
        let t = Transaction(occurredAt: now, amount: 777, type: .cardSpend)
        do {
            let s = try open()
            var c = ChangeSet()
            c.upsertTransactions = [t]
            try await s.commit(c)
        }
        let reopened = try open()
        let back = try await reopened.transaction(id: t.id)
        XCTAssertEqual(back, t)
    }

    func test_IT006_保存すると画面へ変更を知らせる() async throws {
        let e = expectation(forNotification: .ledgerDidChange, object: nil)
        var c = ChangeSet()
        c.upsertTags = [Tag(name: "x")]
        try await store.commit(c)
        await fulfillment(of: [e], timeout: 2)
    }

    // MARK: IT-02 取込の流れ（SAD SQ-01〜04）

    func test_IT007_初期カテゴリを入れてから取込し重複は無視する() async throws {
        let notifier = CapturingNotifier()
        let env = makeEnv(notifier: notifier)
        XCTAssertNil(env.catalogError, env.catalogError ?? "")
        await env.prepare()
        let first = await env.importService.importMail(sample("smbc-card-usage"))
        guard case .recorded(let id, _, false) = first else { return XCTFail("\(first)") }
        let second = await env.importService.importMail(sample("smbc-card-usage"))
        XCTAssertEqual(second, .duplicate)
        let t = try await store.transaction(id: id)
        XCTAssertEqual(t?.amount, 500)
        XCTAssertEqual(t?.categoryId, DefaultCategories.id(forKey: "uncategorized"))
        let notices = await notifier.recorded
        XCTAssertEqual(notices.count, 1)
    }

    func test_IT008_速報と確報を照合し_引落と未済をつなぐ() async throws {
        let env = makeEnv()
        await env.prepare()
        _ = await env.importService.importMail(sample("jre-card-sokuho"))
        let k = await env.importService.importMail(sample("jre-card-kakuho"))
        guard case .reconciled = k else { return XCTFail("\(k)") }
        _ = await env.importService.importMail(sample("smbc-card-usage"))
        let debit = await env.importService.importMail(sample("smbc-debit-notice"))
        guard case .recorded(let debitId, _, _) = debit else { return XCTFail("\(debit)") }
        let failed = await env.importService.importMail(sample("smbc-debit-failed"))
        guard case .debitFailed(let id, _) = failed else { return XCTFail("\(failed)") }
        XCTAssertEqual(id, debitId)
        let all = try await store.transactions(.all)
        XCTAssertEqual(all.filter { $0.type == .cardSpend }.count, 2)
        XCTAssertEqual(all.first { $0.id == debitId }?.status, .failed)
    }

    func test_IT009_解析できないメールは未解析トレイに入る() async throws {
        let notifier = CapturingNotifier()
        let env = makeEnv(notifier: notifier)
        let m = MailInput(body: "x", subject: "キャンペーン", sender: "statement@vpass.ne.jp", receivedAt: now)
        let r = await env.importService.importMail(m)
        XCTAssertEqual(r, .failed(reason: .noTemplateForSubject))
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.count, 1)
        let unparsed = await notifier.unparsed
        XCTAssertEqual(unparsed.first?.rawMailId, inbox.first?.id)
    }

    func test_IT010_アプリの設定をKakeiboCoreの設定に変換する() {
        let d = UserDefaults.standard
        let keys = [AppSettings.Key.showAmountInNotification, AppSettings.Key.rawMailRetentionDays, AppSettings.Key.backupReminderEnabled]
        let saved = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { d.set(v, forKey: k) } }
        AppSettings.registerDefaults()
        d.set(false, forKey: AppSettings.Key.showAmountInNotification)
        d.set(30, forKey: AppSettings.Key.rawMailRetentionDays)
        d.set(false, forKey: AppSettings.Key.backupReminderEnabled)
        let core = AppSettings.core
        XCTAssertFalse(core.showAmountInNotification)
        XCTAssertEqual(core.rawMailRetentionDays, 30)
        XCTAssertFalse(core.backupReminderEnabled)
        XCTAssertEqual(core.provisionalStaleDays, CoreSettings().provisionalStaleDays)
    }

    // MARK: IT-03 通知（DD-NTF-01, 02）

    func test_IT011_通知の入力で金額を入れカテゴリ変更と各通知のタップで画面を開く() async throws {
        let env = makeEnv()
        await env.prepare()
        guard case .recorded(let id, _, true) = await env.importService.importMail(sample("smbc-deposit")) else {
            return XCTFail()
        }
        typealias R = NotificationResponder
        let info = ["transactionId": id.uuidString]
        var a = await R.handle(.init(categoryId: "kakeibo.recorded", actionId: "kakeibo.action.note", userInfo: info,
                                     text: "250000 #給与"), updater: env.updater)
        XCTAssertEqual(a, .appliedNote(id))
        let t = try await store.transaction(id: id)
        XCTAssertEqual(t?.amount, 250_000)
        XCTAssertEqual(t?.amountNeedsInput, false)

        a = await R.handle(.init(categoryId: "kakeibo.recorded", actionId: "kakeibo.action.note", userInfo: info, text: "  "),
                           updater: env.updater)
        XCTAssertEqual(a, NotificationResponder.Action.none)
        a = await R.handle(.init(categoryId: "kakeibo.recorded", actionId: "kakeibo.action.category", userInfo: info, text: nil),
                           updater: env.updater)
        XCTAssertEqual(a, .open(.categoryPicker(id)))
        a = await R.handle(.init(categoryId: "kakeibo.recorded", actionId: UNNotificationDefaultActionIdentifier, userInfo: info, text: nil),
                           updater: env.updater)
        XCTAssertEqual(a, .open(.transaction(id)))
        a = await R.handle(.init(categoryId: "kakeibo.unparsed", actionId: UNNotificationDefaultActionIdentifier, userInfo: [:], text: nil),
                           updater: env.updater)
        XCTAssertEqual(a, .open(.inbox))
        a = await R.handle(.init(categoryId: "kakeibo.budget", actionId: UNNotificationDefaultActionIdentifier, userInfo: [:], text: nil),
                           updater: env.updater)
        XCTAssertEqual(a, .open(.budget))
        a = await R.handle(.init(categoryId: "kakeibo.backup", actionId: UNNotificationDefaultActionIdentifier, userInfo: [:], text: nil),
                           updater: env.updater)
        XCTAssertEqual(a, .open(.backup))
    }

    func test_IT012_記録の通知はカテゴリとIDを持つ() {
        let id = UUID()
        let c = UserNotificationNotifier.content(for: RecordedNotice(transactionId: id, title: "Olive", body: "500円", needsInput: false))
        XCTAssertEqual(c.categoryIdentifier, "kakeibo.recorded")
        XCTAssertEqual(c.userInfo["transactionId"] as? String, id.uuidString)
        XCTAssertEqual(c.title, "Olive")
    }

    @MainActor
    func test_IT013_通知から開く画面の振り分け() {
        let router = AppRouter()
        router.open(.budget)
        XCTAssertEqual(router.tab, .budget)
        XCTAssertNil(router.sheet)
        router.open(.inbox)
        XCTAssertEqual(router.sheet, .inbox)
    }

    // MARK: IT-04 保守（DD-MNT-01）

    func test_IT014_保存期間を過ぎた本文を消す() async throws {
        let env = makeEnv()
        let old = RawMail(sender: "a", subject: "old", body: "本文", receivedAt: jst("2026-01-01"), contentHash: "1", result: .success)
        var c = ChangeSet()
        c.upsertRawMails = [old]
        try await store.commit(c)
        let n = try await env.maintenance.purgeRawBodies(retentionDays: 90)
        XCTAssertEqual(n, 1)
        let r = try await store.rawMail(id: old.id)
        XCTAssertNil(r?.body)
        let still = try await store.rawMailExists(contentHash: "1")
        XCTAssertTrue(still)
    }

    // MARK: IT-05 画面に渡す値・時計・同梱テンプレート（IFC-05, 06, 09）

    func test_IT015_保存した取引から集計と残高を計算し時計で予定が確定に変わる() async throws {
        let env = makeEnv()
        await env.prepare()
        _ = await env.importService.importMail(sample("smbc-card-usage"))       // カード支出 500
        _ = await env.importService.importMail(sample("smbc-debit-notice"))     // 12/26 の引落予定 52,000
        let accounts = try await store.accounts()
        let bank = try XCTUnwrap(accounts.first { $0.kind == .bank })
        let card = try XCTUnwrap(accounts.first { $0.kind == .card })
        var a = ChangeSet()
        a.insertAnchors = [BalanceAnchor(accountId: bank.id, at: jst("2026-12-01"), amount: 100_000)]
        try await store.commit(a)
        let txs = try await store.transactions(.all)
        let categories = try await store.categories()
        let anchor = try await store.latestAnchor(accountId: bank.id)
        let s = LedgerCalculator.monthSummary(month: YearMonth(year: 2026, month: 12), transactions: txs,
                                              categories: categories, now: now, calendar: .japan)
        XCTAssertEqual(s.expense, 500)
        let before = FixedClock(now: jst("2026-12-25 23:59"))
        let after = FixedClock(now: jst("2026-12-26 00:00"))
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: bank.id, anchor: anchor, transactions: txs, now: before.now), 100_000)
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: bank.id, anchor: anchor, transactions: txs, now: after.now), 48_000)
        XCTAssertEqual(BalanceCalculator.cardUnpaid(cardId: card.id, anchor: nil, transactions: txs, now: before.now), 500)
        XCTAssertEqual(BalanceCalculator.cardUnpaid(cardId: card.id, anchor: nil, transactions: txs, now: after.now), 500 - 52_000)
    }

    func test_IT016_アプリに同梱したテンプレートと見本を読める() {
        let env = makeEnv()
        XCTAssertNil(env.catalogError)
        XCTAssertEqual(env.catalog?.templates.count, 9)
        XCTAssertEqual(env.catalog?.issuers.count, 3)
        XCTAssertEqual(SampleMails.all().count, 11)
    }

    // MARK: IT-06 性能（NFR-03, NFR-04。目標は TBD-11）

    func test_IT017_取引5万件で取込1秒以内_月の集計0点5秒以内_一覧の読込1秒以内() async throws {
        let ctx = ModelContext(container)
        ctx.autosaveEnabled = false
        let bank = UUID(), card = UUID()
        let food = DefaultCategories.id(forKey: "food.dining")
        let start = jst("2022-01-01")
        for i in 0..<50_000 {
            let day = Double(i % 1_800) * 86_400 + Double(i % 600) * 60
            let t = Transaction(occurredAt: start.addingTimeInterval(day), amount: 100 + i % 5_000,
                                type: i % 10 == 0 ? .deposit : .cardSpend, accountId: i % 10 == 0 ? bank : card,
                                merchant: "店\(i % 300)", categoryId: food)
            ctx.insert(TransactionEntity(t))
            if i % 10_000 == 9_999 { try ctx.save() }
        }
        try ctx.save()
        let env = makeEnv()
        await env.prepare()
        let count = try await store.transactions(.all).count
        XCTAssertEqual(count, 50_000)

        let clock = ContinuousClock()
        // NFR-03: 1 件の取込
        let importTime = await clock.measure {
            _ = await env.importService.importMail(sample("smbc-card-usage"))
        }
        // NFR-04: 月の集計（保存先から月の分を読んで計算）
        let month = YearMonth(year: 2026, month: 12)
        let categories = try await store.categories()
        let summaryTime = try await clock.measure {
            let r = month.interval(in: .japan)
            let txs = try await store.transactions(TransactionQuery(occurredFrom: r.start, occurredTo: r.end))
            _ = LedgerCalculator.monthSummary(month: month, transactions: txs, categories: categories, now: now, calendar: .japan)
        }
        // NFR-04: 一覧の初期表示（画面のデータの読込。表示中の月・基準点の後・予定・要入力だけを読む。DD-DAT-02）
        let data = await LedgerData(env: env)
        let listTime = await clock.measure {
            await data.reload()
        }
        let loadedCount = await data.transactions.count
        XCTAssertGreaterThan(loadedCount, 0)
        XCTAssertLessThan(loadedCount, 50_000)
        print("IT-017 取込 \(importTime) / 月の集計 \(summaryTime) / 画面のデータの読込 \(listTime)（\(loadedCount) 件）")
        XCTAssertLessThan(importTime, .seconds(1))
        XCTAssertLessThan(summaryTime, .milliseconds(500))
        XCTAssertLessThan(listTime, .seconds(1))
    }

    // MARK: IT-07 画面のデータの読込範囲（DD-DAT-02, NFR-04）

    func test_IT018_画面のデータは必要な範囲だけ読み_残高は全件で計算したものと同じ() async throws {
        let bank = Account(name: "テスト銀行", kind: .bank)
        let old = Transaction(occurredAt: jst("2026-08-05"), amount: 700, type: .withdrawal)
        let txs = [
            Transaction(occurredAt: jst("2026-09-15"), amount: 5_000, type: .deposit, accountId: bank.id),
            Transaction(occurredAt: jst("2026-10-10"), amount: 3_000, type: .deposit, accountId: bank.id),
            Transaction(occurredAt: jst("2026-12-10"), amount: 1_000, type: .withdrawal, accountId: bank.id),
            Transaction(occurredAt: jst("2026-06-01"), amount: 0, type: .cardSpend, amountNeedsInput: true),
            old,
        ]
        let anchor = BalanceAnchor(accountId: bank.id, at: jst("2026-10-01"), amount: 100_000)
        var c = ChangeSet()
        c.upsertAccounts = [bank]
        c.insertAnchors = [anchor]
        c.upsertTransactions = txs
        try await store.commit(c)

        let env = makeEnv()
        let data = await LedgerData(env: env)
        await data.reload()
        let all = try await store.transactions(.all)
        let expected = BalanceCalculator.estimatedBalance(accountId: bank.id, anchor: anchor,
                                                          transactions: all.filter { $0.involves(bank.id) }, now: now)
        let balance = await data.balance(bank)
        XCTAssertEqual(expected, 102_000)
        XCTAssertEqual(balance, expected)
        let needs = await data.needsInput.count
        XCTAssertEqual(needs, 1)
        let aug = YearMonth(year: 2026, month: 8)
        var inAug = await data.transactions(in: aug)
        XCTAssertTrue(inAug.isEmpty, "表示していない月は読まない")
        await data.ensureLoaded(aug)
        inAug = await data.transactions(in: aug)
        XCTAssertEqual(inAug.map(\.id), [old.id])
    }

    // MARK: IT-019〜021 カードの請求・使えるお金・データを消す（SRS 1.3）

    func test_IT019_カードの締め日と引落日を保存して読み戻せる() async throws {
        let card = Account(name: "Olive", kind: .card, billing: CardBilling(closingDay: 15, paymentMonthOffset: 2, paymentDay: 4))
        let none = Account(name: "未設定", kind: .card)
        var c = ChangeSet()
        c.upsertAccounts = [card, none]
        try await store.commit(c)
        var accounts = try await store.accounts()
        XCTAssertEqual(accounts.first { $0.id == card.id }?.billing, card.billing)
        XCTAssertNil(accounts.first { $0.id == none.id }?.billing)
        // 外すと未設定に戻る
        var cleared = card
        cleared.billing = nil
        c = ChangeSet()
        c.upsertAccounts = [cleared]
        try await store.commit(c)
        accounts = try await store.accounts()
        XCTAssertNil(accounts.first { $0.id == card.id }?.billing)
    }

    func test_IT020_スキーマ版1のストアを版2に移行してもデータが残る() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "it-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Kakeibo.store")
        let accountId = UUID()
        let t = Transaction(occurredAt: now, amount: 4_321, type: .cardSpend, accountId: accountId)
        do {
            // 版 1 のアプリが作ったストア
            let schema = Schema(versionedSchema: KakeiboSchemaV1.self)
            let v1 = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(v1)
            context.insert(KakeiboSchemaV1.AccountEntity(id: accountId, name: "Olive", kind: "card", issuerKey: "smbc-card",
                                                         debitLabels: ["ミツイスミトモカード"]))
            context.insert(TransactionEntity(t))
            try context.save()
        }
        let migrated = SwiftDataLedgerStore(modelContainer: try StoreLocation.makeContainer(url: url))
        let accounts = try await migrated.accounts()
        XCTAssertEqual(accounts.map(\.id), [accountId])
        XCTAssertEqual(accounts.first?.debitLabels, ["ミツイスミトモカード"])
        XCTAssertNil(accounts.first?.billing)
        let txs = try await migrated.transactions(.all)
        XCTAssertEqual(txs.map(\.amount), [4_321])
        // 移行後は締め日を保存できる
        var a = accounts[0]
        a.billing = CardBilling(closingDay: 31, paymentMonthOffset: 1, paymentDay: 26)
        var c = ChangeSet()
        c.upsertAccounts = [a]
        try await migrated.commit(c)
        let saved = try await migrated.accounts()
        XCTAssertEqual(saved.first?.billing, a.billing)
    }

    func test_IT021_請求額を入れ事前通知で直し_使えるお金を出し_取引を消す() async throws {
        let bank = Account(name: "三井住友銀行", kind: .bank, issuerKey: "smbc-bank", sortOrder: 0)
        let olive = Account(name: "Olive", kind: .card, issuerKey: "smbc-card", mailAliases: ["Olive/クレジット"],
                            debitAccountId: bank.id, debitLabels: ["ミツイスミトモカード"], sortOrder: 1)
        var c = ChangeSet()
        c.upsertAccounts = [bank, olive]
        c.upsertCategories = DefaultCategories.all
        c.insertAnchors = [BalanceAnchor(accountId: bank.id, at: jst("2026-12-01 09:00"), amount: 200_000)]
        c.upsertTransactions = [
            Transaction(occurredAt: jst("2026-11-20 12:00"), amount: 10_000, type: .cardSpend, accountId: olive.id),
            Transaction(occurredAt: jst("2026-12-10 12:00"), amount: 3_000, type: .cardSpend, accountId: olive.id)
        ]
        try await store.commit(c)

        // 起動時に発信元の初期値（月末締め・翌月 26 日）が入る
        let env1 = AppEnvironment(container: container, store: store, notifier: SilentNotifier(),
                                  clock: FixedClock(now: jst("2026-12-15 09:00")))
        await env1.prepare()
        let card = try await store.accounts().first { $0.id == olive.id }
        XCTAssertEqual(card?.billing, CardBilling(closingDay: 31, paymentMonthOffset: 1, paymentDay: 26))

        // 明細を見て 12 月引落分を入れる → 引落予定日 12/26 は土曜なので 12/28
        let manual = try await env1.updater.setCardBillAmount(cardId: olive.id, dueMonth: YearMonth(year: 2026, month: 12),
                                                              amount: 10_500)
        XCTAssertEqual(manual.occurredAt, jst("2026-12-28"))

        // 事前通知が届くと同じ引落を直す
        let env2 = AppEnvironment(container: container, store: store, notifier: SilentNotifier(),
                                  clock: FixedClock(now: jst("2026-12-25 09:05")))
        let outcome = await env2.importService.importMail(sample("smbc-debit-notice"))
        XCTAssertEqual(outcome.transactionId, manual.id)
        let payments = try await store.transactions(TransactionQuery(types: [.cardPayment]))
        XCTAssertEqual(payments.map(\.amount), [52_000])

        // 画面のデータ: 銀行 200,000 − 引落予定（確定 52,000 ＋ 集計中 3,000）
        let data = await LedgerData(env: env2)
        await data.reload()
        let money = await data.availableMoney
        XCTAssertEqual(money.bankTotal, 200_000)
        XCTAssertEqual(money.cards, ScheduledDebit(confirmed: 52_000, unconfirmed: 3_000))
        XCTAssertEqual(money.available, 145_000)
        let found = await data.account(olive.id)
        let savedCard = try XCTUnwrap(found)
        let bills = await data.bills(savedCard)
        XCTAssertEqual(bills.map(\.status), [.confirmed, .open])

        // 取引を消しても口座とカードの設定は残る
        try await env2.maintenance.reset(.transactions)
        let left = try await store.transactions(.all)
        XCTAssertTrue(left.isEmpty)
        let accounts = try await store.accounts()
        XCTAssertEqual(Set(accounts.map(\.id)), [bank.id, olive.id])
        XCTAssertNotNil(accounts.first { $0.id == olive.id }?.billing)
        let anchors = try await store.anchors(accountId: bank.id)
        XCTAssertTrue(anchors.isEmpty)
    }

    func test_IT022_スキーマ版2のストアを版3に移行し_ルールと毎月の支払いを保存して読み戻せる() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "it-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Kakeibo.store")
        let card = Account(name: "Olive", kind: .card, billing: CardBilling(closingDay: 31, paymentMonthOffset: 1, paymentDay: 26))
        let t = Transaction(occurredAt: now, amount: 4_321, type: .cardSpend, accountId: card.id)
        do {
            // 版 2 のアプリが作ったストア
            let schema = Schema(versionedSchema: KakeiboSchemaV2.self)
            let v2 = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(v2)
            context.insert(AccountEntity(card))
            context.insert(TransactionEntity(t))
            try context.save()
        }
        let migrated = SwiftDataLedgerStore(modelContainer: try StoreLocation.makeContainer(url: url))
        let accounts = try await migrated.accounts()
        XCTAssertEqual(accounts, [card])
        let txs = try await migrated.transactions(.all)
        XCTAssertEqual(txs.map(\.amount), [4_321])

        // 移行後は新しい 2 種類を保存できる
        var rule = MerchantRule(pattern: "店A", match: .contains, categoryId: DefaultCategories.id(forKey: "food.cafe"), updatedAt: now)
        var cost = FixedCost(name: "家賃", amount: 60_000, day: 27, accountId: card.id,
                             categoryId: DefaultCategories.id(forKey: "housing.rent"), memo: "メモ",
                             startMonth: YearMonth(year: 2027, month: 1))
        var c = ChangeSet()
        c.upsertMerchantRules = [rule]
        c.upsertFixedCosts = [cost]
        try await migrated.commit(c)
        // 同じ ID は上書き
        rule.match = .exact
        cost.recordedThrough = YearMonth(year: 2027, month: 1)
        c = ChangeSet()
        c.upsertMerchantRules = [rule]
        c.upsertFixedCosts = [cost]
        try await migrated.commit(c)
        var rules = try await migrated.merchantRules()
        var costs = try await migrated.fixedCosts()
        XCTAssertEqual(rules, [rule])
        XCTAssertEqual(costs, [cost])

        // バックアップから戻しても同じ
        let snapshot = try await migrated.snapshot(exportedAt: now)
        let decoded = try BackupCodec.decode(try BackupCodec.encode(snapshot)).get()
        try await migrated.replaceAll(decoded)
        rules = try await migrated.merchantRules()
        costs = try await migrated.fixedCosts()
        XCTAssertEqual(rules, [rule])
        XCTAssertEqual(costs, [cost])

        c = ChangeSet()
        c.deleteMerchantRuleIds = [rule.id]
        c.deleteFixedCostIds = [cost.id]
        try await migrated.commit(c)
        rules = try await migrated.merchantRules()
        costs = try await migrated.fixedCosts()
        XCTAssertTrue(rules.isEmpty && costs.isEmpty)
    }

    func test_IT023_起動で毎月の支払いを1回だけ記録し_カテゴリを直したお店は次から自動でつく() async throws {
        let env = makeEnv()
        await env.prepare()
        try await env.updater.saveFixedCost(FixedCost(name: "家賃", amount: 60_000, day: 10,
                                                      categoryId: DefaultCategories.id(forKey: "housing.rent"),
                                                      startMonth: YearMonth(year: 2026, month: 12)))
        // 起動、前面に来たとき、メールの取込が重なっても 1 件
        await env.prepare()
        await env.runMaintenance()
        await env.prepare()
        var txs = try await store.transactions(.all)
        XCTAssertEqual(txs.map(\.amount), [60_000])
        XCTAssertEqual(txs.first?.occurredAt, jst("2026-12-10"))

        // 店名の代わりの決まり文句（JRE の速報）は覚えない
        let provisional = await env.importService.importMail(sample("jre-card-sokuho"))
        let cafe = DefaultCategories.id(forKey: "food.cafe")
        try await env.updater.setCategory(transactionId: try XCTUnwrap(provisional.transactionId), categoryId: cafe)
        var rules = try await store.merchantRules()
        XCTAssertTrue(rules.isEmpty)

        func usage(_ at: String) -> MailInput {
            MailInput(body: "Olive/クレジットについてカードの利用内容をお知らせします。\nご利用日時:2026/12/14 10:30\nTEST MART 500円",
                      subject: "ご利用のお知らせ【三井住友カード】", sender: "statement@vpass.ne.jp", receivedAt: jst(at))
        }
        let first = await env.importService.importMail(usage("2026-12-14 10:31"))
        try await env.updater.setCategory(transactionId: try XCTUnwrap(first.transactionId), categoryId: cafe)
        rules = try await store.merchantRules()
        XCTAssertEqual(rules.map(\.pattern), ["TEST MART"])
        let second = await env.importService.importMail(usage("2026-12-14 11:31"))
        let saved = try await store.transaction(id: try XCTUnwrap(second.transactionId))
        XCTAssertEqual(saved?.categoryId, cafe)

        // 画面のデータにも出る
        let data = await LedgerData(env: env)
        await data.reload()
        let shownRules = await data.merchantRules
        let shownCosts = await data.fixedCosts
        XCTAssertEqual(shownRules.count, 1)
        XCTAssertEqual(shownCosts.first?.recordedThrough, YearMonth(year: 2026, month: 12))
        txs = try await store.transactions(.all)
        XCTAssertEqual(txs.count, 4)
    }

    func test_IT024_途中で止まった取込は次に開いたときにやり直し_二重にしない() async throws {
        let suite = "IT024-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let mail = sample("smbc-card-usage")
        let jre = sample("jre-card-sokuho")

        // 保存先を開けないときは、記録したことにせず控えだけを残す
        let broken = AppEnvironment(container: nil, store: InMemoryLedgerStore(), notifier: SilentNotifier(),
                                    storeError: "開けません", clock: FixedClock(now: now))
        _ = await MailReceiver.receive(mail, at: now, env: { broken }, defaults: defaults)
        XCTAssertEqual(ImportLog.entries(defaults).count, 1)
        XCTAssertNil(ImportLog.entries(defaults).first?.message)
        let brokenRetry = await MailReceiver.retryUnfinished(env: broken, defaults: defaults)
        XCTAssertEqual(brokenRetry, 0)

        // 記録は済んだが、結果を書く前に止められた形
        let env = makeEnv()
        await env.prepare()
        _ = await env.importService.importMail(jre)
        let stopped = ImportLog.begin(jre, at: now, defaults: defaults)
        ImportLog.abandon(stopped)
        // いま取込中のものは、やり直しの対象にしない
        let active = ImportLog.begin(sample("smbc-deposit"), at: now, defaults: defaults)

        // 次に開いたとき（2 か所から同時に呼ばれる）
        async let r1 = MailReceiver.retryUnfinished(env: env, defaults: defaults)
        async let r2 = MailReceiver.retryUnfinished(env: env, defaults: defaults)
        let counts = await [r1, r2]
        XCTAssertEqual(counts.reduce(0, +), 2)
        let txs = try await store.transactions(.all)
        XCTAssertEqual(txs.map(\.amount).sorted(), [500, 1_000])
        let unfinished = ImportLog.entries(defaults).filter { $0.message == nil }
        XCTAssertEqual(unfinished.map(\.id), [active])
        ImportLog.abandon(active)

        // ふつうに届いたメールは、その場で結果まで書く
        _ = await MailReceiver.receive(sample("smbc-withdrawal"), at: now, env: { env }, defaults: defaults)
        XCTAssertTrue(ImportLog.entries(defaults).first?.message?.hasPrefix("記録しました") ?? false)
    }
}
