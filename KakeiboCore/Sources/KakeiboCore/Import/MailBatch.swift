import Foundation

/// DD-IMP-04 ショートカットからまとめて渡ったメールを分ける
///
/// オートメーションが一度に何通も受け取ると、ショートカットの「差出人」「件名」に
/// 全員分が改行でつながって渡る（本文も全員分がつながる）。差出人と件名を 1 行ずつ組にして、
/// 本文はつながったまま、1 通ずつの MailInput にする。
public enum MailBatch {
    public enum Split: Equatable, Sendable {
        /// 1 通だけ
        case single
        /// 差出人と件名を組にできた
        case items([MailInput])
        /// 差出人は複数だが、件名の行数が合わない
        case unsplittable(Int)
    }

    public static func split(_ mail: MailInput) -> Split {
        let senders = lines(mail.sender).filter { !$0.isEmpty }
        guard senders.count >= 2 else { return .single }
        let subjects = lines(mail.subject)
        guard subjects.count == senders.count else { return .unsplittable(senders.count) }
        return .items(zip(senders, subjects).map { sender, subject in
            MailInput(body: mail.body, subject: subject, sender: sender, receivedAt: mail.receivedAt)
        })
    }

    private static func lines(_ s: String) -> [String] {
        s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
