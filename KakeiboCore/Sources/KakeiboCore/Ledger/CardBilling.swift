import Foundation

/// DD-DOM-10 カードの締め日・引落日（FR-BAL-12, BR-16）
public struct CardBilling: Codable, Hashable, Sendable {
    /// 月末を表す日
    public static let endOfMonth = 31

    /// 締め日。1〜31（その月の日数を超えたら月末）
    public var closingDay: Int
    /// 締めた月から何か月後に引き落とすか（1: 翌月、2: 翌々月）
    public var paymentMonthOffset: Int
    /// 引落日。1〜31（その月の日数を超えたら月末）
    public var paymentDay: Int

    public init(closingDay: Int, paymentMonthOffset: Int, paymentDay: Int) {
        self.closingDay = min(max(closingDay, 1), 31)
        self.paymentMonthOffset = min(max(paymentMonthOffset, 1), 2)
        self.paymentDay = min(max(paymentDay, 1), 31)
    }
}

public extension YearMonth {
    /// n か月後（負なら前）
    func adding(months n: Int) -> YearMonth {
        let total = year * 12 + (month - 1) + n
        let y = Int((Double(total) / 12).rounded(.down))
        return YearMonth(year: y, month: total - y * 12 + 1)
    }
}

/// DD-BIL-01 請求の期間（BR-16）
public struct BillingPeriod: Hashable, Sendable, Identifiable {
    /// 締めた月
    public var closingMonth: YearMonth
    /// 引き落とす月
    public var dueMonth: YearMonth
    /// 利用期間の始まり（含む）
    public var start: Date
    /// 利用期間の終わり（含まない）
    public var end: Date
    /// 引落予定日の 0:00（土日・年末年始は次の平日）
    public var dueDate: Date

    public var id: YearMonth { dueMonth }
}

/// DD-BIL-01 締め日・引落日の計算（BR-16）
public enum BillingSchedule {
    /// その月の d 日の 0:00。月の日数を超えたら月末
    static func day(_ d: Int, in month: YearMonth, calendar: Calendar) -> Date {
        let last = month.dayCount(in: calendar)
        let comps = DateComponents(year: month.year, month: month.month, day: min(d, last))
        return calendar.date(from: comps) ?? month.start(in: calendar)
    }

    /// 銀行が引き落とさない日か（土日と 12/31〜1/3。祝日は見ない）
    public static func isHoliday(_ date: Date, calendar: Calendar) -> Bool {
        let c = calendar.dateComponents([.weekday, .month, .day], from: date)
        if c.weekday == 1 || c.weekday == 7 { return true }
        if c.month == 12 && c.day == 31 { return true }
        if c.month == 1, let d = c.day, d <= 3 { return true }
        return false
    }

    /// その日が休みなら次の平日
    public static func nextBusinessDay(_ date: Date, calendar: Calendar) -> Date {
        var d = calendar.startOfDay(for: date)
        var guardCount = 0
        while isHoliday(d, calendar: calendar) && guardCount < 10 {
            d = calendar.date(byAdding: .day, value: 1, to: d) ?? d
            guardCount += 1
        }
        return d
    }

    /// 締め月から請求の期間を作る
    public static func period(closingMonth: YearMonth, billing: CardBilling, calendar: Calendar) -> BillingPeriod {
        let prevClosing = day(billing.closingDay, in: closingMonth.previous, calendar: calendar)
        let closing = day(billing.closingDay, in: closingMonth, calendar: calendar)
        let start = calendar.date(byAdding: .day, value: 1, to: prevClosing) ?? prevClosing
        let end = calendar.date(byAdding: .day, value: 1, to: closing) ?? closing
        let dueMonth = closingMonth.adding(months: billing.paymentMonthOffset)
        let due = nextBusinessDay(day(billing.paymentDay, in: dueMonth, calendar: calendar), calendar: calendar)
        return BillingPeriod(closingMonth: closingMonth, dueMonth: dueMonth, start: start, end: end, dueDate: due)
    }

    /// 引落月から請求の期間を作る
    public static func period(dueMonth: YearMonth, billing: CardBilling, calendar: Calendar) -> BillingPeriod {
        period(closingMonth: dueMonth.adding(months: -billing.paymentMonthOffset), billing: billing, calendar: calendar)
    }

    /// その日時の利用が入る請求の期間
    public static func period(containing date: Date, billing: CardBilling, calendar: Calendar) -> BillingPeriod {
        let m = YearMonth(date: date, calendar: calendar)
        let p = period(closingMonth: m, billing: billing, calendar: calendar)
        if date >= p.end { return period(closingMonth: m.next, billing: billing, calendar: calendar) }
        if date < p.start { return period(closingMonth: m.previous, billing: billing, calendar: calendar) }
        return p
    }
}

