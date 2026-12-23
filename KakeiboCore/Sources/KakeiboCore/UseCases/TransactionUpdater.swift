import Foundation

/// 手入力・編集画面の入力値
public struct TransactionDraft: Equatable, Sendable {
    public var id: UUID?
    public var date: Date
    public var amount: Yen
    public var type: TransactionType
    public var accountId: UUID?
    public var transferAccountId: UUID?
    public var merchant: String
    public var categoryId: UUID?
    public var tagIds: [UUID]
    public var memo: String
    public var excluded: Bool

    public init(id: UUID? = nil, date: Date, amount: Yen, type: TransactionType, accountId: UUID? = nil,
                transferAccountId: UUID? = nil, merchant: String = "", categoryId: UUID? = nil,
                tagIds: [UUID] = [], memo: String = "", excluded: Bool = false) {
        self.id = id
        self.date = date
        self.amount = amount
        self.type = type
        self.accountId = accountId
        self.transferAccountId = transferAccountId
        self.merchant = merchant
        self.categoryId = categoryId
        self.tagIds = tagIds
        self.memo = memo
        self.excluded = excluded
    }

    public init(_ t: Transaction) {
        self.init(id: t.id, date: t.occurredAt, amount: t.amount, type: t.type, accountId: t.accountId,
                  transferAccountId: t.transferAccountId, merchant: t.merchant, categoryId: t.categoryId,
                  tagIds: t.tagIds, memo: t.memo, excluded: t.excluded)
    }
}

public enum UpdateError: Error, Equatable, Sendable, LocalizedError {
    case notFound
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .notFound: return "見つかりませんでした"
        case .invalid(let m): return m
        }
    }
}

/// DD-UPD-01 取引の更新
public struct TransactionUpdater: Sendable {
    public let store: LedgerStore
    public let clock: Clock
    /// 店名がないときにテンプレートが入れる決まり文句（「出金」など）。店名のルールにしない
    public let genericMerchants: Set<String>
    public let makeId: @Sendable () -> UUID

    public init(store: LedgerStore, clock: Clock, genericMerchants: Set<String> = [],
                makeId: @escaping @Sendable () -> UUID = { UUID() }) {
        self.store = store
        self.clock = clock
        self.genericMerchants = genericMerchants
        self.makeId = makeId
    }

    /// 手入力の反映日時（BR-13, DD-BLD-04）
    public func manualEffectiveAt(for date: Date) -> Date {
        let cal = clock.calendar
        let now = clock.now
        if cal.isDate(date, inSameDayAs: now) { return now }
        return cal.date(byAdding: .hour, value: 12, to: cal.startOfDay(for: date)) ?? date
    }

    /// 通知のテキスト入力（FR-NTF-02, 05, 06）
    @discardableResult
    public func applyNoteInput(transactionId: UUID, text: String) async throws -> Transaction {
        guard var t = try await store.transaction(id: transactionId) else { throw UpdateError.notFound }
        let input = NoteInputParser.parse(text, needsAmount: t.amountNeedsInput, needsMerchant: t.merchantNeedsInput)
        var changes = ChangeSet()
        if let a = input.amount {
            t.amount = a
            t.amountNeedsInput = false
        }
        if let m = input.merchant, !m.isEmpty {
            t.merchant = m
            t.merchantNeedsInput = false
        }
        if let memo = input.memo {
            t.memo = t.memo.isEmpty ? memo : t.memo + "\n" + memo
        }
        if !input.tags.isEmpty {
            var existing = try await store.tags()
            for name in input.tags {
                let k = TextNormalizer.key(name)
                let tag: Tag
                if let found = existing.first(where: { TextNormalizer.key($0.name) == k }) {
                    tag = found
                } else {
                    tag = Tag(id: makeId(), name: name)
                    existing.append(tag)
                    changes.upsertTags.append(tag)
                }
                if !t.tagIds.contains(tag.id) { t.tagIds.append(tag.id) }
            }
        }
        t.updatedAt = clock.now
        changes.upsertTransactions = [t]
        try await store.commit(changes)
        return t
    }

    /// カテゴリの変更（FR-NTF-03）
    public func setCategory(transactionId: UUID, categoryId: UUID?) async throws {
        guard let before = try await store.transaction(id: transactionId) else { throw UpdateError.notFound }
        var t = before
        t.categoryId = categoryId
        t.updatedAt = clock.now
        var c = ChangeSet()
        c.upsertTransactions = [t]
        if let rule = try await learnedRule(before: before, after: t) { c.upsertMerchantRules = [rule] }
        try await store.commit(c)
    }

