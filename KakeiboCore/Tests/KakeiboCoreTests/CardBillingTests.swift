import XCTest
@testable import KakeiboCore

/// DD-BIL-01〜03、DD-REC-04、DD-UPD-01（請求）、DD-MNT-01（消去・初期値）
final class CardBillingTests: XCTestCase {
    let cal = Calendar.japan
    /// Olive: 月末締め・翌月 26 日
    let oliveBilling = CardBilling(closingDay: 31, paymentMonthOffset: 1, paymentDay: 26)
    /// JRE CARD: 月末締め・翌々月 4 日
    let jreBilling = CardBilling(closingDay: 31, paymentMonthOffset: 2, paymentDay: 4)

    var olive: Account {
        var a = Fixtures.oliveCard
        a.billing = oliveBilling
        a.debitAccountId = Fixtures.bank.id
        return a
    }

    var jre: Account {
        var a = Fixtures.jreCard
        a.billing = jreBilling
        a.debitAccountId = Fixtures.bank.id
        return a
    }

    func ym(_ y: Int, _ m: Int) -> YearMonth { YearMonth(year: y, month: m) }

    // MARK: DD-BIL-01 期間と引落予定日（BR-16）

    func test_UT108_月末締めの利用期間と引落予定日() {
        let p = BillingSchedule.period(containing: jst("2026-12-15 10:00"), billing: oliveBilling, calendar: cal)
        XCTAssertEqual(p.closingMonth, ym(2026, 12))
        XCTAssertEqual(p.dueMonth, ym(2027, 1))
        XCTAssertEqual(p.start, jst("2026-12-01"))
        XCTAssertEqual(p.end, jst("2027-01-01"))
        XCTAssertEqual(p.dueDate, jst("2027-01-26"))
        // 翌々月払い
        let j = BillingSchedule.period(containing: jst("2026-12-15 10:00"), billing: jreBilling, calendar: cal)
        XCTAssertEqual(j.dueMonth, ym(2027, 2))
        XCTAssertEqual(j.dueDate, jst("2027-02-04"))
        // 月の境目
        XCTAssertEqual(BillingSchedule.period(containing: jst("2026-12-31 23:59"), billing: oliveBilling, calendar: cal).dueMonth, ym(2027, 1))
        XCTAssertEqual(BillingSchedule.period(containing: jst("2027-01-01 00:00"), billing: oliveBilling, calendar: cal).dueMonth, ym(2027, 2))
        // 引落月から期間を作っても同じ
        XCTAssertEqual(BillingSchedule.period(dueMonth: ym(2027, 1), billing: oliveBilling, calendar: cal), p)
    }

    func test_UT109_15日締めと月末の丸めと休みのずらし() {
        let b15 = CardBilling(closingDay: 15, paymentMonthOffset: 1, paymentDay: 10)
        let p = BillingSchedule.period(containing: jst("2026-12-15 23:00"), billing: b15, calendar: cal)
        XCTAssertEqual(p.start, jst("2026-11-16"))
        XCTAssertEqual(p.end, jst("2026-12-16"))
        // 2027-01-10 は日曜 → 11 日（祝日は見ない）
        XCTAssertEqual(p.dueDate, jst("2027-01-11"))
        let next = BillingSchedule.period(containing: jst("2026-12-16 00:00"), billing: b15, calendar: cal)
        XCTAssertEqual(next.dueMonth, ym(2027, 2))
        XCTAssertEqual(next.dueDate, jst("2027-02-10"))
        // 2 月の月末締め
        let feb = BillingSchedule.period(closingMonth: ym(2027, 2), billing: oliveBilling, calendar: cal)
        XCTAssertEqual(feb.start, jst("2027-02-01"))
        XCTAssertEqual(feb.end, jst("2027-03-01"))
        // 2026-12-26 は土曜 → 28 日（月）
        XCTAssertEqual(BillingSchedule.period(dueMonth: ym(2026, 12), billing: oliveBilling, calendar: cal).dueDate, jst("2026-12-28"))
        // 2026-01-04 は日曜 → 5 日。年始 1/1〜1/3 も休み
        XCTAssertEqual(BillingSchedule.period(dueMonth: ym(2026, 1), billing: jreBilling, calendar: cal).dueDate, jst("2026-01-05"))
        XCTAssertTrue(BillingSchedule.isHoliday(jst("2027-12-31"), calendar: cal))
        XCTAssertTrue(BillingSchedule.isHoliday(jst("2027-01-02"), calendar: cal))
        XCTAssertFalse(BillingSchedule.isHoliday(jst("2027-01-04"), calendar: cal))
        // 月末を表す 31 は 30 日の月で 30 日
        let b = CardBilling(closingDay: 31, paymentMonthOffset: 1, paymentDay: 31)
        XCTAssertEqual(BillingSchedule.period(dueMonth: ym(2027, 6), billing: b, calendar: cal).dueDate, jst("2027-06-30"))
    }

