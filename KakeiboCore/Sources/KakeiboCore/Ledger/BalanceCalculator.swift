import Foundation

/// DD-BAL-01 状態の解決
public enum StatusResolver {
    /// 予定・未済は反映日時を過ぎたら確定（BR-04, BR-09）
    public static func effectiveStatus(_ t: Transaction, now: Date) -> TransactionStatus {
        if (t.status == .scheduled || t.status == .failed) && now >= t.effectiveAt { return .confirmed }
        return t.status
    }

    /// 「未確定」の速報（BR-02, TBD-06）
    public static func isStaleProvisional(_ t: Transaction, now: Date, staleDays: Int, calendar: Calendar) -> Bool {
        t.status == .provisional && calendar.dayDifference(from: t.occurredAt, to: now) >= staleDays
    }
}

/// DD-BAL-02〜04 残高・未払い額
public enum BalanceCalculator {
    /// 推定残高（BR-07）
    public static func estimatedBalance(accountId: UUID, anchor: BalanceAnchor?, transactions: [Transaction], now: Date) -> Yen {
        var total = anchor?.amount ?? 0
        for t in transactions {
            if let a = anchor, t.effectiveAt <= a.at { continue }
            guard t.effectiveAt <= now, StatusResolver.effectiveStatus(t, now: now) == .confirmed else { continue }
            switch t.type {
            case .deposit:
                if t.accountId == accountId { total += t.amount }
            case .withdrawal, .otherDebit, .cardPayment:
                if t.accountId == accountId { total -= t.amount }
            case .transfer:
                if t.accountId == accountId { total -= t.amount }
                if t.transferAccountId == accountId { total += t.amount }
            case .cardSpend:
                break
            }
        }
        return total
    }

    /// カードの未払い額（BR-11）
    public static func cardUnpaid(cardId: UUID, anchor: BalanceAnchor?, transactions: [Transaction], now: Date) -> Yen {
        var total = anchor?.amount ?? 0
        for t in transactions {
            if let a = anchor, t.effectiveAt <= a.at { continue }
            switch t.type {
            case .cardSpend where t.accountId == cardId:
                if t.status == .provisional || t.status == .confirmed { total += t.amount }
            case .cardPayment where t.transferAccountId == cardId:
                if t.effectiveAt <= now && StatusResolver.effectiveStatus(t, now: now) == .confirmed { total -= t.amount }
            default:
                break
            }
        }
        return total
    }

    /// 次の引落予定（FR-BAL-09）
    public static func nextDebit(cardId: UUID, transactions: [Transaction], now: Date) -> Transaction? {
        transactions.filter { t in
            t.type == .cardPayment && t.transferAccountId == cardId
                && [.scheduled, .failed].contains(StatusResolver.effectiveStatus(t, now: now))
        }.min { $0.effectiveAt < $1.effectiveAt }
    }
}