    /// 自動で取り込んだ取引のカテゴリを変えたとき、その店名のルールを作る（FR-CAT-06, DD-CLS-02）
    private func learnedRule(before: Transaction, after: Transaction) async throws -> MerchantRule? {
        guard before.rawMailId != nil, before.categoryId != after.categoryId else { return nil }
        return MerchantRuleLearner.learn(before: before, type: after.type, categoryId: after.categoryId,
                                         rules: try await store.merchantRules(), categories: try await store.categories(),
                                         genericMerchants: genericMerchants, now: clock.now, makeId: makeId)
    }

    /// 手入力の追加・編集（FR-TRX-01, 02）
    @discardableResult
    public func save(_ draft: TransactionDraft) async throws -> Transaction {
        var before: Transaction?
        if let id = draft.id { before = try await store.transaction(id: id) }
        let t = try await apply(draft)
        var c = ChangeSet()
        c.upsertTransactions = [t]
        if let before, let rule = try await learnedRule(before: before, after: t) { c.upsertMerchantRules = [rule] }
        try await store.commit(c)
        return t
    }

    /// 下書きを取引にする（保存はしない）
    private func apply(_ draft: TransactionDraft, rawMailId: UUID? = nil) async throws -> Transaction {
        if draft.type == .transfer && (draft.accountId == nil || draft.transferAccountId == nil) {
            throw UpdateError.invalid("振替には振替元と振替先が必要です")
        }
        let now = clock.now
        var t: Transaction
        if let id = draft.id, let existing = try await store.transaction(id: id) {
            t = existing
            if !clock.calendar.isDate(existing.occurredAt, inSameDayAs: draft.date) {
                t.effectiveAt = manualEffectiveAt(for: draft.date)
            }
            t.occurredAt = draft.date.flooredToSecond
        } else {
            let eff = manualEffectiveAt(for: draft.date)
            t = Transaction(id: draft.id ?? makeId(), occurredAt: draft.date.flooredToSecond, effectiveAt: eff,
                            amount: draft.amount, type: draft.type, status: .confirmed,
                            createdAt: now, updatedAt: now)
        }
        if let rawMailId { t.rawMailId = rawMailId }
        t.amount = draft.amount
        t.amountNeedsInput = false
        t.type = draft.type
        t.accountId = draft.accountId
        t.transferAccountId = (draft.type == .transfer || draft.type == .cardPayment) ? draft.transferAccountId : nil
        t.merchant = draft.merchant
        t.merchantNeedsInput = draft.merchant.isEmpty && t.rawMailId != nil && draft.type == .cardSpend
        t.categoryId = draft.categoryId
        t.tagIds = draft.tagIds
        t.memo = draft.memo
        t.excluded = draft.excluded
        t.updatedAt = now
        return t
    }

    /// 削除（DR-03）。取込ログは残し、取引との結び付きだけ外す
    public func delete(transactionId: UUID) async throws {
        guard let t = try await store.transaction(id: transactionId) else { throw UpdateError.notFound }
        var c = ChangeSet()
        c.deleteTransactionIds = [t.id]
        if let rid = t.rawMailId, var raw = try await store.rawMail(id: rid), raw.transactionId == t.id {
            raw.transactionId = nil
            c.upsertRawMails = [raw]
        }
        try await store.commit(c)
    }

    /// 入金・即時出金を振替にする（FR-TRX-05）
    public func convertToTransfer(transactionId: UUID, counterAccountId: UUID) async throws {
        guard var t = try await store.transaction(id: transactionId) else { throw UpdateError.notFound }
        switch t.type {
        case .deposit:
            t.transferAccountId = t.accountId
            t.accountId = counterAccountId
        case .withdrawal:
            t.transferAccountId = counterAccountId
        default:
            throw UpdateError.invalid("入金・出金だけを振替にできます")
        }
        t.type = .transfer
        t.updatedAt = clock.now
        var c = ChangeSet()
        c.upsertTransactions = [t]
        try await store.commit(c)
    }