    func test_UT110_年月の足し算と設定値の丸め() {
        XCTAssertEqual(ym(2026, 12).adding(months: 1), ym(2027, 1))
        XCTAssertEqual(ym(2027, 1).adding(months: -2), ym(2026, 11))
        XCTAssertEqual(ym(2027, 1).adding(months: -13), ym(2025, 12))
        XCTAssertEqual(ym(2027, 1).adding(months: 0), ym(2027, 1))
        XCTAssertEqual(CardBilling(closingDay: 0, paymentMonthOffset: 5, paymentDay: 40),
                       CardBilling(closingDay: 1, paymentMonthOffset: 2, paymentDay: 31))
    }

    // MARK: DD-BIL-02 請求（BR-17, BR-18）

    func spends() -> [Transaction] {
        let c = Fixtures.oliveCard.id
        return [
            tx(.cardSpend, 1_000, at: "2026-12-10 12:00", account: c),
            tx(.cardSpend, 2_000, at: "2026-12-20 12:00", account: c, excluded: true),
            tx(.cardSpend, 300, at: "2026-12-21 12:00", status: .provisional, account: c),
            tx(.cardSpend, 500, at: "2027-01-05 12:00", account: c),
            // ほかのカードは入らない
            tx(.cardSpend, 9_999, at: "2026-12-10 12:00", account: Fixtures.jreCard.id)
        ]
    }

    func test_UT111_請求の金額と状態_集計中と締め済みと記録なし() {
        let bills = CardBillCalculator.bills(card: olive, transactions: spends(), now: jst("2027-01-10 09:00"), calendar: cal)
        XCTAssertEqual(bills.map(\.id), [ym(2027, 1), ym(2027, 2)])
        XCTAssertEqual(bills[0].amount, 3_300)
        XCTAssertEqual(bills[0].status, .closed)
        XCTAssertEqual(bills[1].amount, 500)
        XCTAssertEqual(bills[1].status, .open)
        // 引落予定日の翌日を過ぎても引落がない
        let later = CardBillCalculator.bills(card: olive, transactions: spends(), now: jst("2027-01-27 00:00"), calendar: cal)
        XCTAssertEqual(later[0].status, .missing)
        XCTAssertEqual(CardBillCalculator.bills(card: olive, transactions: spends(), now: jst("2027-01-26 23:59"), calendar: cal)[0].status, .closed)
        // 支出がなくても今の期間と、締め済みで引落前の期間は出す
        let empty = CardBillCalculator.bills(card: olive, transactions: [], now: jst("2027-01-10 09:00"), calendar: cal)
        XCTAssertEqual(empty.map(\.id), [ym(2027, 1), ym(2027, 2)])
        XCTAssertEqual(empty.map(\.amount), [0, 0])
        XCTAssertEqual(empty[0].status, .closed)
        // 締め日のないカードは請求を作らない
        XCTAssertTrue(CardBillCalculator.bills(card: Fixtures.oliveCard, transactions: spends(), now: jst("2027-01-10"), calendar: cal).isEmpty)
    }

