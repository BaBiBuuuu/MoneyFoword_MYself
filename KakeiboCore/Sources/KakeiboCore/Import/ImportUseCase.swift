import Foundation

/// DD-IMP-03 取込の結果
public enum ImportOutcome: Equatable, Sendable {
    case recorded(transactionId: UUID, summary: String, needsInput: Bool)
    case reconciled(transactionId: UUID, summary: String)
    case debitFailed(transactionId: UUID, summary: String)
    case duplicate
    case ignored
    case failed(reason: ParseFailure)

    /// App Intent が返す文字列（IF-01）
    public var message: String {
        switch self {
        case .recorded(_, let s, let needsInput):
            return needsInput ? "記録しました（金額・店名を入力してください）: \(s)" : "記録しました: \(s)"
        case .reconciled(_, let s): return "確定しました: \(s)"
        case .debitFailed(_, let s): return "引落未済を記録しました: \(s)"
        case .duplicate: return "取込済みのメールです"
        case .ignored: return "対象外のメールです"
        case .failed(.emptyBody): return "メールの中身が空でした。未解析トレイを確認してください"
        case .failed(.storeError): return "保存できませんでした。未解析トレイになければ、次にアプリを開いたときに取り込みます"
        case .failed: return "解析できませんでした。未解析トレイを確認してください"
        }
    }

    public var transactionId: UUID? {
        switch self {
        case .recorded(let id, _, _), .reconciled(let id, _), .debitFailed(let id, _): return id
        default: return nil
        }
    }
}

/// DD-IMP-01 取込ユースケース
public struct ImportUseCase: Sendable {
    public let store: LedgerStore
    public let notifier: Notifier
    public let clock: Clock
    public let catalog: TemplateCatalog?
    public let settings: @Sendable () -> CoreSettings
    public let makeId: @Sendable () -> UUID

    public init(store: LedgerStore, notifier: Notifier, clock: Clock, catalog: TemplateCatalog?,
                settings: @escaping @Sendable () -> CoreSettings = { CoreSettings() },
                makeId: @escaping @Sendable () -> UUID = { UUID() }) {
        self.store = store
        self.notifier = notifier
        self.clock = clock
        self.catalog = catalog
        self.settings = settings
        self.makeId = makeId
    }

    public func execute(_ mail: MailInput) async -> ImportOutcome {
        switch MailBatch.split(mail) {
        case .single:
            return await executeSingle(mail, part: nil)
        case .unsplittable(let count):
            return await failOne(mail, part: nil, templateId: nil, reason: .unsplittableBatch(count))
        case .items(let items):
            return await executeBatch(items)
        }
    }

    /// DD-IMP-05 記録しなかった（対象外・未解析）メールを、今の解析でもう一度読む（FR-IMP-24）。
    /// 元のメールは残して処理済みにする。同じメールを 2 回読んでも二重に記録しない
    public func reread(rawMailId: UUID) async -> ImportOutcome {
        let found: RawMail?
        do { found = try await store.rawMail(id: rawMailId) } catch { return .failed(reason: .storeError("\(error)")) }
        guard var raw = found, raw.result != .success, let body = raw.body else { return .failed(reason: .notRereadable) }
        let mail = MailInput(body: body, subject: raw.subject, sender: raw.sender, receivedAt: raw.receivedAt)
        let part = "reread " + raw.id.uuidString
        // まとめて届いた中で内容が見つからなかったメール。本文には全員分がつながっているので、
        // もう記録してある分を除いて、残っている分だけを記録する
        let fromBatch = raw.failureReason?.contains("通まとめて届いたメール") ?? false
        let outcome: ImportOutcome
        switch MailBatch.split(mail) {
        case .single: outcome = await executeSingle(mail, part: part, skipExisting: fromBatch)
        case .unsplittable(let count): outcome = await failOne(mail, part: part, templateId: nil, reason: .unsplittableBatch(count))
        case .items(let items): outcome = await executeBatch(items)
        }
        if case .failed(.storeError) = outcome { return outcome }
        // 新しく記録できたものがなければ、未解析のまま残す
        if fromBatch, outcome == .duplicate { return outcome }
        raw.isResolved = true
        var c = ChangeSet()
        c.upsertRawMails = [raw]
        try? await store.commit(c)
        return outcome
    }