    /// その他の引落をカード代金にし、内容名を学習する（FR-BAL-06, BR-06）
    public func reclassifyDebit(transactionId: UUID, asCardPaymentOf cardId: UUID) async throws {
        guard var t = try await store.transaction(id: transactionId), t.type.isDebit else { throw UpdateError.notFound }
        guard let card = try await store.accounts().first(where: { $0.id == cardId && $0.kind == .card }) else {
            throw UpdateError.invalid("カードが見つかりません")
        }
        t.type = .cardPayment
        t.transferAccountId = card.id
        t.categoryId = DefaultCategories.id(forKey: DefaultCategories.cardPaymentKey)
        t.updatedAt = clock.now
        var c = ChangeSet()
        c.upsertTransactions = [t]
        if let label = t.debitLabel, let learned = DebitLabelLearner.learn(label: label, card: card) {
            c.upsertAccounts = [learned]
        }
        try await store.commit(c)
    }

    /// カード代金をその他の引落に戻す（学習した内容名は消さない）
    public func reclassifyDebitAsOther(transactionId: UUID) async throws {
        guard var t = try await store.transaction(id: transactionId), t.type.isDebit else { throw UpdateError.notFound }
        t.type = .otherDebit
        t.transferAccountId = nil
        t.categoryId = DefaultCategories.id(forKey: DefaultCategories.uncategorizedKey)
        t.updatedAt = clock.now
        var c = ChangeSet()
        c.upsertTransactions = [t]
        try await store.commit(c)
    }

    /// 残高補正・初期残高（FR-BAL-03, BR-08）
    @discardableResult
    public func addAnchor(accountId: UUID, amount: Yen) async throws -> BalanceAnchor {
        let a = BalanceAnchor(id: makeId(), accountId: accountId, at: clock.now, amount: amount)
        var c = ChangeSet()
        c.insertAnchors = [a]
        try await store.commit(c)
        return a
    }

    /// 未解析トレイのメールから取引を作る（FR-IMP-14）
    @discardableResult
    public func createFromRawMail(rawMailId: UUID, draft: TransactionDraft) async throws -> Transaction {
        guard var raw = try await store.rawMail(id: rawMailId) else { throw UpdateError.notFound }
        var d = draft
        d.id = nil
        let t = try await apply(d, rawMailId: raw.id)
        raw.isResolved = true
        raw.transactionId = t.id
        var c = ChangeSet()
        c.upsertTransactions = [t]
        c.upsertRawMails = [raw]
        try await store.commit(c)
        return t
    }

    /// 未解析トレイのメールを破棄する（ログは残す）
    public func discardRawMail(rawMailId: UUID) async throws {
        guard var raw = try await store.rawMail(id: rawMailId) else { throw UpdateError.notFound }
        raw.isResolved = true
        var c = ChangeSet()
        c.upsertRawMails = [raw]
        try await store.commit(c)
    }

    /// 口座・カードの保存
    public func saveAccount(_ account: Account) async throws {
        var c = ChangeSet()
        c.upsertAccounts = [account]
        try await store.commit(c)
    }

    /// DD-UPD-04 口座を別の口座にまとめる（FR-BAL-17）。
    /// 取引・引落口座の指定・メール上の名前・発信元をまとめ先に移し、元の口座はアーカイブする。
    /// まとめ先に締め日・引落口座がなければ元の口座のものを使う。残高の補正は移さない
    public func mergeAccount(sourceId: UUID, into targetId: UUID) async throws {
        guard sourceId != targetId else { throw UpdateError.invalid("同じ口座にはまとめられません") }
        let accounts = try await store.accounts()
        guard var source = accounts.first(where: { $0.id == sourceId }),
              var target = accounts.first(where: { $0.id == targetId }) else { throw UpdateError.notFound }
        guard source.kind == target.kind else { throw UpdateError.invalid("銀行とカードはまとめられません") }
        func union(_ a: [String], _ b: [String]) -> [String] {
            var out = a
            for x in b where !out.contains(where: { TextNormalizer.key($0) == TextNormalizer.key(x) }) { out.append(x) }
            return out
        }
        target.issuerKey = target.issuerKey ?? source.issuerKey
        target.mailAliases = union(target.mailAliases, source.mailAliases)
        target.debitLabels = union(target.debitLabels, source.debitLabels)
        target.billing = target.billing ?? source.billing
        target.debitAccountId = target.debitAccountId ?? source.debitAccountId
        target.isArchived = false
        source.mailAliases = []
        source.isArchived = true
        var c = ChangeSet()
        c.upsertAccounts = [target, source] + accounts.filter { $0.debitAccountId == sourceId && $0.id != targetId }.map {
            var a = $0
            a.debitAccountId = targetId
            return a
        }
        c.upsertTransactions = try await store.transactions(.all).filter { $0.involves(sourceId) }.map {
            var t = $0
            if t.accountId == sourceId { t.accountId = targetId }
            if t.transferAccountId == sourceId { t.transferAccountId = targetId }
            t.updatedAt = clock.now
            return t
        }
        c.upsertFixedCosts = try await store.fixedCosts().filter { $0.accountId == sourceId }.map {
            var f = $0
            f.accountId = targetId
            return f
        }
        try await store.commit(c)
    }