    func test_UT131_記録のない締め済みの請求も引落日まで出す() {
        // 12 月から使い始めた: 11 月利用分（12/26 は土曜なので 12/28 引落）は記録がなくても出し、請求額を入れられる
        let dec = CardBillCalculator.bills(card: olive, transactions: [], now: jst("2026-12-17 09:00"), calendar: cal)
        XCTAssertEqual(dec.map(\.id), [ym(2026, 12), ym(2027, 1)])
        XCTAssertEqual(dec[0].status, .closed)
        XCTAssertEqual(dec[0].debitDate, jst("2026-12-28"))
        // 引落日を過ぎたら、記録がなければ出さない
        let after = CardBillCalculator.bills(card: olive, transactions: [], now: jst("2026-12-29 00:00"), calendar: cal)
        XCTAssertEqual(after.map(\.id), [ym(2027, 1)])
        XCTAssertEqual(CardBillCalculator.bills(card: olive, transactions: [], now: jst("2026-12-28 23:59"), calendar: cal).count, 2)
        // 請求額を入れると確定になる
        let pay = tx(.cardPayment, 48_000, at: "2026-12-28", status: .scheduled, account: Fixtures.bank.id,
                     transfer: Fixtures.oliveCard.id)
        let set = CardBillCalculator.bills(card: olive, transactions: [pay], now: jst("2026-12-17 09:00"), calendar: cal)
        XCTAssertEqual(set[0].status, .confirmed)
        XCTAssertEqual(set[0].amount, 48_000)
        let s = CardBillCalculator.scheduled(card: olive, anchor: nil, transactions: [pay], now: jst("2026-12-17 09:00"), calendar: cal)
        XCTAssertEqual(s, ScheduledDebit(confirmed: 48_000, unconfirmed: 0))
        // 翌々月払いは、締め済みの 2 回分を出す（12/17 なら 11 月利用分 1/4 引落。10 月利用分 12/4 は過ぎた）
        let j = CardBillCalculator.bills(card: jre, transactions: [], now: jst("2026-12-17 09:00"), calendar: cal)
        XCTAssertEqual(j.map(\.id), [ym(2027, 1), ym(2027, 2)])
        let j2 = CardBillCalculator.bills(card: jre, transactions: [], now: jst("2026-12-03 09:00"), calendar: cal)
        XCTAssertEqual(j2.map(\.id), [ym(2026, 12), ym(2027, 1), ym(2027, 2)])
    }

    func test_UT112_引落と結びつくと確定_反映後は引落済み() {
        let pay = tx(.cardPayment, 3_200, at: "2027-01-26", status: .scheduled, account: Fixtures.bank.id,
                     transfer: Fixtures.oliveCard.id)
        let txs = spends() + [pay]
        let before = CardBillCalculator.bills(card: olive, transactions: txs, now: jst("2027-01-25 12:00"), calendar: cal)
        XCTAssertEqual(before[0].status, .confirmed)
        XCTAssertEqual(before[0].amount, 3_200)
        XCTAssertEqual(before[0].spent, 3_300)
        XCTAssertEqual(before[0].payments.map(\.id), [pay.id])
        XCTAssertEqual(before[0].debitDate, jst("2027-01-26"))
        let after = CardBillCalculator.bills(card: olive, transactions: txs, now: jst("2027-01-26 00:00"), calendar: cal)
        XCTAssertEqual(after[0].status, .paid)
        // 未済は再引落日まで確定のまま
        var failed = pay
        failed.status = .failed
        failed.occurredAt = jst("2027-01-28")
        failed.effectiveAt = jst("2027-01-28")
        let f = CardBillCalculator.bills(card: olive, transactions: spends() + [failed], now: jst("2027-01-27"), calendar: cal)
        XCTAssertEqual(f[0].status, .confirmed)
    }

    func test_UT113_引落の請求への結びつけは前後10日() {
        func month(_ at: String) -> YearMonth? {
            CardBillCalculator.dueMonth(of: tx(.cardPayment, 1, at: at, transfer: Fixtures.oliveCard.id),
                                        billing: oliveBilling, calendar: cal)
        }
        XCTAssertEqual(month("2027-01-26"), ym(2027, 1))
        XCTAssertEqual(month("2027-02-05"), ym(2027, 1))     // 1/26 から 10 日
        XCTAssertEqual(month("2026-12-26"), ym(2026, 12))    // 予定日（12/28）より前の事前通知
        XCTAssertNil(month("2027-02-11"))                    // 1/26 から 16 日、2/26 から 15 日
        XCTAssertEqual(month("2027-02-16"), ym(2027, 2))
    }

