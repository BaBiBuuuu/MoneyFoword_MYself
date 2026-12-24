import SwiftUI
import KakeiboCore

/// DD-UI-07 未解析トレイ（UI-07, FR-IMP-14）
struct InboxView: View {
    @Environment(LedgerData.self) private var data
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if data.inbox.isEmpty {
                ContentUnavailableView("未解析のメールはありません", systemImage: "tray")
            }
            ForEach(data.inbox) { mail in
                NavigationLink {
                    RawMailView(mail: mail, actions: true)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mail.subject.isEmpty ? "（件名なし）" : mail.subject).lineLimit(1)
                        Text("\(Fmt.dateTime(mail.receivedAt)) · \(SenderAddress.extract(mail.sender))")
                            .font(.caption).foregroundStyle(.secondary)
                        if let reason = mail.failureReason {
                            Text(reason).font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
        .navigationTitle("未解析トレイ")
        .toolbar { Button("閉じる") { dismiss() } }
    }
}

/// 元のメールの表示。未解析トレイからは「取引にする」「破棄」ができる
struct RawMailView: View {
    @Environment(\.dismiss) private var dismiss
    let mail: RawMail
    var actions = false
    @State private var creating = false

    var body: some View {
        List {
            Section {
                LabeledContent("件名", value: mail.subject)
                LabeledContent("差出人", value: mail.sender)
                LabeledContent("受信", value: Fmt.dateTime(mail.receivedAt))
                if let t = mail.templateId { LabeledContent("テンプレート", value: t) }
                if let r = mail.failureReason { LabeledContent("理由", value: r) }
            }
            Section("本文") {
                if let body = mail.body {
                    Text(TextNormalizer.normalize(body)).font(.footnote).textSelection(.enabled)
                } else {
                    Text("保存期間を過ぎたため本文は消しました").foregroundStyle(.secondary)
                }
            }
            if actions {
                Section {
                    Button("取引にする") { creating = true }
                    Button("破棄", role: .destructive) {
                        Task {
                            try? await AppEnvironment.shared.updater.discardRawMail(rawMailId: mail.id)
                            dismiss()
                        }
                    }
                }
            }
        }
        .navigationTitle("メール")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $creating) {
            NavigationStack {
                TransactionEditView(draft: TransactionDraft(date: mail.receivedAt, amount: 0, type: .cardSpend),
                                    original: nil, rawMailId: mail.id)
            }
        }
    }
}

/// 金額・店名が未入力の取引（FR-NTF-07）
struct NeedsInputListView: View {
    @Environment(LedgerData.self) private var data
    @Environment(\.dismiss) private var dismiss
    @State private var selected: LedgerTransaction?

    var body: some View {
        List {
            if data.needsInput.isEmpty {
                ContentUnavailableView("未入力の取引はありません", systemImage: "checkmark.circle")
            }
            ForEach(data.needsInput) { t in
                Button { selected = t } label: { TransactionRow(t: t) }
                    .tint(.primary)
            }
        }
        .navigationTitle("要入力")
        .toolbar { Button("閉じる") { dismiss() } }
        .sheet(item: $selected) { t in
            NavigationStack { TransactionEditView(draft: TransactionDraft(t), original: t) }
        }
    }
}

/// 取引の元のメールを保存先から読む（画面のデータには未解析トレイの分しかないため）
struct RawMailLoader: View {
    let id: UUID
    @State private var mail: RawMail??

    var body: some View {
        switch mail {
        case .none:
            ProgressView()
                .task { mail = .some(try? await AppEnvironment.shared.store.rawMail(id: id)) }
        case .some(.none):
            ContentUnavailableView("元のメールが見つかりません", systemImage: "envelope")
        case .some(.some(let m)):
            RawMailView(mail: m)
        }
    }
}
