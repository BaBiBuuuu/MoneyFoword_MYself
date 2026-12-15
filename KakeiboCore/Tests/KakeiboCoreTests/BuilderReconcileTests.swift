import XCTest
@testable import KakeiboCore

/// DD-BLD-01〜05、DD-REC-01〜03
final class BuilderReconcileTests: XCTestCase {
    let now = jst("2026-12-15 09:00")

    func context(_ accounts: [Account] = [], ids: SequentialIds = SequentialIds()) -> BuildContext {
        BuildContext(accounts: accounts, categories: Fixtures.categories, now: now, calendar: .japan,
                     rawMailId: nil, makeId: { ids.next() })
    }

    func insertPlan(_ id: String, accounts: [Account] = []) -> (Transaction, [Account]) {
        guard case .insert(let t, let changes)? = TransactionBuilder.build(Fixtures.parsed(Fixtures.sample(id)), context: context(accounts)) else {
            fatalError("insert にならない: \(id)")
        }
        return (t, changes)
    }

    // MARK: DD-BLD-01 / 02

    func test_UT029_Oliveの通知からカード支出を作り口座を自動作成する() {
        let (t, changes) = insertPlan("smbc-card-usage")
        XCTAssertEqual(t.type, .cardSpend)
        XCTAssertEqual(t.status, .confirmed)
        XCTAssertEqual(t.amount, 500)
        XCTAssertEqual(t.merchant, "モバイルPASMOチャージ(買物)")
        XCTAssertFalse(t.merchantNeedsInput)
        XCTAssertEqual(t.occurredAt, jst("2026-12-14 08:15"))
        XCTAssertEqual(t.effectiveAt, jst("2026-12-14 08:17:41"))
        XCTAssertEqual(t.categoryId, Fixtures.category("uncategorized"))
        XCTAssertEqual(t.templateId, "smbc-card-usage")
        XCTAssertEqual(changes.count, 1)
        let card = changes[0]
        XCTAssertEqual(card.name, "Olive/クレジット")
        XCTAssertEqual(card.kind, .card)
        XCTAssertEqual(card.issuerKey, "smbc-card")
        XCTAssertEqual(card.mailAliases, ["Olive/クレジット"])
        XCTAssertEqual(card.debitLabels, ["ミツイスミトモカード", "SMBCカード"])
        XCTAssertEqual(t.accountId, card.id)
    }

    func test_UT030_口座の特定() {
        let issuer = Fixtures.catalog.issuer(key: "smbc-card")!
        let ids = SequentialIds()
        // 別名が一致
        var r = AccountResolver.resolve(issuer: issuer, cardName: "Ｏｌｉｖｅ／クレジット", accounts: [Fixtures.oliveCard], makeId: { ids.next() })
        XCTAssertEqual(r.account.id, Fixtures.oliveCard.id)
        XCTAssertNil(r.changed)
        // 別名が空の口座に採用
        var blank = Fixtures.oliveCard
        blank.mailAliases = []
        r = AccountResolver.resolve(issuer: issuer, cardName: "三井住友カード(NL)", accounts: [blank], makeId: { ids.next() })
        XCTAssertEqual(r.account.id, blank.id)
        XCTAssertEqual(r.changed?.mailAliases, ["三井住友カード(NL)"])
        // 別のカード名なら新規作成
        r = AccountResolver.resolve(issuer: issuer, cardName: "三井住友カード(NL)", accounts: [Fixtures.oliveCard], makeId: { ids.next() })
        XCTAssertNotEqual(r.account.id, Fixtures.oliveCard.id)
        XCTAssertEqual(r.changed?.name, "三井住友カード(NL)")
        // カード名がなければ最初の候補
        r = AccountResolver.resolve(issuer: issuer, cardName: nil, accounts: [Fixtures.oliveCard], makeId: { ids.next() })
        XCTAssertEqual(r.account.id, Fixtures.oliveCard.id)
        // 候補がなければ既定名で作成
        let bankIssuer = Fixtures.catalog.issuer(key: "smbc-bank")!
        r = AccountResolver.resolve(issuer: bankIssuer, cardName: nil, accounts: [], makeId: { ids.next() })
        XCTAssertEqual(r.changed?.name, "三井住友銀行")
        XCTAssertEqual(r.changed?.kind, .bank)
        XCTAssertEqual(r.changed?.debitLabels, [])
    }

