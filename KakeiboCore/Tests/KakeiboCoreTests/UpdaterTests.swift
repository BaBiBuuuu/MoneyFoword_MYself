import XCTest
@testable import KakeiboCore

/// DD-UPD-01〜02、DD-NTC-01、DD-FMT-01
final class UpdaterTests: XCTestCase {
    let now = jst("2026-12-15 09:00")
    var store: InMemoryLedgerStore!
    var updater: TransactionUpdater!

    override func setUp() {
        store = InMemoryLedgerStore(accounts: [Fixtures.oliveCard, Fixtures.jreCard, Fixtures.bank, Fixtures.otherBank])
        updater = TransactionUpdater(store: store, clock: FixedClock(now: now))
    }

    func put(_ t: Transaction) async throws {
        var c = ChangeSet()
        c.upsertTransactions = [t]
        try await store.commit(c)
    }

    // MARK: DD-UPD-02 テキスト入力の分解

    func test_UT079_金額と店名とタグとメモを分ける() {
        XCTAssertEqual(NoteInputParser.parse("1200 スタバ #カフェ 打合せ", needsAmount: true, needsMerchant: true),
                       NoteInput(amount: 1200, merchant: "スタバ", tags: ["カフェ"], memo: "打合せ"))
        XCTAssertEqual(NoteInputParser.parse("１，５００円 給与", needsAmount: true, needsMerchant: false),
                       NoteInput(amount: 1500, merchant: nil, tags: [], memo: "給与"))
    }

    func test_UT080_複数行なら1行目全体を店名にする() {
        XCTAssertEqual(NoteInputParser.parse("セブン イレブン #コンビニ\nおにぎり\nお茶", needsAmount: false, needsMerchant: true),
                       NoteInput(amount: nil, merchant: "セブン イレブン", tags: ["コンビニ"], memo: "おにぎり\nお茶"))
    }

    func test_UT081_要入力でない項目は取り出さない() {
        XCTAssertEqual(NoteInputParser.parse("1200 ランチ ＃外食 #外食", needsAmount: false, needsMerchant: false),
                       NoteInput(amount: nil, merchant: nil, tags: ["外食"], memo: "1200 ランチ"))
        XCTAssertEqual(NoteInputParser.parse("  ", needsAmount: true, needsMerchant: true), NoteInput())
        XCTAssertEqual(NoteInputParser.parse("# ランチ", needsAmount: true, needsMerchant: true),
                       NoteInput(amount: nil, merchant: "ランチ", tags: [], memo: nil))
    }

    // MARK: DD-UPD-01 更新

    func test_UT082_通知の入力で金額と店名とタグを反映する() async throws {
        let t = tx(.deposit, 0, at: "2026-12-14 10:21", account: Fixtures.bank.id)
        var d = t
        d.amountNeedsInput = true
        d.memo = "既存"
        try await put(d)
        let r = try await updater.applyNoteInput(transactionId: t.id, text: "250,000 #給与 12月分")
        XCTAssertEqual(r.amount, 250_000)
        XCTAssertFalse(r.amountNeedsInput)
        XCTAssertEqual(r.memo, "既存\n12月分")
        XCTAssertEqual(r.updatedAt, now)
        let tags = try await store.tags()
        XCTAssertEqual(tags.map(\.name), ["給与"])
        XCTAssertEqual(r.tagIds, [tags[0].id])
        // 同じタグ名は作り直さない
        let r2 = try await updater.applyNoteInput(transactionId: t.id, text: "#給与")
        XCTAssertEqual(r2.tagIds.count, 1)
        let tagsAfter = try await store.tags()
        XCTAssertEqual(tagsAfter.count, 1)
    }