    /// 1 通として渡ったメールを取り込む。本文に同じ種類の利用が何件も入っていれば、全部記録する（DD-IMP-04）
    private func executeSingle(_ mail: MailInput, part: String?, skipExisting: Bool = false) async -> ImportOutcome {
        var outcomes = [await executeOne(mail, part: part, skipExisting: skipExisting)]
        if let catalog, ForwardedMail.unwrap(mail) == nil,
           case .parsed(let first) = TemplateEngine.parse(mail, catalog: catalog),
           TemplateEngine.hasDateInBody(first.template) {
            var view = mail
            view.body = TemplateEngine.remainder(after: first, catalog: catalog)
            var n = 2
            while n <= 30, case .parsed(let next) = TemplateEngine.parse(view, catalog: catalog),
                  next.template.id == first.template.id {
                // 差出人が 1 人分しかないので、日時も金額も同じものは同じ利用の繰り返しとみなす
                outcomes.append(await executeOne(mail, part: [part, "#\(n)"].compactMap { $0 }.joined(separator: " "),
                                                 reading: view, skipExisting: true))
                view.body = TemplateEngine.remainder(after: next, catalog: catalog)
                n += 1
            }
        }
        return Self.notable(outcomes)
    }

    /// 何通分かの結果を代表する 1 つ。対象外・重複でない最初のもの
    private static func notable(_ outcomes: [ImportOutcome]) -> ImportOutcome {
        outcomes.first { $0 != .ignored && $0 != .duplicate } ?? outcomes.first ?? .ignored
    }

    /// DD-IMP-04 まとめて渡ったメールを 1 通ずつ取り込む。本文は差出人と同じ順につながっているので、
    /// 1 通読むたびに、その分を除いた残りから次の 1 通を読む
    private func executeBatch(_ items: [MailInput]) async -> ImportOutcome {
        var outcomes: [ImportOutcome] = []
        var rest = TextNormalizer.normalize(items.first?.body ?? "")
        for (i, item) in items.enumerated() {
            let part = "\(i + 1)/\(items.count) \(item.subject)"
            if let catalog, case .parsed(let whole) = TemplateEngine.parse(item, catalog: catalog) {
                var view = item
                view.body = rest
                if case .parsed(let p) = TemplateEngine.parse(view, catalog: catalog), p.template.id == whole.template.id {
                    outcomes.append(await executeOne(item, part: part, reading: view))
                    rest = TemplateEngine.remainder(after: p, catalog: catalog)
                } else {
                    // 残りの本文にこの 1 通の内容がない
                    outcomes.append(await failOne(item, part: part, templateId: whole.template.id,
                                                  reason: .ambiguousBatch(items.count)))
                }
                continue
            }
            outcomes.append(await executeOne(item, part: part))
        }
        return Self.notable(outcomes)
    }

    /// 取込ログを失敗として残す（重複なら何もしない）
    private func failOne(_ mail: MailInput, part: String?, templateId: String?, reason: ParseFailure) async -> ImportOutcome {
        let hash = MailHasher.hash(mail, part: part)
        do {
            if try await store.rawMailExists(contentHash: hash) { return .duplicate }
        } catch {
            return .failed(reason: .storeError("\(error)"))
        }
        let raw = RawMail(id: makeId(), sender: mail.sender, subject: mail.subject, body: mail.body,
                          receivedAt: mail.receivedAt, contentHash: hash, result: .failed)
        return await saveFailure(raw, templateId: templateId, reason: reason)
    }