    func test_UT114_引落予定の合計と内訳() {
        let pay = tx(.cardPayment, 3_200, at: "2027-01-26", status: .scheduled, account: Fixtures.bank.id,
                     transfer: Fixtures.oliveCard.id)
        // 古い請求（引落月が 3 か月前）は数えない
        let old = tx(.cardSpend, 7_777, at: "2026-09-10 12:00", account: Fixtures.oliveCard.id)
        let s = CardBillCalculator.scheduled(card: olive, anchor: nil, transactions: spends() + [pay, old],
                                             now: jst("2027-01-10 09:00"), calendar: cal)
        XCTAssertEqual(s, ScheduledDebit(confirmed: 3_200, unconfirmed: 500))
        XCTAssertEqual(s.total, 3_700)
        // 引落済みは数えない
        let paid = CardBillCalculator.scheduled(card: olive, anchor: nil, transactions: spends() + [pay],
                                                now: jst("2027-01-26 09:00"), calendar: cal)
        XCTAssertEqual(paid, ScheduledDebit(confirmed: 0, unconfirmed: 500))
        // 締め日のないカードは BR-11 の未払い額
        let none = CardBillCalculator.scheduled(card: Fixtures.oliveCard, anchor: nil, transactions: spends() + [pay],
                                                now: jst("2027-01-10 09:00"), calendar: cal)
        XCTAssertEqual(none, ScheduledDebit(confirmed: 0, unconfirmed: 3_800))
    }

    // MARK: DD-BIL-03 使えるお金と推移（BR-18, BR-19）

    func test_UT115_使えるお金() {
        var archived = Fixtures.otherBank
        archived.isArchived = true
        let anchors = [BalanceAnchor(accountId: Fixtures.bank.id, at: jst("2027-01-01 10:00"), amount: 100_000),
                       BalanceAnchor(accountId: archived.id, at: jst("2027-01-01 10:00"), amount: 999_999)]
        let txs = spends() + [
            tx(.deposit, 20_000, at: "2027-01-05 10:00", account: Fixtures.bank.id),
            tx(.withdrawal, 5_000, at: "2027-01-06 10:00", account: Fixtures.bank.id),
            // 基準点より前は数えない
            tx(.withdrawal, 1_000, at: "2026-12-30 10:00", account: Fixtures.bank.id)
        ]
        let m = AvailableMoneyCalculator.compute(accounts: [olive, Fixtures.bank, archived], anchors: anchors,
                                                 transactions: txs, now: jst("2027-01-10 09:00"), calendar: cal)
        XCTAssertEqual(m.bankTotal, 115_000)
        XCTAssertEqual(m.cards, ScheduledDebit(confirmed: 0, unconfirmed: 3_800))
        XCTAssertEqual(m.available, 111_200)
    }

    func test_UT116_資産の推移は月末ごと() {
        let anchors = [BalanceAnchor(accountId: Fixtures.bank.id, at: jst("2027-01-01 10:00"), amount: 100_000),
                       BalanceAnchor(accountId: Fixtures.bank.id, at: jst("2027-03-01 10:00"), amount: 50_000)]
        var feb = tx(.withdrawal, 10_000, at: "2027-02-10 10:00", account: Fixtures.bank.id)
        feb.createdAt = jst("2027-02-10 10:00")
        var mar = tx(.cardSpend, 4_000, at: "2027-03-05 10:00", account: Fixtures.oliveCard.id)
        mar.createdAt = jst("2027-03-05 10:00")
        let points = AvailableMoneyCalculator.history(accounts: [olive, Fixtures.bank], anchors: anchors,
                                                      transactions: [feb, mar], now: jst("2027-03-10 09:00"), calendar: cal)
        XCTAssertEqual(points.map(\.month), [ym(2027, 1), ym(2027, 2), ym(2027, 3)])
        XCTAssertEqual(points.map(\.at), [jst("2027-02-01"), jst("2027-03-01"), jst("2027-03-10 09:00")])
        XCTAssertEqual(points.map(\.money.bankTotal), [100_000, 90_000, 50_000])
        XCTAssertEqual(points.map(\.money.available), [100_000, 90_000, 46_000])
        // 12 か月より前は切る
        let long = AvailableMoneyCalculator.history(accounts: [Fixtures.bank], anchors: anchors, transactions: [],
                                                    now: jst("2028-06-10"), calendar: cal)
        XCTAssertEqual(long.count, 12)
        XCTAssertEqual(long.first?.month, ym(2027, 7))
        XCTAssertTrue(AvailableMoneyCalculator.history(accounts: [], anchors: [], transactions: [], now: jst("2027-01-01"), calendar: cal).isEmpty)
    }

    // MARK: DD-UPD-01 請求額の入力と足りない分（FR-BAL-14, 15）