    func test_UT031_店名がVisa加盟店なら空にして要入力() {
        let (t, _) = insertPlan("smbc-card-usage-visa", accounts: [Fixtures.oliveCard])
        XCTAssertEqual(t.merchant, "")
        XCTAssertTrue(t.merchantNeedsInput)
        XCTAssertEqual(t.amount, 3300)
        XCTAssertEqual(t.accountId, Fixtures.oliveCard.id)
    }

    func test_UT032_振込入金は金額要入力の入金になる() {
        let (t, changes) = insertPlan("smbc-deposit")
        XCTAssertEqual(t.type, .deposit)
        XCTAssertEqual(t.amount, 0)
        XCTAssertTrue(t.amountNeedsInput)
        XCTAssertEqual(t.merchant, "振込入金")
        XCTAssertEqual(t.categoryId, Fixtures.category("income.other"))
        XCTAssertEqual(changes.first?.kind, .bank)
        XCTAssertEqual(t.occurredAt, jst("2026-12-14 11:00:00"))
    }

    func test_UT033_カード代金の引落は予定のカード代金になる() {
        let (t, _) = insertPlan("smbc-debit-notice", accounts: [Fixtures.oliveCard, Fixtures.bank])
        XCTAssertEqual(t.type, .cardPayment)
        XCTAssertEqual(t.status, .scheduled)
        XCTAssertEqual(t.accountId, Fixtures.bank.id)
        XCTAssertEqual(t.transferAccountId, Fixtures.oliveCard.id)
        XCTAssertEqual(t.occurredAt, jst("2026-12-26"))
        XCTAssertEqual(t.effectiveAt, jst("2026-12-26"))
        XCTAssertEqual(t.amount, 52000)
        XCTAssertEqual(t.debitLabel, "ミツイスミトモカード")
        XCTAssertEqual(t.merchant, "ミツイスミトモカード")
        XCTAssertFalse(t.needsInput)
        XCTAssertEqual(t.categoryId, Fixtures.category("cash.cardpayment"))
    }

    func test_UT034_一致しない引落はその他の引落() {
        let (t, _) = insertPlan("smbc-debit-notice", accounts: [Fixtures.jreCard, Fixtures.bank])
        XCTAssertEqual(t.type, .otherDebit)
        XCTAssertNil(t.transferAccountId)
        XCTAssertEqual(t.status, .scheduled)
    }

    func test_UT035_引落の振り分けは長い内容名とアーカイブを考慮する() {
        var a = Fixtures.oliveCard
        a.debitLabels = ["カード"]
        var b = Fixtures.jreCard
        b.debitLabels = ["ミツイスミトモカード"]
        XCTAssertEqual(DebitClassifier.classify(description: "ﾐﾂｲｽﾐﾄﾓｶｰﾄﾞ", accounts: [a, b])?.id, b.id)
        b.isArchived = true
        XCTAssertEqual(DebitClassifier.classify(description: "ﾐﾂｲｽﾐﾄﾓｶｰﾄﾞ", accounts: [a, b])?.id, a.id)
        XCTAssertNil(DebitClassifier.classify(description: "ドコモ", accounts: [a, b]))
        XCTAssertNil(DebitClassifier.classify(description: "カード", accounts: [Fixtures.bank]))
    }

    func test_UT036_店名のルールでカテゴリを付ける() {
        let m = Fixtures.mail(body: "Olive/クレジットについてカードの利用内容をお知らせします。\nご利用日時:2026/12/14 08:00\nJR東日本 交通 1,500円")
        guard case .insert(let t, _)? = TransactionBuilder.build(Fixtures.parsed(m), context: context([Fixtures.oliveCard])) else {
            return XCTFail()
        }
        XCTAssertEqual(t.merchant, "JR東日本 交通")
        XCTAssertEqual(t.categoryId, Fixtures.category("transport.train"))
    }