    /// reading: まとめて渡った本文のうち、この 1 通として読む部分。重複の判定と保存には元の `mail` を使う。
    /// skipExisting: 同じ種類・口座・日時・金額の取引がもうあれば、何も残さず重複とする
    private func executeOne(_ mail: MailInput, part: String?, reading: MailInput? = nil,
                            skipExisting: Bool = false) async -> ImportOutcome {
        let hash = MailHasher.hash(mail, part: part)
        do {
            if try await store.rawMailExists(contentHash: hash) { return .duplicate }
        } catch {
            return .failed(reason: .storeError("\(error)"))
        }
        let rawId = makeId()
        var raw = RawMail(id: rawId, sender: mail.sender, subject: mail.subject, body: mail.body,
                          receivedAt: mail.receivedAt, contentHash: hash, result: .success)

        guard let catalog else {
            return await saveFailure(raw, templateId: nil, reason: .catalogUnavailable)
        }

        let parsed: ParsedMail
        switch TemplateEngine.parse(reading ?? mail, catalog: catalog) {
        case .notApplicable:
            raw.result = .ignored
            return await saveIgnored(raw)
        case .ignored(let templateId):
            raw.result = .ignored
            raw.templateId = templateId
            return await saveIgnored(raw)
        case .failed(let templateId, let reason):
            return await saveFailure(raw, templateId: templateId, reason: reason)
        case .parsed(let p):
            parsed = p
        }
        raw.templateId = parsed.template.id

        do {
            let accounts = try await store.accounts()
            let categories = try await store.categories()
            let rules = try await store.merchantRules()
            let now = clock.now
            let context = BuildContext(accounts: accounts, categories: categories, now: now,
                                       calendar: clock.calendar, rawMailId: rawId, merchantRules: rules,
                                       makeId: makeId)
            guard let plan = TransactionBuilder.build(parsed, context: context) else {
                return await saveFailure(raw, templateId: parsed.template.id, reason: .missingField("record"))
            }

            var changes = ChangeSet()
            let tx: Transaction
            var kind = 0 // 0: recorded, 1: reconciled, 2: debitFailed
            switch plan {
            case .insert(let t, let accountChanges):
                if skipExisting, try await hasSameTransaction(t, forwarded: true) { return .duplicate }
                // DD-PAR-08 転送されたメールと元のメールが両方届くことがある。どちらかが転送で、
                // 同じテンプレート・口座・利用日時（分まで）・金額の取引がすでにあれば、二重にしない
                if try await hasSameTransaction(t, forwarded: ForwardedMail.unwrap(mail) != nil) {
                    raw.result = .ignored
                    raw.failureReason = "転送されたメールと元のメールで、同じ取引がもう記録されています"
                    if case .failed(let reason) = await saveIgnored(raw) { return .failed(reason: reason) }
                    return .duplicate
                }
                changes.upsertAccounts = accountChanges
                tx = try await mergeManualCardPayment(t, now: now)
            case .reconcileProvisional(let t, let spec, let accountChanges):
                changes.upsertAccounts = accountChanges
                let cal = clock.calendar
                let day = cal.startOfDay(for: t.occurredAt)
                let from = cal.date(byAdding: .day, value: -spec.dateWindowDays, to: day) ?? day
                let to = cal.date(byAdding: .day, value: spec.dateWindowDays + 1, to: day) ?? day
                let candidates = try await store.transactions(TransactionQuery(
                    occurredFrom: from, occurredTo: to, accountIds: t.accountId.map { Set([$0]) },
                    types: [.cardSpend], statuses: [.provisional], templateIds: [spec.replaces]))
                if let hit = ProvisionalMatcher.match(confirmed: t, candidates: candidates, spec: spec, calendar: cal) {
                    tx = ProvisionalMatcher.apply(confirmed: t, onto: hit, now: now)
                    kind = 1
                } else {
                    tx = t
                }
            case .markDebitFailed(let spec, let accountChanges):
                changes.upsertAccounts = accountChanges
                let cal = clock.calendar
                let day = cal.startOfDay(for: spec.debitDate)
                let candidates = try await store.transactions(TransactionQuery(
                    occurredFrom: day, occurredTo: cal.date(byAdding: .day, value: 1, to: day),
                    accountIds: [spec.accountId], types: [.cardPayment, .otherDebit]))
                guard let hit = FailedDebitMatcher.match(spec: spec, candidates: candidates, calendar: cal) else {
                    return await saveFailure(raw, templateId: parsed.template.id, reason: .noMatchingDebit)
                }
                tx = FailedDebitMatcher.apply(spec: spec, onto: hit, now: now)
                kind = 2
            }

            raw.transactionId = tx.id
            changes.upsertRawMails = [raw]
            changes.upsertTransactions = [tx]
            try await store.commit(changes)

            // 通知
            let allAccounts = accounts.filter { a in !changes.upsertAccounts.contains { $0.id == a.id } } + changes.upsertAccounts
            let accountName = allAccounts.first { $0.id == tx.accountId }?.name ?? parsed.issuer.defaultAccountName
            let settings = self.settings()
            let summary = NoticeFormatter.summary(tx, accountName: accountName)
            switch kind {
            case 1:
                await notifier.notifyRecorded(NoticeFormatter.recorded(
                    tx, accountName: accountName, categories: categories,
                    showAmount: settings.showAmountInNotification, reconciled: true))
            case 2:
                break
            default:
                await notifier.notifyRecorded(NoticeFormatter.recorded(
                    tx, accountName: accountName, categories: categories,
                    showAmount: settings.showAmountInNotification))
            }

            // 予算通知（失敗しても取込は成功のまま）
            if tx.type.isExpense {
                await evaluateBudgets(at: tx.occurredAt, categories: categories)
            }

            switch kind {
            case 1: return .reconciled(transactionId: tx.id, summary: summary)
            case 2:
                let f = DateFormatter()
                f.calendar = clock.calendar
                f.timeZone = clock.calendar.timeZone
                f.dateFormat = "M/d"
                return .debitFailed(transactionId: tx.id, summary: summary + "（再引落 \(f.string(from: tx.effectiveAt))）")
            default:
                return .recorded(transactionId: tx.id, summary: summary, needsInput: tx.needsInput)
            }
        } catch {
            return await saveFailure(raw, templateId: parsed.template.id, reason: .storeError("\(error)"))
        }
    }