    func test_UT083_店名要入力のカード支出に店名を入れる() async throws {
        var t = tx(.cardSpend, 3_300, at: "2026-12-14 13:58", account: Fixtures.oliveCard.id)
        t.merchantNeedsInput = true
        try await put(t)
        let r = try await updater.applyNoteInput(transactionId: t.id, text: "書店 #本 雑誌")
        XCTAssertEqual(r.merchant, "書店")
        XCTAssertFalse(r.merchantNeedsInput)
        XCTAssertEqual(r.memo, "雑誌")
        XCTAssertEqual(r.amount, 3_300)   // 金額は要入力でないので変えない
    }

    func test_UT084_存在しない取引はエラー() async {
        do {
            try await updater.applyNoteInput(transactionId: UUID(), text: "x")
            XCTFail()
        } catch {
            XCTAssertEqual(error as? UpdateError, .notFound)
        }
    }

    func test_UT085_カテゴリの変更() async throws {
        let t = tx(.cardSpend, 100, at: "2026-12-14")
        try await put(t)
        try await updater.setCategory(transactionId: t.id, categoryId: Fixtures.category("food.cafe"))
        let r = try await store.transaction(id: t.id)
        XCTAssertEqual(r?.categoryId, Fixtures.category("food.cafe"))
    }

    func test_UT086_手入力の反映日時() {
        XCTAssertEqual(updater.manualEffectiveAt(for: jst("2026-12-15 00:00")), now)
        XCTAssertEqual(updater.manualEffectiveAt(for: jst("2026-12-10 08:00")), jst("2026-12-10 12:00"))
    }

    func test_UT087_手入力で取引を追加し編集する() async throws {
        let draft = TransactionDraft(date: jst("2026-12-10 08:00"), amount: 800, type: .withdrawal,
                                     accountId: Fixtures.bank.id, merchant: "ATM", categoryId: Fixtures.category("cash.atm"))
        let t = try await updater.save(draft)
        XCTAssertEqual(t.status, .confirmed)
        XCTAssertEqual(t.effectiveAt, jst("2026-12-10 12:00"))
        XCTAssertEqual(t.createdAt, now)
        XCTAssertFalse(t.merchantNeedsInput)
        var edit = TransactionDraft(t)
        edit.amount = 900
        edit.memo = "メモ"
        let e = try await updater.save(edit)
        XCTAssertEqual(e.id, t.id)
        XCTAssertEqual(e.amount, 900)
        XCTAssertEqual(e.effectiveAt, jst("2026-12-10 12:00"))   // 日付を変えなければ反映日時はそのまま
        edit.date = jst("2026-12-15 07:00")
        let moved = try await updater.save(edit)
        XCTAssertEqual(moved.effectiveAt, now)
        let all = try await store.transactions(.all)
        XCTAssertEqual(all.count, 1)
    }

    func test_UT088_振替は両方の口座が必要() async {
        do {
            _ = try await updater.save(TransactionDraft(date: now, amount: 1, type: .transfer, accountId: Fixtures.bank.id))
            XCTFail()
        } catch {
            guard case .invalid? = error as? UpdateError else { return XCTFail("\(error)") }
        }
    }

    func test_UT089_削除すると取込ログとの結び付きを外す() async throws {
        var t = tx(.cardSpend, 100, at: "2026-12-14")
        let raw = RawMail(sender: "a@b.c", subject: "s", body: "b", receivedAt: now, contentHash: "h", result: .success,
                          transactionId: t.id)
        t.rawMailId = raw.id
        var c = ChangeSet()
        c.upsertTransactions = [t]
        c.upsertRawMails = [raw]
        try await store.commit(c)
        try await updater.delete(transactionId: t.id)
        let gone = try await store.transaction(id: t.id)
        XCTAssertNil(gone)
        let r = try await store.rawMail(id: raw.id)
        XCTAssertNil(r?.transactionId)
        // 同じメールは重複として扱われ続ける
        let exists = try await store.rawMailExists(contentHash: "h")
        XCTAssertTrue(exists)
    }

