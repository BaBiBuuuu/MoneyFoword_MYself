import Foundation

/// DD-REC-01 速報と確報の照合（BR-05）
public enum ProvisionalMatcher {
    /// 照合する速報の取引。なければ nil
    public static func match(confirmed: Transaction, candidates: [Transaction],
                             spec: MailTemplate.ReconcileSpec, calendar: Calendar) -> Transaction? {
        let eligible = candidates.filter { c in
            c.type == .cardSpend && c.status == .provisional && c.templateId == spec.replaces
                && c.accountId == confirmed.accountId
                && abs(calendar.dayDifference(from: c.occurredAt, to: confirmed.occurredAt)) <= spec.dateWindowDays
                && Double(abs(c.amount - confirmed.amount)) <= Double(abs(c.amount)) * spec.amountTolerance
        }
        return eligible.min { a, b in
            let ka = (abs(a.amount - confirmed.amount), abs(calendar.dayDifference(from: a.occurredAt, to: confirmed.occurredAt)))
            let kb = (abs(b.amount - confirmed.amount), abs(calendar.dayDifference(from: b.occurredAt, to: confirmed.occurredAt)))
            if ka != kb { return ka < kb }
            if a.occurredAt != b.occurredAt { return a.occurredAt < b.occurredAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    /// 速報を確報の値で上書きする
    public static func apply(confirmed: Transaction, onto provisional: Transaction, now: Date) -> Transaction {
        var t = provisional
        t.amount = confirmed.amount
        t.amountNeedsInput = confirmed.amountNeedsInput
        t.occurredAt = confirmed.occurredAt
        if !confirmed.merchant.isEmpty {
            t.merchant = confirmed.merchant
            t.merchantNeedsInput = false
        }
        t.templateId = confirmed.templateId
        t.rawMailId = confirmed.rawMailId
        t.status = .confirmed
        t.updatedAt = now
        return t
    }
}

/// DD-REC-02 未済通知の照合（BR-09）
public enum FailedDebitMatcher {
    public static func match(spec: FailedDebitSpec, candidates: [Transaction], calendar: Calendar) -> Transaction? {
        let target = TextNormalizer.key(spec.description)
        return candidates.filter { c in
            guard c.type.isDebit, c.accountId == spec.accountId, c.amount == spec.amount,
                  calendar.isDate(c.occurredAt, inSameDayAs: spec.debitDate) else { return false }
            let label = TextNormalizer.key(c.debitLabel ?? "")
            return !label.isEmpty && (label.contains(target) || target.contains(label))
        }.max { $0.createdAt < $1.createdAt }
    }

    public static func apply(spec: FailedDebitSpec, onto debit: Transaction, now: Date) -> Transaction {
        var t = debit
        t.status = .failed
        t.occurredAt = spec.redebitDate
        t.effectiveAt = spec.redebitDate
        t.updatedAt = now
        return t
    }
}

/// DD-REC-03 内容名の学習（BR-06）
public enum DebitLabelLearner {
    /// 学習したカード。学習不要なら nil
    public static func learn(label: String, card: Account) -> Account? {
        let normalized = TextNormalizer.normalize(label)
        let k = TextNormalizer.key(normalized)
        guard !k.isEmpty, !card.debitLabels.contains(where: { TextNormalizer.key($0) == k }) else { return nil }
        var c = card
        c.debitLabels.append(normalized)
        return c
    }
}