    func makeStore() -> InMemoryLedgerStore {
        InMemoryLedgerStore(accounts: [olive, jre, Fixtures.bank])
    }

    func test_UT117_請求額を入れるとカード代金を作り_2回目は直す() async throws {
        let store = makeStore()
        let updater = TransactionUpdater(store: store, clock: FixedClock(now: jst("2027-01-10 09:00")))
        let t = try await updater.setCardBillAmount(cardId: olive.id, dueMonth: ym(2027, 1), amount: 45_000)
        XCTAssertEqual(t.type, .cardPayment)
        XCTAssertEqual(t.status, .scheduled)
        XCTAssertEqual(t.accountId, Fixtures.bank.id)
        XCTAssertEqual(t.transferAccountId, olive.id)
        XCTAssertEqual(t.occurredAt, jst("2027-01-26"))
        XCTAssertEqual(t.effectiveAt, jst("2027-01-26"))
        XCTAssertEqual(t.debitLabel, "ミツイスミトモカード")
        XCTAssertEqual(t.categoryId, Fixtures.category(DefaultCategories.cardPaymentKey))
        XCTAssertNil(t.rawMailId)
        let again = try await updater.setCardBillAmount(cardId: olive.id, dueMonth: ym(2027, 1), amount: 46_000,
                                                        debitDate: jst("2027-01-27"))
        XCTAssertEqual(again.id, t.id)
        XCTAssertEqual(again.amount, 46_000)
        XCTAssertEqual(again.occurredAt, jst("2027-01-27"))
        let all = try await store.transactions(.all)
        XCTAssertEqual(all.count, 1)
    }

    func test_UT118_請求額の入力の誤り() async throws {
        var noBank = olive
        noBank.debitAccountId = nil
        let store = InMemoryLedgerStore(accounts: [noBank, Fixtures.jreCard, Fixtures.bank])
        let updater = TransactionUpdater(store: store, clock: FixedClock(now: jst("2027-01-10 09:00")))
        func expect(_ message: String, _ f: () async throws -> Void) async {
            do { try await f(); XCTFail("通ってしまった: \(message)") } catch UpdateError.invalid(let m) {
                XCTAssertEqual(m, message)
            } catch { XCTFail("\(error)") }
        }
        await expect("カードの引落口座を設定してください") {
            _ = try await updater.setCardBillAmount(cardId: noBank.id, dueMonth: ym(2027, 1), amount: 1)
        }
        await expect("カードの締め日と引落日を設定してください") {
            _ = try await updater.setCardBillAmount(cardId: Fixtures.jreCard.id, dueMonth: ym(2027, 1), amount: 1)
        }
        await expect("金額は 0 以上で入れてください") {
            _ = try await updater.setCardBillAmount(cardId: noBank.id, dueMonth: ym(2027, 1), amount: -1)
        }
        await expect("引落日は引落予定日の前後 10 日以内で入れてください") {
            _ = try await updater.setCardBillAmount(cardId: noBank.id, dueMonth: ym(2027, 1), amount: 1,
                                                    debitDate: jst("2027-02-10"))
        }
        await expect("金額を入れてください") {
            _ = try await updater.addCardShortfall(cardId: noBank.id, dueMonth: ym(2027, 1), amount: 0)
        }
        XCTAssertEqual(UpdateError.invalid("x").localizedDescription, "x")
    }

    func test_UT119_メールで届かなかった分を請求に足す() async throws {
        let store = makeStore()
        let now = jst("2027-01-01 10:00")
        let updater = TransactionUpdater(store: store, clock: FixedClock(now: now))
        // 締め済みの 1 月引落分（12 月の利用）
        let a = try await updater.addCardShortfall(cardId: olive.id, dueMonth: ym(2027, 1), amount: 30_000, memo: "12月分")
        XCTAssertEqual(a.occurredAt, jst("2026-12-31 12:00"))
        XCTAssertTrue(a.excluded)
        XCTAssertEqual(a.merchant, TransactionUpdater.shortfallMerchant)
        XCTAssertEqual(a.memo, "12月分")
        // 今の期間なら今の日時。支出に入れることもできる
        let b = try await updater.addCardShortfall(cardId: olive.id, dueMonth: ym(2027, 2), amount: 1_000, countAsExpense: true)
        XCTAssertEqual(b.occurredAt, now)
        XCTAssertFalse(b.excluded)
        let txs = try await store.transactions(.all)
        let bills = CardBillCalculator.bills(card: olive, transactions: txs, now: now, calendar: cal)
        XCTAssertEqual(bills.map(\.amount), [30_000, 1_000])
        // 家計簿の支出には入れたものだけ
        let dec = LedgerCalculator.monthSummary(month: ym(2026, 12), transactions: txs, categories: DefaultCategories.all, now: now, calendar: cal)
        XCTAssertEqual(dec.expense, 0)
        let jan = LedgerCalculator.monthSummary(month: ym(2027, 1), transactions: txs, categories: DefaultCategories.all, now: now, calendar: cal)
        XCTAssertEqual(jan.expense, 1_000)
    }

