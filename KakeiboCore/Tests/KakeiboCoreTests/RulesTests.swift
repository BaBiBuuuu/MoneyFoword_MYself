import XCTest
@testable import KakeiboCore

/// DD-CLS-01〜02、DD-FIX-01、DD-BAK-01（店名のルールと毎月の支払い）
final class RulesTests: XCTestCase {
    let now = jst("2026-12-15 09:00")
    let cafe = Fixtures.category("food.cafe")
    let store24 = Fixtures.category("food.convenience")
    let books = Fixtures.category("hobby.books")
    let uncategorized = Fixtures.category("uncategorized")

    func rule(_ pattern: String, _ match: MerchantMatchKind, _ category: UUID, at: String = "2026-12-01") -> MerchantRule {
        MerchantRule(pattern: pattern, match: match, categoryId: category, updatedAt: jst(at))
    }

    func mail(_ merchant: String, amount: String = "500", at: String) -> MailInput {
        Fixtures.mail(body: "Olive/クレジットについてカードの利用内容をお知らせします。\nご利用日時:2026/12/14 10:30\n\(merchant) \(amount)円",
                      at: jst(at))
    }

    // MARK: DD-CLS-01

    func test_UT138_店名のルールの選び方() {
        let rules = [rule("テスト", .contains, cafe), rule("テスト商店", .prefix, store24), rule("テスト商店 駅前店", .exact, books)]
        func pick(_ m: String, _ r: [MerchantRule]) -> UUID? { MerchantClassifier.match(merchant: m, rules: r)?.categoryId }
        XCTAssertEqual(pick("テスト商店 駅前店", rules), books)
        XCTAssertEqual(pick("テスト商店 本店", rules), store24)
        XCTAssertEqual(pick("新テスト堂", rules), cafe)
        XCTAssertNil(pick("別の店", rules))
        XCTAssertNil(pick("", rules))
        // 全角・半角、大文字・小文字、空白を区別しない
        XCTAssertEqual(pick("ＴＥＳＴ　ｍａｒｔ", [rule("Test Mart", .exact, cafe)]), cafe)
        // 同じ一致のしかたなら長いもの、長さも同じなら新しいもの
        XCTAssertEqual(pick("テスト商店", [rule("テスト", .contains, cafe), rule("テスト商店", .contains, books)]), books)
        XCTAssertEqual(pick("店A", [rule("店A", .exact, cafe, at: "2026-12-02"), rule("店A", .exact, books, at: "2026-12-01")]), cafe)
        // 空のルールは何にも合わない
        XCTAssertNil(pick("店A", [rule(" ", .contains, cafe)]))
    }

    func test_UT139_支出に収入のカテゴリは付けずカード代金と振替には使わない() {
        let salary = Fixtures.category("income.salary")
        let rules = [rule("店A", .exact, salary)]
        func id(_ t: TransactionType) -> UUID? {
            MerchantClassifier.categoryId(merchant: "店A", type: t, rules: rules, categories: Fixtures.categories)
        }
        XCTAssertNil(id(.cardSpend))
        XCTAssertEqual(id(.deposit), salary)
        XCTAssertNil(id(.cardPayment))
        XCTAssertNil(id(.transfer))
    }

    // MARK: DD-CLS-02

    func test_UT140_カテゴリを変えると次の同じお店から同じカテゴリがつく() async throws {
        let store = InMemoryLedgerStore()
        let clock = FixedClock(now: now)
        let uc = ImportUseCase(store: store, notifier: SilentNotifier(), clock: clock, catalog: Fixtures.catalog)
        let updater = TransactionUpdater(store: store, clock: clock)
        guard case .recorded(let first, _, _) = await uc.execute(mail("TEST MART", at: "2026-12-14 10:31")) else { return XCTFail() }
        var t = try await store.transaction(id: first)
        XCTAssertEqual(t?.categoryId, uncategorized)

        // 通知の「カテゴリ変更」
        try await updater.setCategory(transactionId: first, categoryId: cafe)
        guard case .recorded(let second, _, _) = await uc.execute(mail("ＴＥＳＴ ＭＡＲＴ", at: "2026-12-14 11:31")) else { return XCTFail() }
        t = try await store.transaction(id: second)
        XCTAssertEqual(t?.categoryId, cafe)

        // 編集画面で直すと、同じルールが書き換わる（増えない）
        var draft = TransactionDraft(try XCTUnwrap(t))
        draft.categoryId = store24
        try await updater.save(draft)
        let rules = try await store.merchantRules()
        XCTAssertEqual(rules.map(\.categoryId), [store24])
        guard case .recorded(let third, _, _) = await uc.execute(mail("TEST MART", at: "2026-12-14 12:31")) else { return XCTFail() }
        t = try await store.transaction(id: third)
        XCTAssertEqual(t?.categoryId, store24)
        // 前の取引は変えない
        t = try await store.transaction(id: first)
        XCTAssertEqual(t?.categoryId, cafe)
        // 別のお店には付けない
        guard case .recorded(let other, _, _) = await uc.execute(mail("OTHER SHOP", at: "2026-12-14 13:31")) else { return XCTFail() }
        t = try await store.transaction(id: other)
        XCTAssertEqual(t?.categoryId, uncategorized)
    }

