import Foundation

/// 同梱の見本メール（架空の値）。「サンプルで試す」（FR-IMP-17）と試験に使う
public struct SampleMail: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var sender: String
    public var subject: String
    public var receivedAt: Date
    public var body: String

    public var mailInput: MailInput {
        MailInput(body: body, subject: subject, sender: sender, receivedAt: receivedAt)
    }
}

public enum SampleMails {
    public static func all() -> [SampleMail] {
        guard let url = Bundle.module.url(forResource: "Samples", withExtension: nil)?
                .appendingPathComponent("samples.json"),
              let data = try? Data(contentsOf: url) else { return [] }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return (try? d.decode([SampleMail].self, from: data)) ?? []
    }

    public static func sample(_ id: String) -> SampleMail? {
        all().first { $0.id == id }
    }

    /// 見本を、メモリ上の保存先で取り込んだ結果（実データには保存しない。FR-IMP-17）
    public struct TrialResult: Sendable {
        public var outcome: ImportOutcome
        public var parse: ParseOutcome
        public var transaction: Transaction?
        public var accounts: [Account]
    }

    public static func trial(_ mail: MailInput, catalog: TemplateCatalog?, now: Date) async -> TrialResult {
        let store = InMemoryLedgerStore()
        let useCase = ImportUseCase(store: store, notifier: SilentNotifier(), clock: FixedClock(now: now), catalog: catalog)
        let outcome = await useCase.execute(mail)
        let parse = catalog.map { TemplateEngine.parse(mail, catalog: $0) } ?? .failed(templateId: nil, reason: .catalogUnavailable)
        var tx: Transaction?
        if let id = outcome.transactionId { tx = try? await store.transaction(id: id) }
        let accounts = (try? await store.accounts()) ?? []
        return TrialResult(outcome: outcome, parse: parse, transaction: tx, accounts: accounts)
    }
}