    // MARK: DD-REC-04 事前通知と手入力の請求額（BR-17）

    func test_UT120_事前通知は手入力のカード代金を直す() async throws {
        let store = makeStore()
        let clock = FixedClock(now: jst("2026-12-20 09:00"))
        let manual = try await TransactionUpdater(store: store, clock: clock)
            .setCardBillAmount(cardId: olive.id, dueMonth: ym(2026, 12), amount: 50_000)
        XCTAssertEqual(manual.occurredAt, jst("2026-12-28"))
        let useCase = ImportUseCase(store: store, notifier: RecordingNotifier(), clock: FixedClock(now: jst("2026-12-25 09:05")),
                                    catalog: Fixtures.catalog)
        let outcome = await useCase.execute(Fixtures.sample("smbc-debit-notice"))
        XCTAssertEqual(outcome.transactionId, manual.id)
        let all = try await store.transactions(.all)
        XCTAssertEqual(all.count, 1)
        let t = all[0]
        XCTAssertEqual(t.amount, 52_000)
        XCTAssertEqual(t.occurredAt, jst("2026-12-26"))
        XCTAssertEqual(t.effectiveAt, jst("2026-12-26"))
        XCTAssertEqual(t.status, .scheduled)
        XCTAssertNotNil(t.rawMailId)
        XCTAssertEqual(t.templateId, "smbc-debit-notice")
        XCTAssertEqual(t.createdAt, manual.createdAt)
    }

    func test_UT121_照合の候補の選び方() {
        let card = Fixtures.oliveCard.id
        let notice = tx(.cardPayment, 52_000, at: "2026-12-26", status: .scheduled, account: Fixtures.bank.id, transfer: card)
        var fromMail = tx(.cardPayment, 1, at: "2026-12-26", account: Fixtures.bank.id, transfer: card)
        fromMail.rawMailId = UUID()
        let far = tx(.cardPayment, 2, at: "2027-01-10", account: Fixtures.bank.id, transfer: card)
        let other = tx(.cardPayment, 3, at: "2026-12-26", account: Fixtures.bank.id, transfer: Fixtures.jreCard.id)
        let near = tx(.cardPayment, 4, at: "2026-12-28", account: Fixtures.bank.id, transfer: card)
        let nearer = tx(.cardPayment, 5, at: "2026-12-27", account: Fixtures.bank.id, transfer: card)
        XCTAssertNil(ManualCardPaymentMatcher.match(notice: notice, candidates: [fromMail, far, other], calendar: cal))
        XCTAssertEqual(ManualCardPaymentMatcher.match(notice: notice, candidates: [fromMail, near, nearer], calendar: cal)?.id, nearer.id)
        // 通知に金額がなければ手入力の金額を残す
        var noAmount = notice
        noAmount.amount = 0
        noAmount.amountNeedsInput = true
        XCTAssertEqual(ManualCardPaymentMatcher.apply(notice: noAmount, onto: near, now: jst("2026-12-25")).amount, 4)
        XCTAssertEqual(ManualCardPaymentMatcher.apply(notice: notice, onto: near, now: jst("2026-12-25")).amount, 52_000)
    }

    // MARK: DD-MNT-01 初期値と消去（FR-BAL-12, FR-BAK-05）