    func test_UT141_学習しない場合() {
        let raw = UUID()
        func before(_ merchant: String, rawMail: UUID?, category: UUID? = nil) -> Transaction {
            Transaction(occurredAt: now, amount: 1, type: .cardSpend, merchant: merchant,
                        categoryId: category ?? uncategorized, rawMailId: rawMail)
        }
        func learn(_ t: Transaction, _ category: UUID?, type: TransactionType = .cardSpend, rules: [MerchantRule] = []) -> MerchantRule? {
            MerchantRuleLearner.learn(before: t, type: type, categoryId: category, rules: rules, categories: Fixtures.categories,
                                      genericMerchants: ["JRE CARD(速報)", "出金"], now: now, makeId: { UUID() })
        }
        XCTAssertNotNil(learn(before("店A", rawMail: raw), cafe))
        XCTAssertNil(learn(before("店A", rawMail: nil), cafe), "手入力")
        XCTAssertNil(learn(before("", rawMail: raw), cafe), "店名なし")
        XCTAssertNil(learn(before("ＪＲＥ ＣＡＲＤ（速報）", rawMail: raw), cafe), "店名の代わりの決まり文句")
        XCTAssertNil(learn(before("店A", rawMail: raw, category: cafe), uncategorized), "未分類への変更")
        XCTAssertNil(learn(before("店A", rawMail: raw, category: cafe), cafe), "変えていない")
        XCTAssertNil(learn(before("店A", rawMail: raw), cafe, type: .transfer), "振替")
        XCTAssertNil(learn(before("店A 本店", rawMail: raw), cafe, rules: [rule("店A", .contains, cafe)]), "今のルールで足りる")
    }

    func test_UT142_確報の店名でカテゴリがつき_ユーザーが付けたカテゴリは変えない() async throws {
        for userPick in [nil, books] as [UUID?] {
            let store = InMemoryLedgerStore()
            let clock = FixedClock(now: now)
            let uc = ImportUseCase(store: store, notifier: SilentNotifier(), clock: clock, catalog: Fixtures.catalog)
            let updater = TransactionUpdater(store: store, clock: clock, genericMerchants: ["JRE CARD(速報)"])
            try await updater.saveMerchantRule(rule("アトレ", .contains, cafe))
            guard case .recorded(let id, _, _) = await uc.execute(Fixtures.sample("jre-card-sokuho")) else { return XCTFail() }
            if let userPick { try await updater.setCategory(transactionId: id, categoryId: userPick) }
            guard case .reconciled = await uc.execute(Fixtures.sample("jre-card-kakuho")) else { return XCTFail() }
            let t = try await store.transaction(id: id)
            XCTAssertEqual(t?.categoryId, userPick ?? cafe)
            let rules = try await store.merchantRules()
            XCTAssertEqual(rules.count, 1, "速報の決まり文句は覚えない")
        }
    }

    func test_UT143_ルールの保存は同じ店名を置き換え_空の名前は断る() async throws {
        let store = InMemoryLedgerStore()
        let updater = TransactionUpdater(store: store, clock: FixedClock(now: now))
        try await updater.saveMerchantRule(rule("店A", .contains, cafe))
        try await updater.saveMerchantRule(rule("店Ａ", .contains, books))
        var rules = try await store.merchantRules()
        XCTAssertEqual(rules.map(\.categoryId), [books])
        do {
            try await updater.saveMerchantRule(rule("　", .contains, cafe))
            XCTFail()
        } catch { XCTAssertEqual(error as? UpdateError, .invalid("お店の名前を入れてください")) }
        try await updater.deleteMerchantRule(id: rules[0].id)
        rules = try await store.merchantRules()
        XCTAssertTrue(rules.isEmpty)
    }

