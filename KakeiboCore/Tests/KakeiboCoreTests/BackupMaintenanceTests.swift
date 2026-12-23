import XCTest
@testable import KakeiboCore

/// DD-BAK-01〜02、DD-MNT-01、DD-DOM-03、DD-DAT-03
final class BackupMaintenanceTests: XCTestCase {
    let now = jst("2026-12-15 09:00")

    func sampleSnapshot() -> BackupSnapshot {
        let t = Transaction(occurredAt: jst("2026-12-14 10:30"), amount: 1_280, type: .cardSpend,
                            accountId: Fixtures.oliveCard.id, merchant: "店, \"テスト\"",
                            categoryId: Fixtures.category("food.convenience"), memo: "1行目\n2行目")
        return BackupSnapshot(exportedAt: now, accounts: [Fixtures.oliveCard, Fixtures.bank],
                              categories: Fixtures.categories, tags: [Tag(name: "旅行")], transactions: [t],
                              budgets: [Budget(month: YearMonth(year: 2026, month: 12), amount: 1)],
                              budgetAlertLogs: [BudgetAlertLog(budgetId: UUID(), month: YearMonth(year: 2026, month: 12), threshold: 80)],
                              balanceAnchors: [BalanceAnchor(accountId: Fixtures.bank.id, at: now, amount: 5)],
                              rawMails: [RawMail(sender: "a@b.c", subject: "s", body: nil, receivedAt: now, contentHash: "h", result: .ignored)])
    }

    // MARK: DD-BAK-01