/// DD-BIL-02 請求の状態（BR-17）
public enum CardBillStatus: String, Sendable, CaseIterable {
    /// 利用期間の途中
    case open
    /// 締めたが請求額は未入力・事前通知なし
    case closed
    /// 請求額が決まった（カード代金の引落がある）
    case confirmed
    /// 引き落とされた
    case paid
    /// 引落予定日を過ぎたのに引落の記録がない
    case missing

    public var displayName: String {
        switch self {
        case .open: return "集計中"
        case .closed: return "締め済み"
        case .confirmed: return "確定"
        case .paid: return "引落済み"
        case .missing: return "引落の記録なし"
        }
    }
}

/// DD-BIL-02 カード 1 枚の 1 回分の請求
public struct CardBill: Identifiable, Hashable, Sendable {
    public var cardId: UUID
    public var period: BillingPeriod
    /// 利用期間内のカード支出の合計（計算対象外も含む）
    public var spent: Yen
    /// この請求に結びついたカード代金の引落
    public var payments: [Transaction]
    /// 請求の金額。引落があればその合計、なければ spent
    public var amount: Yen
    public var status: CardBillStatus

    public var id: YearMonth { period.dueMonth }

    /// 引き落とす日（引落があればその日、なければ引落予定日）
    public var debitDate: Date { payments.map(\.effectiveAt).max() ?? period.dueDate }
}

/// 引落予定の内訳（BR-18）
public struct ScheduledDebit: Hashable, Sendable {
    /// 請求額が決まった分
    public var confirmed: Yen
    /// まだ決まっていない分
    public var unconfirmed: Yen

    public init(confirmed: Yen = 0, unconfirmed: Yen = 0) {
        self.confirmed = confirmed
        self.unconfirmed = unconfirmed
    }

    public var total: Yen { confirmed + unconfirmed }

    public static func + (a: ScheduledDebit, b: ScheduledDebit) -> ScheduledDebit {
        ScheduledDebit(confirmed: a.confirmed + b.confirmed, unconfirmed: a.unconfirmed + b.unconfirmed)
    }
}

/// DD-BIL-02 請求の計算（BR-17, BR-18）
public enum CardBillCalculator {
    /// 引落と請求を結びつける日数の幅
    public static let matchWindowDays = 10
    /// 引落予定に数える請求は、引落月が今月の何か月前以降か
    public static let lookbackMonths = 2

    /// カード代金の引落が結びつく請求の引落月。前後 10 日に引落予定日がなければ nil
    public static func dueMonth(of payment: Transaction, billing: CardBilling, calendar: Calendar) -> YearMonth? {
        let m = YearMonth(date: payment.occurredAt, calendar: calendar)
        var best: (month: YearMonth, diff: Int)?
        for candidate in [m.previous, m, m.next] {
            let p = BillingSchedule.period(dueMonth: candidate, billing: billing, calendar: calendar)
            let diff = abs(calendar.dayDifference(from: p.dueDate, to: payment.occurredAt))
            if best == nil || diff < best!.diff { best = (candidate, diff) }
        }
        guard let b = best, b.diff <= matchWindowDays else { return nil }
        return b.month
    }

    /// カードの請求の一覧（引落月の古い順）。締め日のないカードは空。
    /// 今の利用期間の請求は、支出がなくても入れる
    public static func bills(card: Account, transactions: [Transaction], now: Date, calendar: Calendar,
                             from: YearMonth? = nil) -> [CardBill] {
        guard let billing = card.billing else { return [] }
        var periods: [YearMonth: BillingPeriod] = [:]
        var spent: [YearMonth: Yen] = [:]
        var payments: [YearMonth: [Transaction]] = [:]
        for t in transactions {
            if t.type == .cardSpend && t.accountId == card.id && (t.status == .provisional || t.status == .confirmed) {
                let p = BillingSchedule.period(containing: t.occurredAt, billing: billing, calendar: calendar)
                periods[p.dueMonth] = p
                spent[p.dueMonth, default: 0] += t.amount
            } else if t.type == .cardPayment && t.transferAccountId == card.id,
                      let m = dueMonth(of: t, billing: billing, calendar: calendar) {
                if periods[m] == nil {
                    periods[m] = BillingSchedule.period(dueMonth: m, billing: billing, calendar: calendar)
                }
                payments[m, default: []].append(t)
            }
        }
        let current = BillingSchedule.period(containing: now, billing: billing, calendar: calendar)
        if periods[current.dueMonth] == nil { periods[current.dueMonth] = current }
        // 締め済みで引落前の請求は、記録がなくても出す（使い始める前の利用分の請求額を入れられるように）
        for k in 1...max(billing.paymentMonthOffset + 1, 1) {
            let p = BillingSchedule.period(dueMonth: current.dueMonth.adding(months: -k), billing: billing, calendar: calendar)
            let dayAfterDue = calendar.date(byAdding: .day, value: 1, to: p.dueDate) ?? p.dueDate
            if now >= p.end && now < dayAfterDue && periods[p.dueMonth] == nil { periods[p.dueMonth] = p }
        }

        return periods.values
            .filter { p in from.map { p.dueMonth >= $0 } ?? true }
            .sorted { $0.dueMonth < $1.dueMonth }
            .map { p in
                let ps = (payments[p.dueMonth] ?? []).sorted { $0.occurredAt < $1.occurredAt }
                let s = spent[p.dueMonth] ?? 0
                if !ps.isEmpty {
                    let done = ps.allSatisfy {
                        $0.effectiveAt <= now && StatusResolver.effectiveStatus($0, now: now) == .confirmed
                    }
                    return CardBill(cardId: card.id, period: p, spent: s, payments: ps,
                                    amount: ps.reduce(0) { $0 + $1.amount }, status: done ? .paid : .confirmed)
                }
                let dayAfterDue = calendar.date(byAdding: .day, value: 1, to: p.dueDate) ?? p.dueDate
                let status: CardBillStatus = now < p.end ? .open : (now < dayAfterDue ? .closed : .missing)
                return CardBill(cardId: card.id, period: p, spent: s, payments: [], amount: s, status: status)
            }
    }