    func test_UT090_入金と出金を振替にする() async throws {
        let dep = tx(.deposit, 10_000, at: "2026-12-14", account: Fixtures.bank.id)
        let wd = tx(.withdrawal, 5_000, at: "2026-12-14", account: Fixtures.bank.id)
        let spend = tx(.cardSpend, 1, at: "2026-12-14", account: Fixtures.oliveCard.id)
        try await put(dep); try await put(wd); try await put(spend)
        try await updater.convertToTransfer(transactionId: dep.id, counterAccountId: Fixtures.otherBank.id)
        try await updater.convertToTransfer(transactionId: wd.id, counterAccountId: Fixtures.otherBank.id)
        let d = try await store.transaction(id: dep.id)
        XCTAssertEqual(d?.type, .transfer)
        XCTAssertEqual(d?.accountId, Fixtures.otherBank.id)
        XCTAssertEqual(d?.transferAccountId, Fixtures.bank.id)
        let w = try await store.transaction(id: wd.id)
        XCTAssertEqual(w?.accountId, Fixtures.bank.id)
        XCTAssertEqual(w?.transferAccountId, Fixtures.otherBank.id)
        do {
            try await updater.convertToTransfer(transactionId: spend.id, counterAccountId: Fixtures.bank.id)
            XCTFail()
        } catch {}
    }

    func test_UT091_その他の引落をカード代金にして内容名を学習する() async throws {
        let t = tx(.otherDebit, 4_000, at: "2026-12-26", status: .scheduled, account: Fixtures.bank.id, label: "ﾋﾞﾕｰｶｰﾄﾞ")
        try await put(t)
        try await updater.reclassifyDebit(transactionId: t.id, asCardPaymentOf: Fixtures.jreCard.id)
        let r = try await store.transaction(id: t.id)
        XCTAssertEqual(r?.type, .cardPayment)
        XCTAssertEqual(r?.transferAccountId, Fixtures.jreCard.id)
        XCTAssertEqual(r?.categoryId, Fixtures.category("cash.cardpayment"))
        // "ﾋﾞﾕｰｶｰﾄﾞ" は正規化すると既存の "ビユーカード" と同じなので学習しない
        var card = try await store.accounts().first { $0.id == Fixtures.jreCard.id }
        XCTAssertEqual(card?.debitLabels, ["ビユーカード"])
        // 新しい内容名は学習する
        let t2 = tx(.otherDebit, 1, at: "2026-12-27", status: .scheduled, account: Fixtures.bank.id, label: "JRｶｰﾄﾞ")
        try await put(t2)
        try await updater.reclassifyDebit(transactionId: t2.id, asCardPaymentOf: Fixtures.jreCard.id)
        card = try await store.accounts().first { $0.id == Fixtures.jreCard.id }
        XCTAssertEqual(card?.debitLabels, ["ビユーカード", "JRカード"])
        // 戻す
        try await updater.reclassifyDebitAsOther(transactionId: t2.id)
        let back = try await store.transaction(id: t2.id)
        XCTAssertEqual(back?.type, .otherDebit)
        XCTAssertNil(back?.transferAccountId)
        card = try await store.accounts().first { $0.id == Fixtures.jreCard.id }
        XCTAssertEqual(card?.debitLabels.count, 2)
    }

    func test_UT092_残高の基準点を追加する() async throws {
        let a = try await updater.addAnchor(accountId: Fixtures.bank.id, amount: 123_456)
        XCTAssertEqual(a.at, now)
        let latest = try await store.latestAnchor(accountId: Fixtures.bank.id)
        XCTAssertEqual(latest, a)
    }