    // MARK: DD-FIX-01

    func cost(day: Int, account: UUID? = nil, start: YearMonth, through: YearMonth? = nil) -> FixedCost {
        FixedCost(id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!, name: "家賃", amount: 60_000, day: day,
                  accountId: account, categoryId: Fixtures.category("housing.rent"), startMonth: start, recordedThrough: through)
    }

    func ym(_ y: Int, _ m: Int) -> YearMonth { YearMonth(year: y, month: m) }

    func test_UT144_支払日が来た月だけを記録し_開かなかった月もまとめて作る() {
        let accounts = [Fixtures.bank, Fixtures.oliveCard]
        func due(_ c: FixedCost, _ at: String) -> (transactions: [Transaction], updated: FixedCost) {
            FixedCostScheduler.due(c, accounts: accounts, now: jst(at), calendar: .japan)
        }
        let c = cost(day: 27, account: Fixtures.bank.id, start: ym(2026, 12))
        XCTAssertTrue(due(c, "2026-12-26 23:59").transactions.isEmpty)
        let r = due(c, "2026-12-27 00:00")
        XCTAssertEqual(r.transactions.map(\.occurredAt), [jst("2026-12-27")])
        XCTAssertEqual(r.transactions[0].type, .otherDebit)
        XCTAssertEqual(r.transactions[0].status, .confirmed)
        XCTAssertEqual(r.transactions[0].amount, 60_000)
        XCTAssertEqual(r.transactions[0].merchant, "家賃")
        XCTAssertEqual(r.updated.recordedThrough, ym(2026, 12))
        XCTAssertEqual(r.updated.nextMonth, ym(2027, 1))
        XCTAssertTrue(due(r.updated, "2026-12-31 12:00").transactions.isEmpty)
        // 3 か月開かなかった
        XCTAssertEqual(due(r.updated, "2027-03-28 09:00").transactions.map(\.occurredAt),
                       [jst("2027-01-27"), jst("2027-02-27"), jst("2027-03-27")])
        // 月末。31 日がない月は最後の日
        XCTAssertEqual(due(cost(day: 31, start: ym(2027, 1)), "2027-04-30 09:00").transactions.map(\.occurredAt),
                       [jst("2027-01-31"), jst("2027-02-28"), jst("2027-03-31"), jst("2027-04-30")])
        // 来月から
        XCTAssertTrue(due(cost(day: 1, start: ym(2027, 1)), "2026-12-31 12:00").transactions.isEmpty)
        // 口座の種類で種別が決まる
        XCTAssertEqual(FixedCostScheduler.type(for: cost(day: 1, account: Fixtures.oliveCard.id, start: ym(2027, 1)), accounts: accounts), .cardSpend)
        XCTAssertEqual(FixedCostScheduler.type(for: cost(day: 1, start: ym(2027, 1)), accounts: accounts), .withdrawal)
    }

