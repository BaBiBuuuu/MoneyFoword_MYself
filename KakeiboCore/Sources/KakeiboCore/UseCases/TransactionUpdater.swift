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

public enum UpdateError: Error, Equatable, Sendable {
    case notFound
    case invalid(String)
}

/// DD-UPD-01 取引の更新
public struct TransactionUpdater: Sendable {
    public let store: LedgerStore
    public let clock: Clock
    public let makeId: @Sendable () -> UUID

    public init(store: LedgerStore, clock: Clock, makeId: @escaping @Sendable () -> UUID = { UUID() }) {
        self.store = store
        self.clock = clock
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
        guard var t = try await store.transaction(id: transactionId) else { throw UpdateError.notFound }
        t.categoryId = categoryId
        t.updatedAt = clock.now
        var c = ChangeSet()
        c.upsertTransactions = [t]
        try await store.commit(c)
    }

    /// 手入力の追加・編集（FR-TRX-01, 02）
    @discardableResult
    public func save(_ draft: TransactionDraft) async throws -> Transaction {
        let t = try await apply(draft)
        var c = ChangeSet()
        c.upsertTransactions = [t]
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
}