    func test_UT093_未解析のメールから取引を作るか破棄する() async throws {
        let raw = RawMail(sender: "a@b.c", subject: "s", body: "b", receivedAt: now, contentHash: "h1", result: .failed)
        let raw2 = RawMail(sender: "a@b.c", subject: "s2", body: "b", receivedAt: now, contentHash: "h2", result: .failed)
        var c = ChangeSet()
        c.upsertRawMails = [raw, raw2]
        try await store.commit(c)
        var inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.count, 2)
        let t = try await updater.createFromRawMail(rawMailId: raw.id, draft: TransactionDraft(
            date: now, amount: 500, type: .cardSpend, accountId: Fixtures.oliveCard.id, merchant: "店"))
        XCTAssertEqual(t.rawMailId, raw.id)
        let commits = await store.commitCount
        XCTAssertEqual(commits, 2)   // 取引と取込ログを 1 回で保存する
        let linked = try await store.rawMail(id: raw.id)
        XCTAssertEqual(linked?.transactionId, t.id)
        try await updater.discardRawMail(rawMailId: raw2.id)
        inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertTrue(inbox.isEmpty)
        let logs = try await store.rawMails(inboxOnly: false)
        XCTAssertEqual(logs.count, 2)
    }

    func test_UT094_タグと予算と口座の保存() async throws {
        let a = try await updater.addTag(name: "旅行")
        let b = try await updater.addTag(name: " 旅行 ")
        XCTAssertEqual(a.id, b.id)
        let budget = Budget(amount: 10_000)
        try await updater.saveBudget(budget)
        var budgets = try await store.budgets()
        XCTAssertEqual(budgets, [budget])
        try await updater.deleteBudget(id: budget.id)
        budgets = try await store.budgets()
        XCTAssertTrue(budgets.isEmpty)
        var acc = Fixtures.bank
        acc.name = "メイン口座"
        try await updater.saveAccount(acc)
        let saved = try await store.accounts().first { $0.id == acc.id }
        XCTAssertEqual(saved?.name, "メイン口座")
    }

    func test_UT133_メールで自動で作られたカードを手で作ったカードにまとめる() async throws {
        // 手で作った Olive（締め日・引落口座あり）と、メールで自動で作られた Olive/クレジット
        var mine = Account(name: "Olive", kind: .card, debitAccountId: Fixtures.bank.id,
                           billing: CardBilling(closingDay: 31, paymentMonthOffset: 1, paymentDay: 26), sortOrder: 9)
        mine.debitLabels = ["ミツイスミトモカード"]
        let auto = Account(name: "Olive/クレジット", kind: .card, issuerKey: "smbc-card", mailAliases: ["Olive/クレジット"],
                           debitLabels: ["ミツイスミトモカード", "SMBC"], billing: CardBilling(closingDay: 15, paymentMonthOffset: 1, paymentDay: 10),
                           sortOrder: 10)
        var c = ChangeSet()
        c.upsertAccounts = [mine, auto]
        try await store.commit(c)
        let spend = tx(.cardSpend, 500, at: "2026-12-16 11:50", account: auto.id)
        let pay = tx(.cardPayment, 3_000, at: "2026-12-26", account: Fixtures.bank.id, transfer: auto.id)
        let other = tx(.cardSpend, 100, at: "2026-12-16 12:00", account: Fixtures.jreCard.id)
        for t in [spend, pay, other] { try await put(t) }

        try await updater.mergeAccount(sourceId: auto.id, into: mine.id)
        let accounts = try await store.accounts()
        let merged = try XCTUnwrap(accounts.first { $0.id == mine.id })
        XCTAssertEqual(merged.issuerKey, "smbc-card")
        XCTAssertEqual(merged.mailAliases, ["Olive/クレジット"])
        XCTAssertEqual(merged.debitLabels, ["ミツイスミトモカード", "SMBC"])
        XCTAssertEqual(merged.billing, mine.billing)
        XCTAssertEqual(merged.debitAccountId, Fixtures.bank.id)
        let old = try XCTUnwrap(accounts.first { $0.id == auto.id })
        XCTAssertTrue(old.isArchived)
        XCTAssertTrue(old.mailAliases.isEmpty)
        let txs = try await store.transactions(.all)
        XCTAssertEqual(txs.first { $0.id == spend.id }?.accountId, mine.id)
        XCTAssertEqual(txs.first { $0.id == pay.id }?.transferAccountId, mine.id)
        XCTAssertEqual(txs.first { $0.id == pay.id }?.accountId, Fixtures.bank.id)
        XCTAssertEqual(txs.first { $0.id == other.id }?.accountId, Fixtures.jreCard.id)
        // 次のメールはまとめ先に入る
        let issuer = try XCTUnwrap(Fixtures.catalog.issuers.first { $0.key == "smbc-card" })
        let resolved = AccountResolver.resolve(issuer: issuer, cardName: "Olive/クレジット",
                                               accounts: accounts.filter { $0.id != Fixtures.oliveCard.id }, makeId: { UUID() })
        XCTAssertEqual(resolved.account.id, mine.id)
        XCTAssertNil(resolved.changed)
        // 種類が違う口座、同じ口座にはまとめない
        do { try await updater.mergeAccount(sourceId: mine.id, into: Fixtures.bank.id); XCTFail() } catch {}
        do { try await updater.mergeAccount(sourceId: mine.id, into: mine.id); XCTFail() } catch {}
    }

    func test_UT107_タグの名前を変え_消すと取引からも外れる() async throws {
        let a = try await updater.addTag(name: "旅行")
        let b = try await updater.addTag(name: "出張")
        var t = tx(.cardSpend, 100, at: "2026-12-14")
        t.tagIds = [a.id, b.id]
        try await put(t)
        try await updater.renameTag(id: a.id, name: "家族旅行")
        var tags = try await store.tags()
        XCTAssertEqual(Set(tags.map(\.name)), ["家族旅行", "出張"])
        do {
            try await updater.renameTag(id: a.id, name: " 出張 ")
            XCTFail("同じ名前は付けられない")
        } catch {
            XCTAssertEqual(error as? UpdateError, .invalid("同じ名前のタグがあります"))
        }
        try await updater.deleteTag(id: b.id)
        tags = try await store.tags()
        XCTAssertEqual(tags.map(\.id), [a.id])
        let r = try await store.transaction(id: t.id)
        XCTAssertEqual(r?.tagIds, [a.id])
    }

    // MARK: DD-NTC-01 / DD-FMT-01

    func test_UT095_金額の表示() {
        XCTAssertEqual(YenFormatter.format(0), "0円")
        XCTAssertEqual(YenFormatter.format(999), "999円")
        XCTAssertEqual(YenFormatter.format(1_000), "1,000円")
        XCTAssertEqual(YenFormatter.format(1_234_567), "1,234,567円")
        XCTAssertEqual(YenFormatter.format(-52_000), "-52,000円")
    }

    func test_UT096_通知の文言() {
        var t = tx(.cardSpend, 1_280, at: "2026-12-14", category: Fixtures.category("food.convenience"))
        t.merchant = "セブン"
        let cats = Fixtures.categories
        XCTAssertEqual(NoticeFormatter.recorded(t, accountName: "Olive", categories: cats, showAmount: true).body,
                       "1,280円 セブン → 食費/コンビニ")
        t.merchant = ""
        t.merchantNeedsInput = true
        let n = NoticeFormatter.recorded(t, accountName: "Olive", categories: cats, showAmount: true)
        XCTAssertEqual(n.body, "1,280円 （店名を入力） → 食費/コンビニ")
        XCTAssertTrue(n.needsInput)
        XCTAssertEqual(n.title, "Olive")
        let raw = RawMail(sender: "a", subject: "件名", body: nil, receivedAt: now, contentHash: "", result: .failed)
        XCTAssertEqual(NoticeFormatter.unparsed(raw), UnparsedNotice(rawMailId: raw.id, title: "未解析のメールがあります", body: "件名"))
        let food = Budget(categoryId: Fixtures.category("food"), amount: 40_000)
        let alert = BudgetAlertEvaluator.Alert(status: BudgetStatus(budget: food, spent: 32_000, rate: 0.8), threshold: 80)
        let b = NoticeFormatter.budget(alert, month: YearMonth(year: 2026, month: 12), categories: cats)
        XCTAssertEqual(b.title, "予算の80%に達しました")
        XCTAssertEqual(b.body, "食費: 32,000円 / 40,000円")
    }
}