    /// カードの引落予定（BR-18）。締め日のないカードは BR-11 の未払い額を「未確定」に入れる
    public static func scheduled(card: Account, anchor: BalanceAnchor?, transactions: [Transaction],
                                 now: Date, calendar: Calendar) -> ScheduledDebit {
        guard card.billing != nil else {
            let unpaid = BalanceCalculator.cardUnpaid(cardId: card.id, anchor: anchor, transactions: transactions, now: now)
            return ScheduledDebit(unconfirmed: unpaid)
        }
        let from = YearMonth(date: now, calendar: calendar).adding(months: -lookbackMonths)
        var result = ScheduledDebit()
        for b in bills(card: card, transactions: transactions, now: now, calendar: calendar, from: from)
        where b.status != .paid {
            if b.status == .confirmed { result.confirmed += b.amount } else { result.unconfirmed += b.amount }
        }
        return result
    }
}

/// 使えるお金（BR-18）
public struct AvailableMoney: Hashable, Sendable {
    public var bankTotal: Yen
    public var cards: ScheduledDebit

    public var available: Yen { bankTotal - cards.total }
}

/// DD-BIL-03 使えるお金と資産の推移（BR-18, BR-19）
public enum AvailableMoneyCalculator {
    /// その時点より前の最新の基準点
    static func latestAnchor(for accountId: UUID, at: Date, anchors: [BalanceAnchor]) -> BalanceAnchor? {
        anchors.filter { $0.accountId == accountId && $0.at <= at }.max { $0.at < $1.at }
    }

    /// 使えるお金。now の時点で計算する
    public static func compute(accounts: [Account], anchors: [BalanceAnchor], transactions: [Transaction],
                               now: Date, calendar: Calendar) -> AvailableMoney {
        var bankTotal = 0
        var cards = ScheduledDebit()
        for a in accounts where !a.isArchived {
            let mine = transactions.filter { $0.involves(a.id) }
            let anchor = latestAnchor(for: a.id, at: now, anchors: anchors)
            switch a.kind {
            case .bank:
                bankTotal += BalanceCalculator.estimatedBalance(accountId: a.id, anchor: anchor, transactions: mine, now: now)
            case .card:
                cards = cards + CardBillCalculator.scheduled(card: a, anchor: anchor, transactions: mine,
                                                             now: now, calendar: calendar)
            }
        }
        return AvailableMoney(bankTotal: bankTotal, cards: cards)
    }

    /// 資産の推移の 1 点
    public struct Point: Hashable, Sendable, Identifiable {
        public var month: YearMonth
        /// 計算した時点（翌月 1 日 0:00。今月は今）
        public var at: Date
        public var money: AvailableMoney
        public var id: YearMonth { month }
    }

    /// 資産の推移（BR-19）。古い月から並べる
    public static func history(accounts: [Account], anchors: [BalanceAnchor], transactions: [Transaction],
                               now: Date, calendar: Calendar, maxMonths: Int = 12) -> [Point] {
        let current = YearMonth(date: now, calendar: calendar)
        let firstDate: Date? = anchors.map(\.at).min() ?? transactions.map(\.effectiveAt).min()
        guard let first = firstDate else { return [] }
        let earliest = current.adding(months: -(maxMonths - 1))
        var month = max(YearMonth(date: first, calendar: calendar), earliest)
        guard month <= current else { return [] }
        var points: [Point] = []
        while month <= current {
            let at = month == current ? now : month.next.start(in: calendar)
            // その時点で記録済みか反映済みの取引だけを使う
            let known = transactions.filter { min($0.createdAt, $0.effectiveAt) <= at }
            points.append(Point(month: month, at: at,
                                money: compute(accounts: accounts, anchors: anchors, transactions: known,
                                               now: at, calendar: calendar)))
            month = month.next
        }
        return points
    }
}