    func test_UT037_確報は照合の計画になる() {
        guard case .reconcileProvisional(let t, let spec, _)? = TransactionBuilder.build(
            Fixtures.parsed(Fixtures.sample("jre-card-kakuho")), context: context([Fixtures.jreCard])) else {
            return XCTFail()
        }
        XCTAssertEqual(spec, MailTemplate.ReconcileSpec(replaces: "jre-card-sokuho", dateWindowDays: 3, amountTolerance: 0.1))
        XCTAssertEqual(t.amount, 980)
        XCTAssertEqual(t.merchant, "アトレテスト店")
        XCTAssertEqual(t.accountId, Fixtures.jreCard.id)
        XCTAssertEqual(t.occurredAt, jst("2026-12-10"))
    }

    func test_UT038_未済通知は未済の照合の計画になる() {
        guard case .markDebitFailed(let spec, _)? = TransactionBuilder.build(
            Fixtures.parsed(Fixtures.sample("smbc-debit-failed")), context: context([Fixtures.bank])) else {
            return XCTFail()
        }
        XCTAssertEqual(spec, FailedDebitSpec(accountId: Fixtures.bank.id, debitDate: jst("2026-12-26"), amount: 52000,
                                             description: "ミツイスミトモカード", redebitDate: jst("2027-01-05")))
    }

    // MARK: DD-REC-01

    func provisional(_ amount: Yen, _ day: String, account: UUID = Fixtures.jreCard.id, id: UUID = UUID()) -> Transaction {
        tx(.cardSpend, amount, at: day, status: .provisional, account: account, template: "jre-card-sokuho", id: id)
    }

    let spec = MailTemplate.ReconcileSpec(replaces: "jre-card-sokuho", dateWindowDays: 3, amountTolerance: 0.1)

    func confirmed(_ amount: Yen, _ day: String) -> Transaction {
        tx(.cardSpend, amount, at: day, account: Fixtures.jreCard.id, template: "jre-card-kakuho")
    }

    func test_UT039_同じカードで近い速報と照合する() {
        let p = provisional(1000, "2026-12-10 18:30")
        XCTAssertEqual(ProvisionalMatcher.match(confirmed: confirmed(980, "2026-12-10"), candidates: [p], spec: spec, calendar: .japan)?.id, p.id)
    }

    func test_UT040_日数窓と金額の許容の境界() {
        let p = provisional(1000, "2026-12-10")
        func m(_ amount: Yen, _ day: String) -> Bool {
            ProvisionalMatcher.match(confirmed: confirmed(amount, day), candidates: [p], spec: spec, calendar: .japan) != nil
        }
        XCTAssertTrue(m(1000, "2026-12-13"))   // 3 日
        XCTAssertFalse(m(1000, "2026-12-14"))  // 4 日
        XCTAssertTrue(m(1000, "2026-12-07"))   // -3 日
        XCTAssertTrue(m(900, "2026-12-10"))    // 10%
        XCTAssertFalse(m(899, "2026-12-10"))   // 10.1%
        XCTAssertTrue(m(1100, "2026-12-10"))
        XCTAssertFalse(m(1101, "2026-12-10"))
    }

    func test_UT041_候補が複数なら金額差_日付差_古い順() {
        let far = provisional(1050, "2026-12-10")
        let near = provisional(990, "2026-12-11")
        XCTAssertEqual(ProvisionalMatcher.match(confirmed: confirmed(1000, "2026-12-10"), candidates: [far, near], spec: spec, calendar: .japan)?.id, near.id)
        let a = provisional(1000, "2026-12-09")
        let b = provisional(1000, "2026-12-10")
        XCTAssertEqual(ProvisionalMatcher.match(confirmed: confirmed(1000, "2026-12-10"), candidates: [a, b], spec: spec, calendar: .japan)?.id, b.id)
        let c = provisional(1000, "2026-12-09 09:00")
        let d = provisional(1000, "2026-12-11 09:00")
        XCTAssertEqual(ProvisionalMatcher.match(confirmed: confirmed(1000, "2026-12-10"), candidates: [d, c], spec: spec, calendar: .japan)?.id, c.id)
    }

