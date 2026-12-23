import SwiftUI
import KakeiboCore

/// DD-UI-06 取引の追加・編集（UI-06）
struct TransactionEditView: View {
    @Environment(LedgerData.self) private var data
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TransactionDraft
    @State private var amountText: String
    @State private var error: String?
    @State private var pickingCategory = false
    @State private var confirmDelete = false
    @State private var newTag = ""
    let original: LedgerTransaction?
    /// 未解析トレイから作るとき（FR-IMP-14）
    let rawMailId: UUID?

    init(draft: TransactionDraft, original: LedgerTransaction?, rawMailId: UUID? = nil) {
        _draft = State(initialValue: draft)
        _amountText = State(initialValue: (original?.amountNeedsInput ?? false) || draft.amount == 0 ? "" : String(draft.amount))
        self.original = original
        self.rawMailId = rawMailId
    }

    var body: some View {
        Form {
            basicSection
            accountSection
            classifySection
            if let o = original {
                actions(for: o)
            }
            if let error {
                Text(error).foregroundStyle(.red)
            }
        }
        .navigationTitle(original == nil ? "取引を追加" : "取引")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("保存") { Task { await save() } } }
        }
        .sheet(isPresented: $pickingCategory) {
            NavigationStack {
                CategoryPickerView(kind: draft.type == .deposit ? .income : .expense) { id in
                    draft.categoryId = id
                    pickingCategory = false
                }
                .toolbar { Button("キャンセル") { pickingCategory = false } }
            }
        }
        .confirmationDialog("この取引を削除しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("削除", role: .destructive) { Task { await delete() } }
        }
    }

    @ViewBuilder private var basicSection: some View {
        Section {
            DatePicker("日時", selection: $draft.date)
                .environment(\.timeZone, data.calendar.timeZone)
            TextField("金額", text: $amountText)
                .keyboardType(.numberPad)
            Picker("種別", selection: $draft.type) {
                ForEach(TransactionType.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            TextField("店名・内容", text: $draft.merchant)
        }
    }

    @ViewBuilder private var accountSection: some View {
        Section("口座") {
            Picker(draft.type == .transfer ? "振替元" : "口座・カード", selection: $draft.accountId) {
                Text("なし").tag(UUID?.none)
                ForEach(data.activeAccounts) { a in Text(a.name).tag(Optional(a.id)) }
            }
            if draft.type == .transfer || draft.type == .cardPayment {
                Picker(draft.type == .transfer ? "振替先" : "カード", selection: $draft.transferAccountId) {
                    Text("なし").tag(UUID?.none)
                    ForEach(draft.type == .cardPayment ? data.cards : data.activeAccounts) { a in
                        Text(a.name).tag(Optional(a.id))
                    }
                }
            }
        }
    }

    @ViewBuilder private var classifySection: some View {
        Section {
            Button { pickingCategory = true } label: {
                LabeledContent("カテゴリ", value: data.categoryName(draft.categoryId))
            }
            .tint(.primary)
            NavigationLink {
                TagSelectView(selection: $draft.tagIds)
            } label: {
                LabeledContent("タグ", value: data.tagNames(draft.tagIds).map { "#" + $0 }.joined(separator: " "))
            }
            TextField("メモ", text: $draft.memo, axis: .vertical)
            Toggle("計算対象外", isOn: $draft.excluded)
        } header: {
            Text("分類")
        } footer: {
            if original?.rawMailId != nil {
                Text("カテゴリを変えると、次から同じお店に同じカテゴリがつきます（その他 → お店ごとのカテゴリ）。")
            }
        }
    }

    @ViewBuilder private func actions(for o: LedgerTransaction) -> some View {
        Section {
            if o.type == .otherDebit {
                Menu("カード代金にする") {
                    ForEach(data.cards) { c in
                        Button(c.name) { run { try await $0.reclassifyDebit(transactionId: o.id, asCardPaymentOf: c.id) } }
                    }
                }
            }
            if o.type == .cardPayment {
                Button("その他の引落にする") { run { try await $0.reclassifyDebitAsOther(transactionId: o.id) } }
            }
            if o.type == .deposit || o.type == .withdrawal {
                Menu("振替にする") {
                    ForEach(data.activeAccounts.filter { $0.id != o.accountId }) { a in
                        Button(a.name) { run { try await $0.convertToTransfer(transactionId: o.id, counterAccountId: a.id) } }
                    }
                }
            }
            if let rid = o.rawMailId {
                NavigationLink("元のメール") { RawMailLoader(id: rid) }
            }
            LabeledContent("状態", value: data.status(o).displayName)
            if o.status == .failed || o.status == .scheduled {
                LabeledContent("反映日", value: Fmt.day(o.effectiveAt))
            }
        }
        Section {
            Button("削除", role: .destructive) { confirmDelete = true }
        }
    }

    private func run(_ body: @escaping (TransactionUpdater) async throws -> Void) {
        Task {
            do {
                try await body(AppEnvironment.shared.updater)
                dismiss()
            } catch {
                self.error = "変更できませんでした: \(error.localizedDescription)"
            }
        }
    }

    private func save() async {
        guard let amount = AmountParser.parse(amountText) else {
            error = "金額を数字で入れてください"
            return
        }
        var d = draft
        d.amount = amount
        d.merchant = d.merchant.trimmingCharacters(in: .whitespaces)
        let updater = AppEnvironment.shared.updater
        do {
            if let rawMailId {
                try await updater.createFromRawMail(rawMailId: rawMailId, draft: d)
            } else {
                try await updater.save(d)
            }
            dismiss()
        } catch UpdateError.invalid(let message) {
            error = message
        } catch {
            self.error = "保存できませんでした: \(error.localizedDescription)"
        }
    }

    private func delete() async {
        guard let o = original else { return }
        do {
            try await AppEnvironment.shared.updater.delete(transactionId: o.id)
            dismiss()
        } catch {
            self.error = "削除できませんでした: \(error.localizedDescription)"
        }
    }
}

/// DD-UI-09 カテゴリを大項目 → 中項目の順に選ぶ
struct CategoryPickerView: View {
    @Environment(LedgerData.self) private var data
    let kind: CategoryKind
    let onPick: (UUID) -> Void

    var body: some View {
        List {
            ForEach(data.majors.filter { $0.kind == kind } + data.majors.filter { $0.kind != kind }) { major in
                let minors = data.minors(of: major)
                if minors.isEmpty {
                    Button { onPick(major.id) } label: { Label(major.name, systemImage: major.icon) }
                        .tint(.primary)
                } else {
                    NavigationLink {
                        List {
                            Button("\(major.name)（中項目なし）") { onPick(major.id) }
                            ForEach(minors) { c in
                                Button(c.name) { onPick(c.id) }
                            }
                        }
                        .tint(.primary)
                        .navigationTitle(major.name)
                    } label: {
                        Label(major.name, systemImage: major.icon)
                    }
                }
            }
        }
        .navigationTitle("カテゴリ")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 通知の「カテゴリ変更」から開く（FR-NTF-03）
struct CategoryPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let transactionId: UUID

    var body: some View {
        CategoryPickerView(kind: .expense) { id in
            Task {
                try? await AppEnvironment.shared.updater.setCategory(transactionId: transactionId, categoryId: id)
                dismiss()
            }
        }
        .toolbar { Button("閉じる") { dismiss() } }
    }
}

/// タグの選択と追加（FR-TRX-04）
struct TagSelectView: View {
    @Environment(LedgerData.self) private var data
    @Binding var selection: [UUID]
    @State private var newName = ""
    @State private var renaming: Tag?
    @State private var renameText = ""
    @State private var error: String?

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("新しいタグ", text: $newName)
                    Button("追加") {
                        let name = newName
                        newName = ""
                        Task {
                            if let tag = try? await AppEnvironment.shared.updater.addTag(name: name),
                               !selection.contains(tag.id) {
                                selection.append(tag.id)
                            }
                        }
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            Section {
                ForEach(data.tags) { tag in
                    Button {
                        if let i = selection.firstIndex(of: tag.id) { selection.remove(at: i) } else { selection.append(tag.id) }
                    } label: {
                        HStack {
                            Text("#" + tag.name)
                            Spacer()
                            if selection.contains(tag.id) { Image(systemName: "checkmark") }
                        }
                    }
                    .tint(.primary)
                    .swipeActions {
                        Button("削除", role: .destructive) {
                            selection.removeAll { $0 == tag.id }
                            Task { try? await AppEnvironment.shared.updater.deleteTag(id: tag.id) }
                        }
                        Button("名前を変更") {
                            renameText = tag.name
                            renaming = tag
                        }
                    }
                }
            } footer: {
                Text("左にスワイプすると、名前の変更と削除ができます。削除すると、付いていた取引からも外れます。")
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("タグ")
        .alert("タグの名前", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("名前", text: $renameText)
            Button("変更") {
                guard let tag = renaming else { return }
                let name = renameText
                Task {
                    do { try await AppEnvironment.shared.updater.renameTag(id: tag.id, name: name); error = nil }
                    catch UpdateError.invalid(let m) { error = m }
                    catch { self.error = error.localizedDescription }
                }
            }
            Button("キャンセル", role: .cancel) {}
        }
    }
}
