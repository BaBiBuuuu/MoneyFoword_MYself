import Foundation

public enum BackupError: Error, Equatable, Sendable {
    case unsupportedVersion(Int)
    case corrupted(String)
}

/// DD-BAK-01 バックアップ JSON（IF-04）
public enum BackupCodec {
    public static func encode(_ snapshot: BackupSnapshot) throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(snapshot)
    }

    public static func decode(_ data: Data) -> Result<BackupSnapshot, BackupError> {
        struct Header: Decodable { var formatVersion: Int }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let header = try? d.decode(Header.self, from: data) else {
            return .failure(.corrupted("formatVersion がありません"))
        }
        if header.formatVersion > BackupSnapshot.currentFormatVersion {
            return .failure(.unsupportedVersion(header.formatVersion))
        }
        do {
            return .success(try d.decode(BackupSnapshot.self, from: data))
        } catch {
            return .failure(.corrupted("\(error)"))
        }
    }
}

/// DD-BAK-02 取引 CSV（IF-05）
public enum CSVExporter {
    public static let header = ["日付", "金額", "種別", "状態", "口座", "振替先", "店名", "大項目", "中項目", "タグ", "メモ", "計算対象外"]

    public static func export(transactions: [Transaction], accounts: [Account], categories: [Category],
                              tags: [Tag], now: Date, calendar: Calendar) -> Data {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy/MM/dd"
        let accountName: (UUID?) -> String = { id in
            guard let id else { return "" }
            return accounts.first { $0.id == id }?.name ?? ""
        }
        var rows = [header.map(escape).joined(separator: ",")]
        for t in transactions.sorted(by: { ($0.occurredAt, $0.createdAt) < ($1.occurredAt, $1.createdAt) }) {
            let c = categories.category(id: t.categoryId)
            let major = categories.major(of: t.categoryId)
            let minorName = (c?.parentId != nil) ? (c?.name ?? "") : ""
            let tagNames = t.tagIds.compactMap { id in tags.first { $0.id == id }?.name }.joined(separator: ";")
            let fields = [
                f.string(from: t.occurredAt),
                String(t.amount),
                t.type.displayName,
                StatusResolver.effectiveStatus(t, now: now).displayName,
                accountName(t.accountId),
                accountName(t.transferAccountId),
                t.merchant,
                major?.name ?? "",
                minorName,
                tagNames,
                t.memo,
                t.excluded ? "1" : ""
            ]
            rows.append(fields.map(escape).joined(separator: ","))
        }
        let text = rows.joined(separator: "\r\n") + "\r\n"
        return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
    }

    static func escape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