    func test_UT097_バックアップを書き出して読み戻すと同じになる() throws {
        let s = sampleSnapshot()
        let data = try BackupCodec.encode(s)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"formatVersion\" : 2"), text)
        XCTAssertTrue(text.contains("\"exportedAt\" : \"2026-12-15T00:00:00Z\""), text)
        XCTAssertEqual(try BackupCodec.decode(data).get(), s)
        // 同じ内容なら同じバイト列（キーの順が決まっている）
        XCTAssertEqual(try BackupCodec.encode(s), data)
    }

    func test_UT098_新しい形式や壊れたファイルは読まない() {
        XCTAssertEqual(BackupCodec.decode(Data(#"{"formatVersion": 3}"#.utf8)).failureValue, .unsupportedVersion(3))
        guard case .corrupted? = BackupCodec.decode(Data("not json".utf8)).failureValue else { return XCTFail() }
        guard case .corrupted? = BackupCodec.decode(Data(#"{"formatVersion": 1}"#.utf8)).failureValue else { return XCTFail() }
    }

    func test_UT099_復元で全データを置き換える() async throws {
        let store = InMemoryLedgerStore()
        var c = ChangeSet()
        c.upsertTransactions = [tx(.cardSpend, 1, at: "2026-01-01")]
        try await store.commit(c)
        let s = sampleSnapshot()
        try await store.replaceAll(s)
        let back = try await store.snapshot(exportedAt: now)
        XCTAssertEqual(back.transactions, s.transactions)
        XCTAssertEqual(back.accounts.count, 2)
        XCTAssertEqual(back.categories.count, s.categories.count)
        XCTAssertEqual(back.rawMails, s.rawMails)
        XCTAssertEqual(back.balanceAnchors, s.balanceAnchors)
    }

    // MARK: DD-BAK-02

    func test_UT100_CSVの書き出し() {
        let s = sampleSnapshot()
        var scheduled = tx(.cardPayment, 52_000, at: "2026-12-26", status: .scheduled, account: Fixtures.bank.id,
                           transfer: Fixtures.oliveCard.id, category: Fixtures.category("cash.cardpayment"), excluded: true)
        scheduled.tagIds = s.tags.map(\.id)
        let data = CSVExporter.export(transactions: [scheduled] + s.transactions, accounts: s.accounts, categories: s.categories,
                                      tags: s.tags, now: now, calendar: .japan)
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        let text = String(decoding: data.dropFirst(3), as: UTF8.self)
        let rows = text.components(separatedBy: "\r\n")
        XCTAssertEqual(rows[0], "日付,金額,種別,状態,口座,振替先,店名,大項目,中項目,タグ,メモ,計算対象外")
        XCTAssertEqual(rows[1], "2026/12/14,1280,カード支出,確定,Olive,,\"店, \"\"テスト\"\"\",食費,コンビニ,,\"1行目\n2行目\",")
        XCTAssertEqual(rows[2], "2026/12/26,52000,カード代金,予定,三井住友銀行,Olive,,現金・カード,カード引き落とし,旅行,,1")
        XCTAssertEqual(rows[3], "")
        XCTAssertEqual(rows.count, 4)
    }

    // MARK: DD-MNT-01

    func test_UT101_初期カテゴリはカテゴリが空のときだけ入れる() async throws {
        let store = InMemoryLedgerStore(categories: [])
        let m = MaintenanceUseCase(store: store, notifier: SilentNotifier(), clock: FixedClock(now: now))
        let first = try await m.seedIfNeeded()
        XCTAssertTrue(first)
        let second = try await m.seedIfNeeded()
        XCTAssertFalse(second)
        let cats = try await store.categories()
        XCTAssertEqual(cats.count, DefaultCategories.all.count)
    }

    func test_UT102_保存期間を過ぎた元メールの本文を消す() async throws {
        let store = InMemoryLedgerStore()
        let old = RawMail(sender: "a", subject: "old", body: "本文", receivedAt: jst("2026-09-15 08:59"), contentHash: "1", result: .success)
        let edge = RawMail(sender: "a", subject: "edge", body: "本文", receivedAt: jst("2026-09-16 09:00"), contentHash: "2", result: .success)
        var c = ChangeSet()
        c.upsertRawMails = [old, edge]
        try await store.commit(c)
        let m = MaintenanceUseCase(store: store, notifier: SilentNotifier(), clock: FixedClock(now: now))
        let zero = try await m.purgeRawBodies(retentionDays: 0)
        XCTAssertEqual(zero, 0)
        let n = try await m.purgeRawBodies(retentionDays: 90)
        XCTAssertEqual(n, 1)
        let o = try await store.rawMail(id: old.id)
        XCTAssertNil(o?.body)
        XCTAssertEqual(o?.contentHash, "1")
        let e = try await store.rawMail(id: edge.id)
        XCTAssertEqual(e?.body, "本文")
    }

    func test_UT134_記録しなかったメールの本文は期間を過ぎても残す() async throws {
        let store = InMemoryLedgerStore()
        let ignored = RawMail(sender: "a", subject: "ignored", body: "本文", receivedAt: jst("2026-01-10 09:00"), contentHash: "i", result: .ignored)
        let failed = RawMail(sender: "a", subject: "failed", body: "本文", receivedAt: jst("2026-01-10 09:00"), contentHash: "f", result: .failed)
        let reread = RawMail(sender: "a", subject: "reread", body: "本文", receivedAt: jst("2026-01-10 09:00"), contentHash: "r",
                             result: .ignored, isResolved: true)
        let success = RawMail(sender: "a", subject: "success", body: "本文", receivedAt: jst("2026-01-10 09:00"), contentHash: "s", result: .success)
        var c = ChangeSet()
        c.upsertRawMails = [ignored, failed, reread, success]
        try await store.commit(c)
        let m = MaintenanceUseCase(store: store, notifier: SilentNotifier(), clock: FixedClock(now: now))
        let n = try await m.purgeRawBodies(retentionDays: 30)
        XCTAssertEqual(n, 2)
        let i = try await store.rawMail(id: ignored.id)
        XCTAssertEqual(i?.body, "本文")
        let f = try await store.rawMail(id: failed.id)
        XCTAssertEqual(f?.body, "本文")
        let r = try await store.rawMail(id: reread.id)
        XCTAssertNil(r?.body)
        let s = try await store.rawMail(id: success.id)
        XCTAssertNil(s?.body)
        // 2 回目は消すものがない
        let again = try await m.purgeRawBodies(retentionDays: 30)
        XCTAssertEqual(again, 0)
    }

    func test_UT103_書き出しのリマインダー() async {
        let notifier = RecordingNotifier()
        let m = MaintenanceUseCase(store: InMemoryLedgerStore(), notifier: notifier, clock: FixedClock(now: now))
        var settings = CoreSettings()
        let a = await m.rescheduleBackupReminder(settings: settings, lastExportAt: jst("2026-12-01 09:00"), firstLaunchAt: jst("2026-01-01"))
        XCTAssertEqual(a, jst("2026-12-31 09:00"))
        let b = await m.rescheduleBackupReminder(settings: settings, lastExportAt: nil, firstLaunchAt: jst("2026-01-01"))
        XCTAssertEqual(b, now.addingTimeInterval(3600))
        settings.backupReminderEnabled = false
        let c = await m.rescheduleBackupReminder(settings: settings, lastExportAt: nil, firstLaunchAt: now)
        XCTAssertNil(c)
        let reminders = await notifier.reminders
        XCTAssertEqual(reminders, [jst("2026-12-31 09:00"), now.addingTimeInterval(3600), nil])
    }

    // MARK: DD-DOM-03 / DD-DOM-08

    func test_UT104_初期カテゴリのIDは毎回同じ() {
        XCTAssertEqual(DefaultCategories.id(forKey: "food"), UUID.deterministic(from: "kakeibo.category.food"))
        XCTAssertEqual(DefaultCategories.id(forKey: "food"), DefaultCategories.id(forKey: "food"))
        XCTAssertNotEqual(DefaultCategories.id(forKey: "food"), DefaultCategories.id(forKey: "food.cafe"))
        let all = DefaultCategories.all
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertEqual(all.category(key: "food.cafe")?.parentId, all.category(key: "food")?.id)
        XCTAssertEqual(all.pathName(of: Fixtures.category("food.cafe")), "食費/カフェ")
        XCTAssertEqual(all.pathName(of: nil), "未分類")
        XCTAssertEqual(all.major(of: Fixtures.category("food.cafe"))?.key, "food")
        XCTAssertEqual(all.filter { $0.kind == .income && $0.parentId == nil }.count, 1)
        XCTAssertEqual(DefaultCategories.id(forKey: "food").uuidString.dropFirst(14).first, "5")
    }

    func test_UT105_取込の受信日時は秒未満を切り捨てる() {
        let m = MailInput(body: "", subject: "", sender: "", receivedAt: Date(timeIntervalSince1970: 100.9))
        XCTAssertEqual(m.receivedAt, Date(timeIntervalSince1970: 100))
    }
}

extension Result {
    var failureValue: Failure? {
        if case .failure(let e) = self { return e }
        return nil
    }
}