    func test_UT122_発信元の締め日の初期値() async throws {
        let smbc = Fixtures.catalog.issuers.first { $0.key == "smbc-card" }
        XCTAssertEqual(smbc?.defaultBilling, oliveBilling)
        XCTAssertEqual(Fixtures.catalog.issuers.first { $0.key == "jre-card" }?.defaultBilling, jreBilling)
        XCTAssertNil(Fixtures.catalog.issuers.first { $0.key == "smbc-bank" }?.defaultBilling)
        // メールから作るカードに入る
        let created = AccountResolver.resolve(issuer: smbc!, cardName: "Olive/クレジット", accounts: [], makeId: { UUID() })
        XCTAssertEqual(created.account.billing, oliveBilling)
        // 起動時に未設定のカードを埋める。手で決めたものは変えない
        var manual = Fixtures.jreCard
        manual.billing = CardBilling(closingDay: 15, paymentMonthOffset: 1, paymentDay: 10)
        let store = InMemoryLedgerStore(accounts: [Fixtures.oliveCard, manual, Fixtures.bank,
                                                   Account(name: "手のカード", kind: .card)])
        let m = MaintenanceUseCase(store: store, notifier: SilentNotifier(), clock: FixedClock(now: jst("2027-01-01")))
        let n = try await m.fillCardBillingDefaults(issuers: Fixtures.catalog.issuers)
        XCTAssertEqual(n, 1)
        let accounts = try await store.accounts()
        XCTAssertEqual(accounts.first { $0.id == Fixtures.oliveCard.id }?.billing, oliveBilling)
        XCTAssertEqual(accounts.first { $0.id == manual.id }?.billing, manual.billing)
        XCTAssertNil(accounts.first { $0.name == "手のカード" }?.billing)
        let again = try await m.fillCardBillingDefaults(issuers: Fixtures.catalog.issuers)
        XCTAssertEqual(again, 0)
    }

    func test_UT123_取引を消すと設定は残り_すべて消すと初期状態() async throws {
        let store = makeStore()
        let now = jst("2027-01-01 10:00")
        var c = ChangeSet()
        c.upsertTransactions = spends()
        c.upsertTags = [Tag(name: "旅行")]
        c.upsertBudgets = [Budget(amount: 50_000)]
        c.insertAnchors = [BalanceAnchor(accountId: Fixtures.bank.id, at: now, amount: 1)]
        c.insertAlertLogs = [BudgetAlertLog(budgetId: UUID(), month: ym(2027, 1), threshold: 80)]
        c.upsertRawMails = [RawMail(sender: "a", subject: "s", body: "b", receivedAt: now, contentHash: "h", result: .success)]
        c.upsertCategories = [Category(name: "自分の分類", parentId: nil, kind: .expense, sortOrder: 999)]
        try await store.commit(c)
        let m = MaintenanceUseCase(store: store, notifier: SilentNotifier(), clock: FixedClock(now: now))

        try await m.reset(.transactions)
        var s = try await store.snapshot(exportedAt: now)
        XCTAssertTrue(s.transactions.isEmpty)
        XCTAssertTrue(s.rawMails.isEmpty)
        XCTAssertTrue(s.balanceAnchors.isEmpty)
        XCTAssertTrue(s.budgetAlertLogs.isEmpty)
        XCTAssertEqual(s.accounts.count, 3)
        XCTAssertEqual(s.accounts.first { $0.id == olive.id }?.billing, oliveBilling)
        XCTAssertEqual(s.tags.map(\.name), ["旅行"])
        XCTAssertEqual(s.budgets.count, 1)
        XCTAssertEqual(s.categories.count, DefaultCategories.all.count + 1)

        try await m.reset(.everything)
        s = try await store.snapshot(exportedAt: now)
        XCTAssertTrue(s.accounts.isEmpty)
        XCTAssertTrue(s.tags.isEmpty)
        XCTAssertTrue(s.budgets.isEmpty)
        XCTAssertEqual(Set(s.categories.map(\.id)), Set(DefaultCategories.all.map(\.id)))
    }

    func test_UT124_締め日はバックアップに入り_古いバックアップは未設定として読む() throws {
        let snapshot = BackupSnapshot(exportedAt: jst("2027-01-01"), accounts: [olive])
        let data = try BackupCodec.encode(snapshot)
        guard case .success(let back) = BackupCodec.decode(data) else { return XCTFail() }
        XCTAssertEqual(back.accounts.first?.billing, oliveBilling)
        // billing のない古い形式
        let old = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: #""billing" : \{[^}]*\},"#, with: "", options: .regularExpression)
        XCTAssertFalse(old.contains("billing"))
        guard case .success(let decoded) = BackupCodec.decode(Data(old.utf8)) else { return XCTFail() }
        XCTAssertNil(decoded.accounts.first?.billing)
    }
}