    /// 事前通知のカード代金が、手入力した請求額（FR-BAL-14）と同じ引落なら、それを通知の値で直す（BR-17）
    private func mergeManualCardPayment(_ t: Transaction, now: Date) async throws -> Transaction {
        guard t.type == .cardPayment, let cardId = t.transferAccountId else { return t }
        let cal = clock.calendar
        let day = cal.startOfDay(for: t.occurredAt)
        let window = CardBillCalculator.matchWindowDays
        let candidates = try await store.transactions(TransactionQuery(
            occurredFrom: cal.date(byAdding: .day, value: -window, to: day),
            occurredTo: cal.date(byAdding: .day, value: window + 1, to: day),
            accountIds: [cardId], types: [.cardPayment]))
        guard let manual = ManualCardPaymentMatcher.match(notice: t, candidates: candidates, calendar: cal) else { return t }
        return ManualCardPaymentMatcher.apply(notice: t, onto: manual, now: now)
    }

    /// 同じテンプレート・口座・利用日時（分まで）・金額の取引があるか。
    /// 今のメールが転送でなければ、すでにある取引のほうが転送されたメールから作られたものに限る
    private func hasSameTransaction(_ t: Transaction, forwarded: Bool) async throws -> Bool {
        guard let templateId = t.templateId else { return false }
        let from = t.occurredAt
        let found = try await store.transactions(TransactionQuery(
            occurredFrom: from, occurredTo: from.addingTimeInterval(60),
            accountIds: t.accountId.map { Set([$0]) }, templateIds: [templateId]))
            .filter { $0.amount == t.amount && $0.id != t.id }
        if forwarded { return !found.isEmpty }
        for other in found {
            guard let rawId = other.rawMailId, let r = try await store.rawMail(id: rawId), let body = r.body else { continue }
            let m = MailInput(body: body, subject: r.subject, sender: r.sender, receivedAt: r.receivedAt)
            if ForwardedMail.unwrap(m) != nil { return true }
        }
        return false
    }

    private func saveIgnored(_ raw: RawMail) async -> ImportOutcome {
        var c = ChangeSet()
        c.upsertRawMails = [raw]
        do { try await store.commit(c) } catch { return .failed(reason: .storeError("\(error)")) }
        return .ignored
    }

    private func saveFailure(_ raw: RawMail, templateId: String?, reason: ParseFailure) async -> ImportOutcome {
        var r = raw
        r.result = .failed
        r.templateId = templateId
        r.failureReason = reason.description
        r.transactionId = nil
        var c = ChangeSet()
        c.upsertRawMails = [r]
        try? await store.commit(c)
        await notifier.notifyUnparsed(NoticeFormatter.unparsed(r))
        return .failed(reason: reason)
    }

    /// DD-CAL-05 予算通知
    func evaluateBudgets(at date: Date, categories: [Category]) async {
        let cal = clock.calendar
        let now = clock.now
        let month = YearMonth(date: date, calendar: cal)
        guard month == YearMonth(date: now, calendar: cal) else { return }
        do {
            let range = month.interval(in: cal)
            let txs = try await store.transactions(TransactionQuery(occurredFrom: range.start, occurredTo: range.end))
            let summary = LedgerCalculator.monthSummary(month: month, transactions: txs, categories: categories,
                                                        now: now, calendar: cal)
            let statuses = BudgetCalculator.statuses(month: month, budgets: try await store.budgets(),
                                                     summary: summary, categories: categories)
            let logs = try await store.alertLogs(month: month)
            let result = BudgetAlertEvaluator.evaluate(statuses: statuses, logs: logs, month: month)
            guard !result.newLogs.isEmpty else { return }
            var c = ChangeSet()
            c.insertAlertLogs = result.newLogs
            try await store.commit(c)
            for alert in result.alerts {
                await notifier.notifyBudget(NoticeFormatter.budget(alert, month: month, categories: categories))
            }
        } catch {
            // 予算通知の失敗は取込の結果に影響させない
        }
    }
}

/// DD-IMP-02 取込を 1 件ずつ順番に処理する
public actor ImportService {
    public let useCase: ImportUseCase
    private var last: Task<ImportOutcome, Never>?

    public init(useCase: ImportUseCase) {
        self.useCase = useCase
    }

    public func importMail(_ mail: MailInput) async -> ImportOutcome {
        let previous = last
        let useCase = self.useCase
        let task = Task<ImportOutcome, Never> {
            _ = await previous?.value
            return await useCase.execute(mail)
        }
        last = task
        return await task.value
    }

    /// DD-IMP-05 もう一度読む。取込と同じ順番待ちに並べる
    public func reread(rawMailId: UUID) async -> ImportOutcome {
        let previous = last
        let useCase = self.useCase
        let task = Task<ImportOutcome, Never> {
            _ = await previous?.value
            return await useCase.reread(rawMailId: rawMailId)
        }
        last = task
        return await task.value
    }
}
