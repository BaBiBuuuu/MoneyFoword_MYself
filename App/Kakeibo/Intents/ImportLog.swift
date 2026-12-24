import Foundation
import KakeiboCore

/// DD-INT-02 ショートカットからの呼び出しの記録（FR-IMP-24）
///
/// 取込の前に書くので、途中で止まっても「アプリまで届いた」ことと、届いたメールそのものが残る。
/// メールが届いたのにここに行がなければ、ショートカットからアプリまで届いていない。端末の中だけに置く。
struct ImportLogEntry: Codable, Identifiable, Hashable {
    var id: UUID
    var calledAt: Date
    var receivedAt: Date
    var senders: [String]
    var subjects: [String]
    var bodyLength: Int
    /// 取込の結果。nil は終わる前に止まった
    var message: String?
    /// 届いたメールそのもの（1.7 から。前の版の行は nil）
    var sender: String?
    var subject: String?
    var body: String?

    /// 控えからメールを組み立てる。控えがなければ nil
    var mail: MailInput? {
        guard let body, let subject, let sender else { return nil }
        return MailInput(body: body, subject: subject, sender: sender, receivedAt: receivedAt)
    }
}

enum ImportLog {
    static let key = "importLog"
    static let limit = 50
    private static let lock = NSLock()
    /// 今このプロセスで取込中の行。やり直しの対象から外す
    private static var running: Set<UUID> = []

    static func entries(_ defaults: UserDefaults = .standard) -> [ImportLogEntry] {
        guard let data = defaults.data(forKey: key),
              let list = try? JSONDecoder().decode([ImportLogEntry].self, from: data) else { return [] }
        return list
    }

    /// 取込を始める前に書く
    @discardableResult
    static func begin(_ mail: MailInput, at now: Date, defaults: UserDefaults = .standard) -> UUID {
        func lines(_ s: String) -> [String] {
            s.split(whereSeparator: \.isNewline).map { String($0.trimmingCharacters(in: .whitespaces).prefix(80)) }.filter { !$0.isEmpty }
        }
        let entry = ImportLogEntry(id: UUID(), calledAt: now, receivedAt: mail.receivedAt, senders: lines(mail.sender),
                                   subjects: lines(mail.subject), bodyLength: mail.body.count, message: nil,
                                   sender: mail.sender, subject: mail.subject, body: mail.body)
        update(defaults) { list in
            running.insert(entry.id)
            list.insert(entry, at: 0)
            if list.count > limit { list.removeLast(list.count - limit) }
        }
        return entry.id
    }

    /// 取込の結果を書く
    static func finish(_ id: UUID, message: String, defaults: UserDefaults = .standard) {
        update(defaults) { list in
            running.remove(id)
            if let i = list.firstIndex(where: { $0.id == id }) { list[i].message = message }
        }
    }

    /// 結果を書かずに終える（保存できなかったときなど）。次のやり直しの対象になる
    static func abandon(_ id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        running.remove(id)
    }

    /// 途中で止まった行を古い順に受け取る。受け取った行は取込中になるので、二重にやり直さない
    static func claimUnfinished(_ defaults: UserDefaults = .standard) -> [ImportLogEntry] {
        lock.lock()
        defer { lock.unlock() }
        let list = entries(defaults).filter { $0.message == nil && $0.mail != nil && !running.contains($0.id) }
        running.formUnion(list.map(\.id))
        return list.reversed()
    }

    private static func update(_ defaults: UserDefaults, _ change: (inout [ImportLogEntry]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var list = entries(defaults)
        change(&list)
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: key) }
    }
}