    func test_UT145_何度動いても1件で_消した取引は作り直さない() async throws {
        let store = InMemoryLedgerStore(accounts: [Fixtures.bank])
        let clock = FixedClock(now: jst("2026-12-28 09:00"))
        let updater = TransactionUpdater(store: store, clock: clock)
        let m = MaintenanceUseCase(store: store, notifier: SilentNotifier(), clock: clock)
        try await updater.saveFixedCost(cost(day: 27, account: Fixtures.bank.id, start: ym(2026, 12)))
        let n = try await m.recordFixedCosts()
        XCTAssertEqual(n, 1)
        let again = try await m.recordFixedCosts()
        XCTAssertEqual(again, 0)
        var txs = try await store.transactions(.all)
        XCTAssertEqual(txs.count, 1)

        // 家計簿の支出に入り、口座の残高から引かれる
        let s = LedgerCalculator.monthSummary(month: ym(2026, 12), transactions: txs, categories: Fixtures.categories,
                                              now: clock.now, calendar: .japan)
        XCTAssertEqual(s.expense, 60_000)
        let anchor = BalanceAnchor(accountId: Fixtures.bank.id, at: jst("2026-12-01"), amount: 100_000)
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: Fixtures.bank.id, anchor: anchor, transactions: txs, now: clock.now), 40_000)

        // 消した月は作り直さない。古い内容で保存しても、記録済みの月は戻らない
        try await updater.delete(transactionId: txs[0].id)
        var edited = cost(day: 27, account: Fixtures.bank.id, start: ym(2026, 12))
        edited.amount = 65_000
        try await updater.saveFixedCost(edited)
        let after = try await m.recordFixedCosts()
        XCTAssertEqual(after, 0)
        // 保存に失敗したら、次にもう一度作る
        let jan = MaintenanceUseCase(store: store, notifier: SilentNotifier(), clock: FixedClock(now: jst("2027-01-27 09:00")))
        await store.setFailNextCommit(true)
        do { _ = try await jan.recordFixedCosts(); XCTFail() } catch {}
        let retry = try await jan.recordFixedCosts()
        XCTAssertEqual(retry, 1)
        txs = try await store.transactions(.all)
        XCTAssertEqual(txs.map(\.amount), [65_000])

        for bad in [FixedCost(name: " ", amount: 1, day: 1, startMonth: ym(2027, 1)),
                    FixedCost(name: "a", amount: 0, day: 1, startMonth: ym(2027, 1)),
                    FixedCost(name: "a", amount: 1, day: 32, startMonth: ym(2027, 1))] {
            do { try await updater.saveFixedCost(bad); XCTFail() } catch { XCTAssertTrue(error is UpdateError) }
        }
        // やめても記録は残る
        try await updater.deleteFixedCost(id: edited.id)
        let costs = try await store.fixedCosts()
        XCTAssertTrue(costs.isEmpty)
        txs = try await store.transactions(.all)
        XCTAssertEqual(txs.count, 1)
    }

    // MARK: DD-BAK-01、DD-MNT-01、DD-UPD-04

    func test_UT146_バックアップに入り_版1のファイルは空として読む() throws {
        let s = BackupSnapshot(exportedAt: now, merchantRules: [rule("店A", .exact, cafe)],
                               fixedCosts: [cost(day: 27, start: ym(2027, 1), through: ym(2027, 2))])
        let data = try BackupCodec.encode(s)
        XCTAssertEqual(try BackupCodec.decode(data).get(), s)
        let old = #"{"formatVersion":1,"exportedAt":"2026-12-15T00:00:00Z","accounts":[],"categories":[],"tags":[],"transactions":[],"budgets":[],"budgetAlertLogs":[],"balanceAnchors":[],"rawMails":[]}"#
        XCTAssertEqual(try BackupCodec.decode(Data(old.utf8)).get(), BackupSnapshot(exportedAt: jst("2026-12-15 09:00")))
    }

    func test_UT147_取引を消しても設定は残り_口座をまとめると支払いの口座も移る() async throws {
        let store = InMemoryLedgerStore(accounts: [Fixtures.bank, Fixtures.otherBank])
        let clock = FixedClock(now: jst("2026-12-28 09:00"))
        let updater = TransactionUpdater(store: store, clock: clock)
        let m = MaintenanceUseCase(store: store, notifier: SilentNotifier(), clock: clock)
        try await updater.saveMerchantRule(rule("店A", .exact, cafe))
        try await updater.saveFixedCost(cost(day: 27, account: Fixtures.otherBank.id, start: ym(2026, 12)))
        _ = try await m.recordFixedCosts()
        try await updater.mergeAccount(sourceId: Fixtures.otherBank.id, into: Fixtures.bank.id)
        var costs = try await store.fixedCosts()
        XCTAssertEqual(costs.map(\.accountId), [Fixtures.bank.id])

        try await m.reset(.transactions)
        // 消した月の分は作り直さない
        let n = try await m.recordFixedCosts()
        XCTAssertEqual(n, 0)
        costs = try await store.fixedCosts()
        XCTAssertEqual(costs.count, 1)
        var rules = try await store.merchantRules()
        XCTAssertEqual(rules.count, 1)
        try await m.reset(.everything)
        costs = try await store.fixedCosts()
        rules = try await store.merchantRules()
        XCTAssertTrue(costs.isEmpty && rules.isEmpty)
    }
}