    // MARK: 店名のルール（FR-CAT-05）

    /// 店名のルールの追加・変更。同じ店名・同じ一致のしかたのルールがほかにあれば置き換える
    public func saveMerchantRule(_ rule: MerchantRule) async throws {
        var r = rule
        r.pattern = TextNormalizer.normalize(rule.pattern)
        let k = TextNormalizer.key(r.pattern)
        guard !k.isEmpty else { throw UpdateError.invalid("お店の名前を入れてください") }
        r.updatedAt = clock.now
        var c = ChangeSet()
        c.upsertMerchantRules = [r]
        c.deleteMerchantRuleIds = try await store.merchantRules()
            .filter { $0.id != r.id && $0.match == r.match && TextNormalizer.key($0.pattern) == k }.map(\.id)
        try await store.commit(c)
    }

    public func deleteMerchantRule(id: UUID) async throws {
        var c = ChangeSet()
        c.deleteMerchantRuleIds = [id]
        try await store.commit(c)
    }

    // MARK: 毎月決まった支払い（FR-FIX-01）

    /// 毎月の支払いの追加・変更。記録済みの取引は変えず、次に記録する分から変わる
    public func saveFixedCost(_ cost: FixedCost) async throws {
        var f = cost
        f.name = cost.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !f.name.isEmpty else { throw UpdateError.invalid("名前を入れてください") }
        guard f.amount > 0 else { throw UpdateError.invalid("金額を入れてください") }
        guard (1...31).contains(f.day) else { throw UpdateError.invalid("支払う日は 1〜31 で入れてください") }
        // 編集中に記録が進んでいても、記録済みの月を戻さない
        if let saved = try await store.fixedCosts().first(where: { $0.id == f.id }) { f.recordedThrough = saved.recordedThrough }
        var c = ChangeSet()
        c.upsertFixedCosts = [f]
        try await store.commit(c)
    }

    /// 毎月の支払いをやめる。記録済みの取引は残す
    public func deleteFixedCost(id: UUID) async throws {
        var c = ChangeSet()
        c.deleteFixedCostIds = [id]
        try await store.commit(c)
    }

    /// 予算の保存・削除
    public func saveBudget(_ budget: Budget) async throws {
        var c = ChangeSet()
        c.upsertBudgets = [budget]
        try await store.commit(c)
    }

    public func deleteBudget(id: UUID) async throws {
        var c = ChangeSet()
        c.deleteBudgetIds = [id]
        try await store.commit(c)
    }

    /// タグの名前を変える（FR-CAT-03）
    public func renameTag(id: UUID, name: String) async throws {
        let n = TextNormalizer.normalize(name)
        guard !n.isEmpty else { throw UpdateError.invalid("タグの名前を入れてください") }
        let tags = try await store.tags()
        guard var tag = tags.first(where: { $0.id == id }) else { throw UpdateError.notFound }
        if tags.contains(where: { $0.id != id && TextNormalizer.key($0.name) == TextNormalizer.key(n) }) {
            throw UpdateError.invalid("同じ名前のタグがあります")
        }
        tag.name = n
        var c = ChangeSet()
        c.upsertTags = [tag]
        try await store.commit(c)
    }

    /// タグを消し、付いていた取引から外す（FR-CAT-03）
    public func deleteTag(id: UUID) async throws {
        var c = ChangeSet()
        c.deleteTagIds = [id]
        c.upsertTransactions = try await store.transactions(.all)
            .filter { $0.tagIds.contains(id) }
            .map { var t = $0; t.tagIds.removeAll { $0 == id }; t.updatedAt = clock.now; return t }
        try await store.commit(c)
    }

    /// タグの追加
    @discardableResult
    public func addTag(name: String) async throws -> Tag {
        let n = TextNormalizer.normalize(name)
        if let found = try await store.tags().first(where: { TextNormalizer.key($0.name) == TextNormalizer.key(n) }) {
            return found
        }
        let tag = Tag(id: makeId(), name: n)
        var c = ChangeSet()
        c.upsertTags = [tag]
        try await store.commit(c)
        return tag
    }

    // MARK: カードの請求（FR-BAL-14, FR-BAL-15）