    func test_UT042_別カード_確定済み_別テンプレートは候補にしない() {
        let other = provisional(1000, "2026-12-10", account: Fixtures.oliveCard.id)
        var done = provisional(1000, "2026-12-10")
        done.status = .confirmed
        var foreign = provisional(1000, "2026-12-10")
        foreign.templateId = "smbc-card-usage"
        XCTAssertNil(ProvisionalMatcher.match(confirmed: confirmed(1000, "2026-12-10"), candidates: [other, done, foreign], spec: spec, calendar: .japan))
    }

    func test_UT043_照合した速報を確報で上書きする() {
        var p = provisional(1000, "2026-12-10 18:30")
        p.merchant = "JRE CARD(速報)"
        p.categoryId = Fixtures.category("food.dining")
        p.tagIds = [UUID()]
        p.memo = "メモ"
        p.effectiveAt = jst("2026-12-10 18:31")
        var c = confirmed(980, "2026-12-10")
        c.merchant = "アトレ"
        let r = ProvisionalMatcher.apply(confirmed: c, onto: p, now: now)
        XCTAssertEqual(r.id, p.id)
        XCTAssertEqual(r.amount, 980)
        XCTAssertEqual(r.merchant, "アトレ")
        XCTAssertEqual(r.status, .confirmed)
        XCTAssertEqual(r.occurredAt, jst("2026-12-10"))
        XCTAssertEqual(r.effectiveAt, jst("2026-12-10 18:31"))
        XCTAssertEqual(r.categoryId, p.categoryId)
        XCTAssertEqual(r.tagIds, p.tagIds)
        XCTAssertEqual(r.memo, "メモ")
        XCTAssertEqual(r.templateId, "jre-card-kakuho")
        c.merchant = ""
        XCTAssertEqual(ProvisionalMatcher.apply(confirmed: c, onto: p, now: now).merchant, "JRE CARD(速報)")
    }

    // MARK: DD-REC-02 / 03

    func test_UT044_未済通知に一致する引落を探す() {
        let debit = tx(.cardPayment, 52000, at: "2026-12-26", status: .scheduled, account: Fixtures.bank.id,
                       transfer: Fixtures.oliveCard.id, label: "ミツイスミトモカード")
        let other = tx(.otherDebit, 52000, at: "2026-12-26", status: .scheduled, account: Fixtures.bank.id, label: "ドコモ")
        let spec = FailedDebitSpec(accountId: Fixtures.bank.id, debitDate: jst("2026-12-26"), amount: 52000,
                                   description: "ﾐﾂｲｽﾐﾄﾓｶｰﾄﾞ", redebitDate: jst("2027-01-05"))
        XCTAssertEqual(FailedDebitMatcher.match(spec: spec, candidates: [other, debit], calendar: .japan)?.id, debit.id)
        var wrongAmount = spec
        wrongAmount.amount = 51000
        XCTAssertNil(FailedDebitMatcher.match(spec: wrongAmount, candidates: [debit], calendar: .japan))
        var wrongDay = spec
        wrongDay.debitDate = jst("2026-12-27")
        XCTAssertNil(FailedDebitMatcher.match(spec: wrongDay, candidates: [debit], calendar: .japan))
    }

    func test_UT045_未済にして予定日を再引落日にする() {
        let debit = tx(.cardPayment, 52000, at: "2026-12-26", status: .confirmed, account: Fixtures.bank.id)
        let spec = FailedDebitSpec(accountId: Fixtures.bank.id, debitDate: jst("2026-12-26"), amount: 52000,
                                   description: "x", redebitDate: jst("2027-01-05"))
        let r = FailedDebitMatcher.apply(spec: spec, onto: debit, now: now)
        XCTAssertEqual(r.status, .failed)
        XCTAssertEqual(r.occurredAt, jst("2027-01-05"))
        XCTAssertEqual(r.effectiveAt, jst("2027-01-05"))
    }

    func test_UT046_引落の内容名を学習する() {
        let learned = DebitLabelLearner.learn(label: "ｿﾌﾄﾊﾞﾝｸ", card: Fixtures.oliveCard)
        XCTAssertEqual(learned?.debitLabels, ["ミツイスミトモカード", "ソフトバンク"])
        XCTAssertNil(DebitLabelLearner.learn(label: "ﾐﾂｲｽﾐﾄﾓ ｶｰﾄﾞ", card: Fixtures.oliveCard))
    }
}