    private func billingCard(_ cardId: UUID) async throws -> (Account, CardBilling) {
        guard let card = try await store.accounts().first(where: { $0.id == cardId }), card.kind == .card else {
            throw UpdateError.notFound
        }
        guard let billing = card.billing else { throw UpdateError.invalid("カードの締め日と引落日を設定してください") }
        return (card, billing)
    }

    /// 確定した請求額を入れる。その請求のカード代金があれば直し、なければ引落口座から作る（FR-BAL-14）
    @discardableResult
    public func setCardBillAmount(cardId: UUID, dueMonth: YearMonth, amount: Yen, debitDate: Date? = nil) async throws -> Transaction {
        guard amount >= 0 else { throw UpdateError.invalid("金額は 0 以上で入れてください") }
        let (card, billing) = try await billingCard(cardId)
        let cal = clock.calendar
        let now = clock.now
        let period = BillingSchedule.period(dueMonth: dueMonth, billing: billing, calendar: cal)
        let date = cal.startOfDay(for: debitDate ?? period.dueDate)
        guard abs(cal.dayDifference(from: period.dueDate, to: date)) <= CardBillCalculator.matchWindowDays else {
            throw UpdateError.invalid("引落日は引落予定日の前後 \(CardBillCalculator.matchWindowDays) 日以内で入れてください")
        }
        let window = CardBillCalculator.matchWindowDays + 1
        let nearby = try await store.transactions(TransactionQuery(
            occurredFrom: cal.date(byAdding: .day, value: -window - 31, to: period.dueDate),
            occurredTo: cal.date(byAdding: .day, value: window + 31, to: period.dueDate),
            accountIds: [cardId], types: [.cardPayment]))
        let existing = nearby.filter {
            $0.transferAccountId == cardId
                && CardBillCalculator.dueMonth(of: $0, billing: billing, calendar: cal) == dueMonth
        }.min { $0.createdAt < $1.createdAt }

        var t: Transaction
        if let e = existing {
            t = e
        } else {
            guard let bank = card.debitAccountId else { throw UpdateError.invalid("カードの引落口座を設定してください") }
            let category = try await store.categories().category(key: DefaultCategories.cardPaymentKey)?.id
            let label = card.debitLabels.first
            t = Transaction(id: makeId(), occurredAt: date, effectiveAt: date, amount: amount, type: .cardPayment,
                            status: .scheduled, accountId: bank, transferAccountId: cardId,
                            merchant: label ?? card.name, debitLabel: label, categoryId: category,
                            createdAt: now, updatedAt: now)
        }
        t.amount = amount
        t.amountNeedsInput = false
        t.occurredAt = date
        t.effectiveAt = date
        if t.status == .failed || t.status == .confirmed { t.status = .scheduled }
        t.updatedAt = now
        var c = ChangeSet()
        c.upsertTransactions = [t]
        try await store.commit(c)
        return t
    }

    /// メールで届かなかった支出をその請求に足す（FR-BAL-15）。既定では家計簿の支出に入れない
    @discardableResult
    public func addCardShortfall(cardId: UUID, dueMonth: YearMonth, amount: Yen, countAsExpense: Bool = false,
                                 memo: String = "") async throws -> Transaction {
        guard amount > 0 else { throw UpdateError.invalid("金額を入れてください") }
        let (_, billing) = try await billingCard(cardId)
        let cal = clock.calendar
        let now = clock.now
        let period = BillingSchedule.period(dueMonth: dueMonth, billing: billing, calendar: cal)
        // 利用期間の中の日時にする（今が期間内なら今、そうでなければ最終日の 12:00）
        let occurredAt: Date
        if now >= period.start && now < period.end {
            occurredAt = now
        } else {
            let lastDay = cal.date(byAdding: .day, value: -1, to: period.end) ?? period.start
            occurredAt = cal.date(byAdding: .hour, value: 12, to: lastDay) ?? lastDay
        }
        let category = try await store.categories().category(key: DefaultCategories.uncategorizedKey)?.id
        let t = Transaction(id: makeId(), occurredAt: occurredAt, effectiveAt: manualEffectiveAt(for: occurredAt),
                            amount: amount, type: .cardSpend, status: .confirmed, accountId: cardId,
                            merchant: Self.shortfallMerchant, categoryId: category, memo: memo,
                            excluded: !countAsExpense, createdAt: now, updatedAt: now)
        var c = ChangeSet()
        c.upsertTransactions = [t]
        try await store.commit(c)
        return t
    }

    /// FR-BAL-15 で足した支出の店名
    public static let shortfallMerchant = "メールで届かなかった分"
}
