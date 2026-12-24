# ソフトウェア詳細設計書（SDD）自動家計簿アプリ

| 項目 | 内容 |
| --- | --- |
| 文書番号 | SDD-001 |
| 版 | 1.11 |
| 作成日 | 2026-12-15 |
| 上流 | [01_SRS.md](01_SRS.md)（SRS-001 1.10）、[02_SAD.md](02_SAD.md)（SAD-001 1.5） |
| 範囲 | MVP のコンポーネント（SAD 4.3 節で MVP のもの）。v1・EXT のものは扱わない |
| 次の文書 | [04_UT.md](04_UT.md)（単体試験）、[05_IT.md](05_IT.md)（結合試験）、[06_ST.md](06_ST.md)（システム試験） |

## 改版履歴

| 版 | 日付 | 内容 |
| --- | --- | --- |
| 1.0 | 2026-12-15 | 初版 |
| 1.1 | 2026-12-15 | 実装に合わせた修正: 取込ログの `hash` を `contentHash` に改名。`LedgerStore` に `anchors`・`rawMails`・`rawMailsWithBody` を追加し、`latestAnchor` を拡張メソッドに。`ChangeSet` に `upsertCategories`・`deleteAnchorIds`。口座引落は内容名を店名にし、店名の入力を促すのはカード支出だけ（DD-BLD-01）。画面は `LedgerData` で必要な範囲だけ読み、取引の絞り込みは保存先で行う（DD-DAT-02。IT-017 で全件の読込が 3 秒かかったため）。MVP では `AppShortcutsProvider` に登録しない（DD-INT-01）。13 章のソースを実際のファイルに合わせた。タグの名前の変更・削除（`ChangeSet.deleteTagIds`）を追加 |
| 1.2 | 2026-12-16 | SRS 1.3 の追加分を設計した: カードの締め日・引落日（DD-DOM-10）、請求の期間・金額・状態と使えるお金・資産の推移（DD-BIL-01〜03、8.10〜8.12 節）、手入力の請求額と事前通知の照合（DD-REC-04）、請求額の入力とメールで届かなかった分（DD-UPD-01）、締め日の初期値とデータの消去（DD-MNT-01）、スキーマ版 2（DD-DAT-01）、画面 DD-UI-10〜12。`UpdateError` は画面に出す文言を持つ（`LocalizedError`） |
| 1.3 | 2026-12-16 | 実機の不具合への対応: まとめて渡ったメールを 1 通ずつに分ける（DD-IMP-04、`MailBatch`、`MailHasher.hash(_:part:)`）。差出人がメールアドレスでないときは件名・本文で選ぶ（DD-PAR-07）。失敗の理由 `unknownSender`・`unsplittableBatch`・`ambiguousBatch` を追加。`smbc-card-usage` の店名から利用区分「(買物)」を外す |
| 1.4 | 2026-12-16 | 作者の要望（画面が文字だけで寂しい）を反映した: 見た目の共通部品（DD-UI-13）を追加し、ホーム（DD-UI-02）を枠ごとの表示に、家計簿（DD-UI-03）と予算（DD-UI-04）にカテゴリの色とアイコンを付けた |
| 1.5 | 2026-12-17 | 作者の要望を反映した: 記録のない締め済みの請求も引落予定日まで出す（DD-BIL-02）。画面をもっと色鮮やかに（DD-UI-13: 使えるお金のグラデーション、塗りつぶしの丸いアイコン、見出しの色、口座ごとの色、アプリの基本色を橙） |
| 1.6 | 2026-12-17 | 実機の不具合を反映した: もう一度読む（DD-IMP-05）、ショートカットからの呼び出しの記録（DD-INT-02）、取り込んだメールの画面（DD-UI-14）、口座をまとめる（DD-UPD-04） |
| 1.7 | 2026-12-17 | ショートカットの引数をすべて省略できるようにした（DD-INT-01）。空の値でショートカットが止まり、アプリまで届かないのを防ぐ |
| 1.8 | 2026-12-17 | 呼び出しの記録にメールの控えを残し、そこから読み直せるようにした（DD-INT-02・DD-UI-14）。記録しなかったメールの本文は保持日数を過ぎても消さない（DD-MNT-01） |
| 1.9 | 2026-12-20 | 転送されたメールを元のメールとして読む（DD-PAR-08、`ForwardedMail`）。転送と元のメールの両方が届いても二重に記録しない（DD-IMP-01） |
| 1.10 | 2026-12-23 | 店名のルール（DD-DOM-11、DD-CLS-01・02、DD-UI-15）と毎月決まった支払い（DD-DOM-12、DD-FIX-01、DD-UI-16）を設計した。スキーマ版 3（DD-DAT-01）、バックアップの形式の版 2（DD-BAK-01） |
| 1.11 | 2026-12-24 | まとめて渡った本文を 1 通ずつ順に読む（DD-PAR-09、DD-IMP-04）。空のメールの理由 `emptyBody`（DD-PAR-06）。届いたメールの受け取りとやり直し（DD-INT-03、`MailReceiver`） |

---

## 1. 設計の前提

### 1.1 言語・ツール

| 項目 | 決定 |
| --- | --- |
| 言語 | Swift（ツールバージョン 5.10、Swift 5 言語モード）。KakeiboCore の公開型はすべて `Sendable` |
| KakeiboCore の依存 | Foundation のみ（SAD AD-02, AD-12）。macOS 14 / iOS 17 と、Swift for Windows でビルドできること |
| 正規表現 | `NSRegularExpression`（Windows の Foundation でも動くため） |
| 単体試験 | XCTest（`swift test` で macOS・Windows とも動く） |
| アプリ | SwiftUI、SwiftData、App Intents、UserNotifications、Swift Charts。iOS 17.0 以上 |
| プロジェクト | XcodeGen の `App/project.yml`（SAD AD-10） |

### 1.2 全体に通す約束

| ID | 約束 | 理由 |
| --- | --- | --- |
| DC-01 | 金額は `Int`（円）。型別名 `Yen = Int` | BR-14 |
| DC-02 | ドメインの日時はすべて秒単位に切り捨てた `Date`。現在時刻は `Clock` から取る | バックアップの往復で値が一致するように（IF-04）。試験で時刻を固定できるように |
| DC-03 | 日付の計算（月・日の境目、0:00）は `Clock.calendar`（グレゴリオ暦・端末のタイムゾーン）で行う。メールの日時の解釈だけは Asia/Tokyo 固定 | BR-04「端末の時刻」。メールは日本時間で書かれている |
| DC-04 | 文字列の比較は、正規化（DD-PAR-01）してから行う | 全角・半角の揺れ（FR-IMP-21） |
| DC-05 | KakeiboCore の処理は、例外を投げる代わりに結果の型（`enum`）で失敗を返す。保存ポートの失敗だけは `throws` | 失敗の種類を試験で確かめやすくする |
| DC-06 | ID は `UUID`。初期カテゴリは `key`（例 `food.convenience`）でも引ける | テンプレートからカテゴリを指定するため |

### 1.3 ソースの構成

SAD 9.2 節のとおり。ファイルと DD の対応は 13 章の表にまとめる。

---

## 2. ドメインモデル（DD-DOM）

### 2.1 クラス図

```mermaid
classDiagram
    direction LR
    class Account {
        +UUID id
        +String name
        +AccountKind kind
        +String? issuerKey
        +[String] mailAliases
        +UUID? debitAccountId
        +[String] debitLabels
        +Int sortOrder
        +Bool isArchived
    }
    class Transaction {
        +UUID id
        +Date occurredAt
        +Date effectiveAt
        +Yen amount
        +TransactionType type
        +TransactionStatus status
        +UUID? accountId
        +UUID? transferAccountId
        +String merchant
        +String? debitLabel
        +Bool merchantNeedsInput
        +Bool amountNeedsInput
        +UUID? categoryId
        +[UUID] tagIds
        +String memo
        +Bool excluded
        +UUID? rawMailId
        +String? templateId
        +Date createdAt
        +Date updatedAt
    }
    class Category {
        +UUID id
        +String? key
        +String name
        +UUID? parentId
        +CategoryKind kind
        +Int sortOrder
        +String icon
    }
    class Tag {
        +UUID id
        +String name
        +String colorHex
    }
    class Budget {
        +UUID id
        +YearMonth? month
        +UUID? categoryId
        +Yen amount
    }
    class BudgetAlertLog {
        +UUID budgetId
        +YearMonth month
        +Int threshold
    }
    class BalanceAnchor {
        +UUID id
        +UUID accountId
        +Date at
        +Yen amount
    }
    class RawMail {
        +UUID id
        +String sender
        +String subject
        +String? body
        +Date receivedAt
        +String contentHash
        +RawMailResult result
        +String? templateId
        +String? failureReason
        +UUID? transactionId
        +Bool isResolved
    }
    class TransactionType {
        <<enumeration>>
        cardSpend
        cardPayment
        otherDebit
        withdrawal
        deposit
        transfer
    }
    class TransactionStatus {
        <<enumeration>>
        provisional
        confirmed
        scheduled
        failed
    }
    Account "1" --> "*" Transaction : accountId
    Account "1" --> "*" BalanceAnchor
    Category "1" --> "*" Transaction
    Tag "*" --> "*" Transaction
    RawMail "1" --> "0..1" Transaction
    Budget "1" --> "*" BudgetAlertLog
    Transaction --> TransactionType
    Transaction --> TransactionStatus
```

### 2.2 型の定義

| DD | 型 | 内容 | 由来 |
| --- | --- | --- | --- |
| DD-DOM-01 | `Account`、`AccountKind { bank, card }` | 口座とカード。`issuerKey` は発信元キー（DD-TPL-02）。`mailAliases` はメールに書かれるカード名（例 `Olive/クレジット`、正規化済み）。`debitLabels` は引落の内容名（カードのみ）。`billing` は締め日・引落日（カードのみ。`nil` は未設定） | FR-BAL-01, FR-BAL-12, FR-IMP-22, BR-03 |
| DD-DOM-02 | `Transaction`、`TransactionType`、`TransactionStatus` | 取引 1 件。種別ごとの口座の持ち方は表 2.3 | BR-01, BR-02, BR-13, BR-15 |
| DD-DOM-03 | `Category`、`CategoryKind { expense, income }`、`DefaultCategories` | 2 階層のカテゴリ。`DefaultCategories.all` が付録 A の初期値を `key` 付きで返す。`key` の例: `uncategorized`、`food.convenience`、`transport.train`、`income.other` | FR-CAT-01, FR-CAT-02 |
| DD-DOM-04 | `Tag` | 名前は正規化して一意 | FR-CAT-03 |
| DD-DOM-05 | `Budget`、`BudgetAlertLog`、`YearMonth` | `month == nil` は毎月。`categoryId == nil` は全体予算。`YearMonth` は `"2026-12"` 形式で Codable | FR-BUD-01, FR-BUD-02, FR-BUD-05 |
| DD-DOM-06 | `BalanceAnchor` | 残高（銀行）または未払い額（カード）の基準点 | BR-07, BR-08, BR-11 |
| DD-DOM-07 | `RawMail`、`RawMailResult { success, failed, ignored }` | 取込ログ。`body` は保持日数を過ぎると `nil`。`isResolved` は未解析トレイで処理済み（取引化・破棄）か | FR-IMP-03, FR-IMP-14, DR-04 |
| DD-DOM-08 | `MailInput` | App Intent の引数（`body`、`subject`、`sender`、`receivedAt`） | IF-01 |
| DD-DOM-09 | `CoreSettings` | `showAmountInNotification`（既定 true）、`rawMailRetentionDays`（90。0 は消さない）、`provisionalStaleDays`（45）、`backupReminderEnabled`（true）、`backupReminderIntervalDays`（30） | FR-NTF-04, DR-04, TBD-06, FR-BAK-04 |
| DD-DOM-10 | `CardBilling` | `closingDay`（1〜31。31 は月末）、`paymentMonthOffset`（1 = 翌月、2 = 翌々月）、`paymentDay`（1〜31）。作るときに範囲へ丸める。`YearMonth.adding(months:)` を足した | FR-BAL-12, BR-16 |

### 2.3 取引種別と口座の持ち方

| `type` | 意味（SRS BR-01） | `accountId` | `transferAccountId` | 家計簿 | 初期の `status` |
| --- | --- | --- | --- | --- | --- |
| `cardSpend` | カード支出 | カード | — | 支出 | 仮 or 確定（テンプレート） |
| `cardPayment` | 口座引落（カード代金） | 引き落とされる銀行口座 | 代金を払うカード | 計上しない | 予定 |
| `otherDebit` | 口座引落（その他） | 銀行口座 | — | 支出 | 予定 |
| `withdrawal` | 即時出金 | 銀行口座 | — | 支出 | 確定 |
| `deposit` | 入金 | 銀行口座 | — | 収入 | 確定 |
| `transfer` | 振替 | 出金元 | 入金先 | 計上しない | 確定 |

手入力で口座を選ばない取引（`accountId == nil`）は、現金など口座の外の支出・収入として集計だけに使う。

---

## 3. ポート（DD-PRT）

KakeiboCore が外に求めるもの。アプリ側（C-11, C-12）が実装し、単体試験では偽物を使う。

```mermaid
classDiagram
    direction LR
    class LedgerStore {
        <<protocol>>
        +rawMailExists(contentHash) Bool
        +rawMail(id) RawMail?
        +rawMails(inboxOnly) [RawMail]
        +rawMailsWithBody(receivedBefore) [RawMail]
        +accounts() [Account]
        +categories() [Category]
        +tags() [Tag]
        +transaction(id) Transaction?
        +transactions(TransactionQuery) [Transaction]
        +anchors(accountId) [BalanceAnchor]
        +budgets() [Budget]
        +alertLogs(month) [BudgetAlertLog]
        +snapshot(exportedAt) BackupSnapshot
        +commit(ChangeSet)
        +replaceAll(BackupSnapshot)
    }
    class Notifier {
        <<protocol>>
        +notifyRecorded(RecordedNotice)
        +notifyUnparsed(UnparsedNotice)
        +notifyBudget(BudgetNotice)
        +scheduleBackupReminder(Date?)
    }
    class Clock {
        <<protocol>>
        +now Date
        +calendar Calendar
    }
    class TemplateSource {
        <<protocol>>
        +templateFiles() [Data]
        +issuerFile() Data
    }
    class ChangeSet {
        +[Account] upsertAccounts
        +[Category] upsertCategories
        +[Transaction] upsertTransactions
        +[UUID] deleteTransactionIds
        +[RawMail] upsertRawMails
        +[Tag] upsertTags
        +[UUID] deleteTagIds
        +[Budget] upsertBudgets
        +[UUID] deleteBudgetIds
        +[BalanceAnchor] insertAnchors
        +[UUID] deleteAnchorIds
        +[BudgetAlertLog] insertAlertLogs
    }
    LedgerStore ..> ChangeSet
```

| DD | 内容 | 由来 |
| --- | --- | --- |
| DD-PRT-01 | `LedgerStore`（`async throws`）。`commit` は `ChangeSet` 全体を 1 回の保存で反映し、失敗したら何も反映しない。`TransactionQuery` は `occurredFrom/To`（半開区間）、`effectiveAfter`、`accountIds`（`accountId` か `transferAccountId` が一致）、`types`、`statuses`、`templateIds`、`needsInput` を持ち、指定のない条件は絞り込まない。最新の基準点は拡張メソッド `latestAnchor(accountId:)`（`anchors` の `at` が最大のもの） | SAD IFC-03, AD-08, NFR-05 |
| DD-PRT-02 | `Notifier` と、通知内容の値型 `RecordedNotice`（`transactionId`、`title`、`body`、`needsInput`）、`UnparsedNotice`（`rawMailId`、`title`、`body`）、`BudgetNotice`（`budgetId`、`title`、`body`）。文言は KakeiboCore の DD-NTC-01 が作る | SAD IFC-04 |
| DD-PRT-03 | `Clock`。本番の `SystemClock` は `now` を秒に切り捨てる。試験用の `FixedClock` | SAD IFC-05, DC-02 |
| DD-PRT-04 | `TemplateSource`。本番・試験とも `BundledTemplateSource`（`Bundle.module` の `Resources/Templates/*.json` と `issuers.json`） | SAD IFC-06 |

---

## 4. メールの解析（DD-PAR・DD-TPL）

### 4.1 解析の流れ

```mermaid
flowchart TD
    IN0["MailInput"] --> FW{"DD-PAR-08<br/>転送されたメール？"}
    FW -- はい --> UW["元の差出人・件名・本文を取り出す"] --> IN
    FW -- いいえ --> IN["MailInput"]
    IN --> N1["DD-PAR-01 正規化<br/>件名・本文"]
    IN --> N2["DD-PAR-02 差出人アドレスの取り出し"]
    N1 & N2 --> M["DD-PAR-03 テンプレートの選択<br/>差出人 → 件名 → 本文の条件<br/>priority の大きい順"]
    M -- 一致なし --> REG{"差出人は登録済みの<br/>発信元？"}
    REG -- いいえ --> ADR{"差出人は<br/>メールアドレス？"}
    ADR -- はい --> NA["notApplicable（対象外）"]
    ADR -- いいえ --> FB["DD-PAR-07 件名・本文で<br/>全テンプレートから選び、順に解析"]
    FB -- 解析できた --> OK
    FB -- どれも合わない --> F0["failed（unknownSender）"]
    REG -- はい --> F1["failed（テンプレートなし）"]
    M -- "action = ignore" --> IG["ignored（対象外）"]
    M -- "action = record" --> X["DD-PAR-04 項目の抽出"]
    X --> V["DD-PAR-05 値の変換<br/>金額・日時"]
    V --> R{"必須項目が<br/>そろった？"}
    R -- いいえ --> F2["failed（必須項目なし）"]
    R -- はい --> OK["parsed(ParsedMail)"]
```

`TemplateEngine.parse(_ mail: MailInput, catalog: TemplateCatalog) -> ParseOutcome`（DD-PAR-06）がこの流れをまとめる。

```swift
public enum ParseOutcome: Equatable, Sendable {
    case parsed(ParsedMail)
    case ignored(templateId: String)
    case notApplicable
    case failed(templateId: String?, reason: ParseFailure)
}
public enum ParseFailure: Equatable, Sendable {
    case noTemplateForSubject          // 登録済みの差出人だが件名が合わない
    case unknownSender(String)         // 差出人がアドレスでなく、件名・本文でも決まらない
    case unsplittableBatch(Int)        // まとめて渡ったメールを分けられない（DD-IMP-04）
    case ambiguousBatch(Int)           // まとめて渡った本文の残りに、この 1 通の内容がない（DD-IMP-04）
    case emptyBody                     // 中身が空のまま渡された（FR-IMP-26）
    case missingField(String)          // 必須項目が取れない
    case invalidValue(field: String, raw: String)  // 金額・日付に変換できない
}
public struct ParsedMail: Equatable, Sendable {
    public var template: MailTemplate
    public var issuer: Issuer
    public var fields: [String: String]   // 正規化・整形済みの生の値
    public var amount: Yen?
    public var occurredAt: Date?          // datetime か date
    public var scheduledDate: Date?
    public var redebitDate: Date?
    public var mail: MailInput
}
```

### 4.2 DD-PAR-01 正規化 `TextNormalizer.normalize(_:)`

次の順に処理する。件名・本文・取り出した値・口座のカード名・引落の内容名のすべてに使う。

| 順 | 処理 | 例 |
| --- | --- | --- |
| 1 | HTML らしければ（`<html`、`<body`、`<br`、`<div`、`<td`、`<p` のどれかを大文字小文字を問わず含む）、`<script>`・`<style>` の中身ごと消し、`<br>`・`</p>`・`</div>`・`</tr>`・`</td>`・`</li>`・`</h1>`〜`</h6>` を改行に、その他のタグを空に置き換える。文字参照（`&nbsp;` `&amp;` `&lt;` `&gt;` `&quot;` `&#39;` `&#数字;` `&#x16進;`）を文字に戻す | `<td>100円</td>` → `100円` |
| 2 | 改行を LF に統一する（CRLF・CR → LF） | |
| 3 | Unicode NFKC 正規化（`precomposedStringWithCompatibilityMapping`） | `Ｏｌｉｖｅ／クレジット` → `Olive/クレジット`、`ご利用日時：` → `ご利用日時:`、`ﾐﾂｲｽﾐﾄﾓｶｰﾄﾞ` → `ミツイスミトモカード` |
| 4 | ゼロ幅文字（U+200B〜U+200D、U+FEFF）を消す | |
| 5 | 各行の前後の空白を除き、行内の連続する空白・タブを 1 つの空白にする | |
| 6 | 空行が 2 行以上続くところを 1 行にし、全体の前後の空白を除く | |

`TextNormalizer.key(_:)` は比較用で、`normalize` の結果から空白をすべて除き、英字を大文字にする（DC-04）。

### 4.3 DD-PAR-02 差出人アドレスの取り出し

`SenderAddress.extract(_:)`: `<` と `>` に囲まれた部分があればその中身、なければ全体から、`[^\s<>"]+@[^\s<>"]+` に一致する最初の部分を取り、小文字にする。取れなければ全体を小文字にして返す。

例: `三井住友カード <statement@vpass.ne.jp>` → `statement@vpass.ne.jp`、`SMBC_service@dn.smbc.co.jp` → `smbc_service@dn.smbc.co.jp`

### 4.4 DD-TPL-01 テンプレートの形式（SRS IF-02 の詳細）

```json
{
  "id": "smbc-card-usage",
  "version": 1,
  "issuer": "smbc-card",
  "priority": 0,
  "match": {
    "senders": ["statement@vpass.ne.jp"],
    "subjectContains": ["ご利用のお知らせ"],
    "subjectExcludes": [],
    "bodyContains": []
  },
  "action": "record",
  "record": {
    "type": "cardSpend",
    "status": "confirmed",
    "merchantFields": ["merchant"],
    "defaultMerchant": null,
    "merchantPlaceholderPattern": "^(Visa|VISA|Mastercard|JCB)?加盟店$",
    "amountRequired": true,
    "defaultCategory": "uncategorized",
    "categoryRules": [{ "pattern": "...", "category": "transport.train" }],
    "reconcile": null
  },
  "fields": {
    "cardName": { "regex": "...", "group": 1, "required": false },
    "datetime": { "regex": "...", "formats": ["yyyy/M/d H:mm"], "required": true },
    "merchant": { "regex": "...", "group": 1, "dotAll": true, "joinLines": true },
    "amount":   { "regex": "...", "group": 2, "dotAll": true, "required": true }
  }
}
```

| キー | 型 | 必須 | 意味 |
| --- | --- | --- | --- |
| `id` | 文字列 | ○ | テンプレート ID。取引・取込ログに残る |
| `version` | 整数 | ○ | 同じ ID が複数あれば大きい方を使う（EXT の配信に備える） |
| `issuer` | 文字列 | ○ | 発信元キー（DD-TPL-02）。存在しないキーは読込エラー |
| `priority` | 整数 | — | 既定 0。同じ差出人で複数一致するとき大きい方を先に試す |
| `match.senders` | 文字列の配列 | ○ | 差出人アドレス（小文字で比較） |
| `match.subjectContains` | 文字列の配列 | — | 正規化した件名が**どれか**を含む。空なら条件なし |
| `match.subjectExcludes` | 文字列の配列 | — | どれかを含めば一致しない |
| `match.bodyContains` | 文字列の配列 | — | 正規化した本文が**すべて**を含む |
| `action` | `record` / `ignore` | ○ | `ignore` は取引を作らない（FR-IMP-20） |
| `record.type` | `cardSpend` / `deposit` / `withdrawal` / `debit` / `debitFailed` | ○（record） | `debit` は口座引落（BR-03 でカード代金かその他に分ける）、`debitFailed` は未済通知 |
| `record.status` | `provisional` / `confirmed` | — | 既定 `confirmed`。`debit` では無視して `scheduled` |
| `record.merchantFields` | 文字列の配列 | — | 店名にする項目を順に試す。既定 `["merchant"]` |
| `record.defaultMerchant` | 文字列 | — | 店名が取れないときの値。これもなければ空で「要入力」 |
| `record.merchantPlaceholderPattern` | 正規表現 | — | 店名がこれに一致したら空にして「要入力」（FR-IMP-09） |
| `record.amountRequired` | 真偽 | — | 既定 true。false で金額が取れなければ 0 円・金額要入力（FR-IMP-19） |
| `record.defaultCategory` | カテゴリ key | — | 既定は支出なら `uncategorized`、入金なら `income.other` |
| `record.categoryRules` | 配列 | — | 店名が `pattern` に一致したら `category` を付ける。上から最初の一致（FR-IMP-10） |
| `record.reconcile` | オブジェクト | — | `replaces`（仮の取引のテンプレート ID）、`dateWindowDays`、`amountTolerance`（BR-05） |
| `fields.<名前>` | オブジェクト | — | 項目の抽出規則（表 4.5） |

項目の名前は次のものを使う: `amount`、`datetime`、`date`、`merchant`、`description`（引落・出金の内容）、`cardName`、`scheduledDate`、`redebitDate`。これ以外の名前も書けるが、取引生成では使わない（取込ログに残すだけ）。

### 4.5 DD-PAR-04 項目の抽出 `FieldExtractor`

| キー | 既定 | 意味 |
| --- | --- | --- |
| `regex` | — | 正規化済み本文に当てる正規表現。複数行モード（`^`・`$` が行ごと）は常に有効 |
| `group` | 1 | 取り出すキャプチャ番号 |
| `dotAll` | false | `.` が改行にも一致する |
| `joinLines` | false | 取り出した値の改行を消して 1 行にする（HTML の折り返し対策） |
| `formats` | — | 日付書式の候補（DD-PAR-05） |
| `required` | false | 取れなければ `failed(missingField)` |
| `source` | `body` | `subject` にすると件名に当てる |

取り出した値は前後の空白を除く。空文字は「取れなかった」とみなす。正規表現はカタログの読込時に 1 回だけコンパイルし（SAD NFR-03）、コンパイルできないテンプレートは読込エラーにする。

### 4.6 DD-PAR-05 値の変換

**金額 `AmountParser.parse(_:)`**: `,` と空白を除き、先頭の `-` または `▲` を負号として整数にする。`円` が残っていれば除く。整数にならなければ `nil`。例: `"1,280"` → 1280、`"▲500"` → -500。

**日時 `DateParser.parse(_:formats:receivedAt:)`**:

1. 空白を 1 つにまとめ、`formats` を順に試す（`DateFormatter`、`en_US_POSIX`、グレゴリオ暦、Asia/Tokyo、`isLenient = false`）。
2. 書式に年（`y`）がない場合は、年を補う。受信日時の年・前年・翌年の 3 候補のうち、受信日時との差が最も小さいものを選ぶ（12 月に届いた「1/5」は翌年、1 月に届いた「12/28」は前年になる）。
3. どれでも変換できなければ `nil`。
4. 秒以下を切り捨てる（DC-02）。

### 4.7 DD-PAR-03 テンプレートの選択

1. 差出人アドレス（DD-PAR-02）を `match.senders` に含むテンプレートを集める。
2. `priority` の大きい順、同じなら `id` の辞書順に並べる。
3. 件名・本文の条件をすべて満たす最初の 1 つを選ぶ。
4. なければ、差出人がいずれかの発信元（DD-TPL-02）の `senders` に含まれるなら `failed(nil, .noTemplateForSubject)`。どの発信元にも含まれないメールアドレスなら `notApplicable`。
5. DD-PAR-07 差出人がメールアドレスでないとき（ショートカットの「差出人」に連絡先の名前だけが入る場合など）は、全テンプレートを 2. の順に並べ、件名・本文の条件を満たすものを順に解析する。最初に `parsed` か `ignored` になったものを結果とする。すべて `failed` なら最初の `failed` を返す。条件を満たすものが 1 つもなければ、件名・本文がどちらも空なら `failed(nil, .emptyBody)`、そうでなければ `failed(nil, .unknownSender(差出人))` を返す。どちらも未解析トレイに入り、差出人が見える。

### 4.7.1 DD-PAR-08 転送されたメール `ForwardedMail.unwrap(_:) -> MailInput?`（FR-IMP-25）

`TemplateEngine.parse` の最初に呼ぶ。転送でなければ `nil` で、渡されたメールをそのまま解析する。

1. 本文を正規化（DD-PAR-01）し、転送の区切りの行を探す。区切りは「---------- 転送メッセージ ---------」「---------- Forwarded message ---------」「-----Original Message-----」（前後の `-` の数は問わない）と、「転送されたメッセージ:」「Begin forwarded message:」。
2. 区切りの下の空行を飛ばし、「見出し: 値」の行を空行まで読む。見出しは From・差出人・送信者（差出人）、Subject・件名（件名）、Date・日付・送信日時・Sent・To・宛先・Cc（読み捨て）。1 行に見出しがいくつも並んでいるときは、見出しの前で分ける。
3. 差出人からメールアドレス（DD-PAR-02）が取れなければ、転送として扱わない。
4. 件名の行がなければ、転送メールの件名から先頭の「Fwd:」「FW:」「転送:」を外したものを使う。受信日時は転送メールのまま（利用日時は本文から取る）。
5. 取り出した本文にまた区切りがあれば、3 回まで繰り返して内側のメールを取り出す。

取込ログ（`RawMail`）とハッシュ（DD-HSH-02）は、届いた転送メールのまま残す。

```mermaid
flowchart LR
    A["転送メール<br/>差出人: 自分<br/>件名: Fwd: …"] --> B{"区切りの行？"}
    B -- ない --> N["nil（そのまま解析）"]
    B -- ある --> C["見出しの行を読む<br/>From / 件名"]
    C --> D{"差出人にアドレス？"}
    D -- ない --> N
    D -- ある --> E["元のメール<br/>差出人・件名・本文"]
    E --> B
```

二重の記録を防ぐ（DD-IMP-01）: 取引を新しく作る（`insert`）前に、同じテンプレート・口座・利用日時（分まで）・金額の取引を探す。今のメールが転送なら、見つかれば重複。今のメールが転送でなければ、見つかった取引の元のメールが転送のときだけ重複とする（転送が絡まない同じ金額の買い物 2 回は、今までどおり別の取引）。重複のときは、メールを対象外（理由「転送されたメールと元のメールで、同じ取引がもう記録されています」）として残し、`duplicate` を返す。

### 4.7.2 DD-PAR-09 つながった本文の残り `TemplateEngine.remainder(after:catalog:) -> String`（FR-IMP-23）

本文に何通分もつながっているとき、解析した 1 通（`ParsedMail`）より後ろの本文を返す。正規化した本文で、種別ごとの必須項目（表 4.10）と `required` の項目それぞれの最初の一致を探し、いちばん後ろの一致の直後で切る。なくてもよい項目（カード名など）は、次のメールのものに一致することがあるので使わない。

本文が空で、結果が `missingField` か `unknownSender` のときは、理由を `emptyBody` に置き換える（DD-PAR-06）。件名だけで取込しないと決まるもの、件名が合わないもの、金額を書かない振込入金は、今までどおり。

### 4.8 DD-TPL-02 発信元 `issuers.json`

| キー | 発信元の表示名 | 差出人 | 口座の種類 | 自動作成時の名前 | 引落の内容名（初期値） |
| --- | --- | --- | --- | --- | --- |
| `smbc-card` | 三井住友カード（Olive のクレジットモードを含む） | `statement@vpass.ne.jp` | card | 三井住友カード | `ミツイスミトモカード`、`SMBCカード` |
| `jre-card` | JRE CARD（ビューカード） | `viewcard@mail.viewsnet.jp` | card | JRE CARD | `ビユーカード`、`ビューカード` |
| `smbc-bank` | 三井住友銀行 | `smbc_service@dn.smbc.co.jp` | bank | 三井住友銀行 | — |

`Issuer` 型は上の列に加えて `guide`（取込設定の画面に出す説明文）と `defaultBilling`（自動で作るカードの締め日・引落日。`smbc-card` は月末締め・翌月 26 日、`jre-card` は月末締め・翌々月 4 日、銀行は `nil`）を持つ（FR-BAL-12）。取込設定の差出人一覧（FR-IMP-15）はこのファイルから作る。

### 4.9 DD-TPL-03 テンプレートカタログ `TemplateCatalog`

- `TemplateCatalog.load(from: TemplateSource) -> Result<TemplateCatalog, CatalogError>`
- 読み込み時に検証する: JSON の形、`issuer` の存在、正規表現のコンパイル、`record.type` に必要な項目の定義（表 4.10）、`reconcile.replaces` の存在、`defaultCategory`・`categoryRules[].category` が `DefaultCategories` の `key` にあること。1 つでも誤りがあれば、どのファイルのどこが誤りかを `CatalogError` で返す。
- 同じ `id` が複数あれば `version` の大きい方を残す。
- アプリは起動時に 1 回だけ読み、取込のたびには読まない。

### 4.9.1 DD-TPL-04 同梱テンプレートの提供 `BundledTemplateSource`

`TemplateSource` の実装。KakeiboCore の `Bundle.module` から `Templates/*.json`（`issuers.json` を除く）をファイル名の順に、`Templates/issuers.json` を発信元として返す。アプリと単体試験で同じファイルを使う（SAD 7.1 節）。

### 4.10 種別ごとに必要な項目

| `record.type` | 必須の項目 | 任意の項目 |
| --- | --- | --- |
| `cardSpend` | `amount`、`datetime` か `date` のどちらか | `merchant`、`cardName` |
| `deposit` | なし（`amount` は `amountRequired` に従う） | `amount`、`datetime`、`date`、`description` |
| `withdrawal` | `amount` | `datetime`、`date`、`description` |
| `debit` | `scheduledDate`、`amount`、`description` | |
| `debitFailed` | `date`、`amount`、`description`、`redebitDate` | |

ここで「必須」は、テンプレートの `fields` で `required: true` を付けなくても必須として扱う。日時がない種別では受信日時で補う（FR-IMP-07）。

### 4.11 DD-TPL-05 同梱するテンプレート

正規表現は正規化（DD-PAR-01）**後**の本文に当てる。「確認」の列が「実メール」のものは、作者の実メール（2026-12-14 受信分）で書式を確かめた。

| No. | ファイル | 確認 | 一致条件 | 主な項目と正規表現 |
| --- | --- | --- | --- | --- |
| 1 | `smbc-card-usage.json` | 実メール | 差出人 `statement@vpass.ne.jp`、件名に `ご利用のお知らせ` | `cardName`: `([^\n。]+?)についてカードの利用内容`<br/>`datetime`: `ご利用日時:\s*(\d{4}/\d{1,2}/\d{1,2} \d{1,2}:\d{2})`（書式 `yyyy/M/d H:mm`）<br/>`merchant`（group 1）と `amount`（group 2）: `ご利用日時:[^\n]*\n([\s\S]{1,80}?)\s*(?:\(買\s*物\)\s*)?(-?[\d,]+)円`（`joinLines`。金額の前の利用区分「(買物)」は店名に含めない） |
| 2 | `smbc-card-threshold.json` | 実メール | 同じ差出人、件名に `一定金額到達` | `action: ignore`。取込ログ用に `cumulativeAmount`: `([\d,]+)円\s*\n?\((\d{4}/\d{1,2}/\d{1,2})時点\)` を持つ（v1 の FR-REC-03 で使う） |
| 3 | `smbc-deposit.json` | 実メール | 差出人 `smbc_service@dn.smbc.co.jp`、件名に `振込入金のお知らせ` | `type: deposit`、`amountRequired: false`、`defaultMerchant: 振込入金`、`defaultCategory: income.other`。実メールには金額がないが、将来載ったときのため `amount`: `(?:お?振込金額|ご?入金金額|金額):\s*(-?[\d,]+)円` を持つ |
| 4 | `jre-card-sokuho.json` | 仮 | 差出人 `viewcard@mail.viewsnet.jp`、件名に `速報` | `status: provisional`、`datetime`: `ご?利用日時:\s*(\d{4}/\d{1,2}/\d{1,2} \d{1,2}:\d{2})`、`amount`: `ご?利用金額:\s*(-?[\d,]+)円`、`cardName`: `カード名称?:\s*([^\n]+)`、`defaultMerchant: JRE CARD（速報）` |
| 5 | `jre-card-kakuho.json` | 仮 | 同じ差出人、件名に `確報` | `date`: `ご?利用日:\s*(\d{4}/\d{1,2}/\d{1,2})`、`amount`: 同上、`merchant`: `(?:ご?利用先|加盟店名?):\s*([^\n]+)`、`reconcile: { replaces: jre-card-sokuho, dateWindowDays: 3, amountTolerance: 0.1 }` |
| 6 | `smbc-debit-notice.json` | 仮 | 差出人 `smbc_service@dn.smbc.co.jp`、件名に `引落`、件名に `未済`・`残高不足` を含まない | `type: debit`、`scheduledDate`: `お?引落(?:予定)?日:\s*(\d{4}年\d{1,2}月\d{1,2}日|\d{4}/\d{1,2}/\d{1,2})`（書式 `yyyy年M月d日`、`yyyy/M/d`）、`amount`: `お?引落(?:予定)?金額:\s*(-?[\d,]+)円`、`description`: `(?:お?引落内容|内容):\s*([^\n]+)` |
| 7 | `smbc-debit-failed.json` | 仮 | 同じ差出人、件名に `未済` か `残高不足`、`priority: 10` | `type: debitFailed`、`date`、`amount`、`description` は No.6 と同様、`redebitDate`: `再引落(?:予定)?日:\s*(\d{4}年\d{1,2}月\d{1,2}日|\d{4}/\d{1,2}/\d{1,2})` |
| 8 | `smbc-withdrawal.json` | 仮 | 同じ差出人、件名に `出金` | `type: withdrawal`、`amount`: `(?:お?出金金額|お?取引金額|金額):\s*(-?[\d,]+)円`、`description`: `(?:お?取引内容|内容):\s*([^\n]+)`、`merchantFields: [description]`、`defaultMerchant: 出金` |
| 9 | `smbc-transfer-accepted.json` | 仮 | 同じ差出人、件名に `受付完了` | `type: withdrawal`、`amount`: `(?:お?振込金額|お?送金金額|お?取引金額|金額):\s*(-?[\d,]+)円`（必須。TBD-04）、`description` は No.8 と同様、`defaultMerchant: 振込` |

No.1 の店名と金額をまとめて取る正規表現は、実メールで店名が「モバイルＰＡＳＭＯチャージ（買」「物）」の 2 行に折り返されていたことへの対策。`[\s\S]{1,80}?` は最短一致なので、店名の直後の金額で止まる。

---

## 5. 重複判定（DD-HSH）

| DD | 内容 |
| --- | --- |
| DD-HSH-01 | `SHA256.hash(_ data: [UInt8]) -> [UInt8]`、`hexDigest(_:) -> String`（小文字 16 進）。FIPS 180-4 のとおりに実装する（SAD AD-12） |
| DD-HSH-02 | `MailHasher.hash(_ mail: MailInput) -> String` = SHA-256（UTF-8 の「差出人アドレス（DD-PAR-02）」＋ LF ＋「受信日時の ISO 8601（UTC、秒まで）」＋ LF ＋「本文（正規化しない）」） |

---

## 6. 取引の生成（DD-BLD）

### 6.1 DD-BLD-01 `TransactionBuilder.build(_:context:) -> BuildPlan`

入力は `ParsedMail` と `BuildContext`（口座一覧、カテゴリ一覧、`Clock`、新しい ID を作る関数）。出力は次のどれか。

```swift
public enum BuildPlan: Equatable, Sendable {
    case insert(Transaction, accountChanges: [Account])
    case reconcileProvisional(Transaction, spec: ReconcileSpec, accountChanges: [Account])
    case markDebitFailed(FailedDebitSpec, accountChanges: [Account])
}
```

| 項目 | 決め方 |
| --- | --- |
| `type` | `cardSpend` → `cardSpend`、`deposit` → `deposit`、`withdrawal` → `withdrawal`、`debit` → DD-BLD-03 で `cardPayment` か `otherDebit` |
| `status` | `debit` は `scheduled`、それ以外はテンプレートの `status` |
| `accountId` | DD-BLD-02 |
| `transferAccountId` | `cardPayment` のときだけ、DD-BLD-03 で一致したカード |
| `amount`・`amountNeedsInput` | 金額が取れれば その値・false。取れず `amountRequired == false` なら 0・true（BR-15） |
| `merchant`・`merchantNeedsInput` | `merchantFields` を順に試し、最初に取れた値。なければ `defaultMerchant`。`debit` でまだ空なら `description` の値。値が `merchantPlaceholderPattern` に一致したら空にする。最終的に空で、かつ `cardSpend` のときだけ `merchantNeedsInput = true`（引落・入出金は内容名や既定の名前で足りるため） |
| `debitLabel` | `debit` のとき `description` の値 |
| `occurredAt` | `debit` は `scheduledDate`、それ以外は `datetime` → `date` → 受信日時の順 |
| `effectiveAt` | DD-BLD-04 |
| `categoryId` | DD-BLD-05 |
| `rawMailId`・`templateId` | 取込ログの ID とテンプレート ID |
| `createdAt`・`updatedAt` | `clock.now` |

### 6.2 DD-BLD-02 口座の特定 `AccountResolver`（FR-IMP-22）

```mermaid
flowchart TD
    A["発信元キーが同じで<br/>アーカイブされていない口座"] --> B{"本文に<br/>カード名がある？"}
    B -- はい --> C{"mailAliases に<br/>一致する口座がある？"}
    C -- はい --> USE["その口座を使う"]
    C -- いいえ --> D{"mailAliases が空の<br/>口座がある？"}
    D -- はい --> ADOPT["sortOrder 最小のものに<br/>カード名を足して使う<br/>（口座の更新）"]
    D -- いいえ --> NEW
    B -- いいえ --> E{"候補がある？"}
    E -- はい --> FIRST["sortOrder 最小のものを使う"]
    E -- いいえ --> NEW["口座を新規作成<br/>名前 = カード名 か 発信元の既定名<br/>種類・引落の内容名 = 発信元の初期値"]
```

新規作成・更新した口座は `accountChanges` に入れ、取引と同じ保存単位で保存する。

### 6.3 DD-BLD-03 口座引落の振り分け `DebitClassifier`（BR-03）

`classify(description:cards:) -> UUID?`: `TextNormalizer.key(description)` が、いずれかのカード（`kind == card`、アーカイブを除く）の `debitLabels` の `key` を**含む**とき、そのカードの ID を返す。複数のカードに一致したら、一致した内容名の長いもの → `sortOrder` の小さいものを選ぶ。どれにも一致しなければ `nil`（その他の引落）。

### 6.4 DD-BLD-04 反映日時（BR-13）

| 場面 | `effectiveAt` |
| --- | --- |
| 取込の `cardSpend`・`deposit`・`withdrawal` | 受信日時 |
| 取込の口座引落 | `scheduledDate` の 0:00（`Clock.calendar`） |
| 速報と照合した確報 | 速報の `effectiveAt` を引き継ぐ（DD-REC-01） |
| 手入力（DD-UPD-01） | 日付が今日なら `clock.now`、それ以外はその日の 12:00 |

### 6.5 DD-BLD-05 カテゴリ

1. 店名が `categoryRules` のどれかの `pattern` に一致したら、その `category`（key）のカテゴリ。
2. なければ `defaultCategory`。
3. それもなければ、支出なら `uncategorized`、入金なら `income.other`。
4. `cardPayment` は家計簿に計上しないので、カテゴリ `cardPayment` 用の `cash.cardpayment` を付ける（表示用）。

---

## 7. 照合（DD-REC）

### 7.1 DD-REC-01 速報と確報 `ProvisionalMatcher.match(confirmed:candidates:spec:calendar:) -> UUID?`（BR-05）

候補の条件（すべて満たす）:

- `type == cardSpend`、`status == provisional`、`templateId == spec.replaces`
- `accountId` が確報と同じ
- 利用日（`occurredAt` の日付）の差の絶対値 ≤ `spec.dateWindowDays`
- 金額の差の絶対値 ≤ `速報の金額 × spec.amountTolerance`（境界を含む。小数は切り捨てずに比べる）

並べ替え: 金額の差（小さい順）→ 日付の差（小さい順）→ `occurredAt`（古い順）→ `id`（文字列の昇順）。先頭を返す。候補がなければ `nil`。

照合できたら、速報の取引の `amount`・`occurredAt`・`merchant`（確報で取れた場合のみ）・`merchantNeedsInput`・`templateId`・`rawMailId`・`updatedAt` を確報の値で上書きし、`status = confirmed` にする。`id`・`effectiveAt`・`categoryId`・`tagIds`・`memo`・`excluded` は残す。ただし速報の `categoryId` が未分類（か `nil`）のときは、確報の店名で決まったカテゴリ（DD-CLS-01）を入れる。速報には店名が載らないため。

取込ユースケースは、候補を `TransactionQuery(occurredFrom: 利用日 − 窓日数, occurredTo: 利用日 + 窓日数 + 1 日, accountIds: [カード], types: [cardSpend], statuses: [provisional], templateIds: [replaces])` で読む（SAD 7.4 節）。

### 7.2 DD-REC-02 未済通知 `FailedDebitMatcher.match(spec:candidates:calendar:) -> UUID?`（BR-09）

候補の条件: `type` が `cardPayment` か `otherDebit`、`accountId` が同じ銀行口座、`amount` が同じ、`occurredAt` の日付が未済通知の引落日と同じ、`debitLabel` の `key` と通知の内容の `key` が一致（どちらかがもう一方を含む）。`status` は問わない。複数あれば `createdAt` の新しいもの。

一致したら `status = failed`、`occurredAt = effectiveAt = 再引落日の 0:00`。一致しなければ、取込ユースケースは取込ログを `failed`（理由「該当する引落がない」）にして未解析トレイへ入れる。

### 7.3 DD-REC-03 内容名の学習 `DebitLabelLearner.learn(label:card:) -> Account?`（BR-06）

`key(label)` がカードの `debitLabels` のどれかの `key` と一致すれば何もしない（`nil`）。しなければ `label`（正規化済み）を末尾に足したカードを返す。

### 7.4 DD-REC-04 手入力の請求額と事前通知 `ManualCardPaymentMatcher`（BR-17）

`match(notice:candidates:calendar:)`: 事前通知から作ったカード代金と同じカードの、元メールのない（`rawMailId == nil`）カード代金で、取引日の差が 10 日以内のものを候補とし、差が最も小さいもの（同じなら `createdAt` の古いもの）を返す。`apply(notice:onto:now:)`: 候補の ID・カテゴリ・タグ・メモ・`createdAt` を残し、金額（通知に金額がなければ手入力のまま）・取引日・反映日時・状態・口座・内容名・店名・`rawMailId`・`templateId` を通知の値にする。

DD-IMP-01 は、取引生成の結果が `insert` のカード代金のとき、取引日の前後 10 日の同じカードのカード代金を読み、これに当たれば新しく作らずに直した取引を保存する。

### 7.5 DD-DOM-11, DD-CLS-01・02 店名のルール（FR-CAT-05, 06）

`MerchantRule`（SRS 7.1 の CategoryRule）: `id`、`pattern`（店名）、`match`（`exact` 同じ名前 / `prefix` この文字で始まる / `contains` この文字を含む）、`categoryId`、`updatedAt`。

`MerchantClassifier.match(merchant:rules:)`（DD-CLS-01）: 店名とルールを `TextNormalizer.key`（全角・半角、大文字・小文字、空白を区別しない）で比べる。複数に合えば、`exact` → `prefix` → `contains` の順、同じなら文字の長いもの、それも同じなら `updatedAt` の新しいものを使う。`categoryId(merchant:type:rules:categories:)` は支出に収入のカテゴリ（とその逆）を付けず、カード代金と振替では `nil` を返す。取引生成（`resolveCategory`）は、カード代金の決まり → 店名のルール → テンプレートの `categoryRules` → `defaultCategory` の順に決める。

`MerchantRuleLearner.learn(...)`（DD-CLS-02）: `setCategory` と `save(draft)` でカテゴリが変わったとき、変える前の店名の `exact` のルールを作る。同じ店名の `exact` のルールがあれば、そのカテゴリを書き換える。取引の保存と同じ `ChangeSet` に入れる。次のときは作らない: 元メールのない取引、店名が空、店名の代わりにテンプレートが入れる決まり文句（`defaultMerchant`。「出金」「JRE CARD(速報)」など）、未分類への変更、振替・カード代金、今のルールですでに同じカテゴリになる店。

```mermaid
flowchart LR
    M["メールの取引<br/>TEST MART・未分類"] --> U["ユーザーが<br/>カフェに変える"]
    U --> R["ルールを作る<br/>TEST MART → カフェ"]
    N["次のメール<br/>TEST MART"] --> C{"ルールに<br/>合うか"}
    R --> C
    C -->|合う| K["カフェで記録"]
    C -->|合わない| T["テンプレートの決まり<br/>（なければ未分類）"]
```

### 7.6 DD-DOM-12, DD-FIX-01 毎月決まった支払い（FR-FIX-01）

`FixedCost`（SRS 7.1 の RecurringTemplate）: `id`、`name`、`amount`、`day`（1〜31）、`accountId`（`nil` は現金など）、`categoryId`、`memo`、`startMonth`、`recordedThrough`（記録が済んだ最後の月）。

`FixedCostScheduler.due(_:accounts:now:calendar:)`: `recordedThrough` の次の月（なければ `startMonth`）から今月まで、支払日の 0:00（その日がない月は月末）が今以前の月ごとに取引を 1 件作り、`recordedThrough` を進める。

| 項目 | 値 |
| --- | --- |
| `id` | 支払いの ID と月から決まる ID。重ねて動いても同じ取引になる |
| `type` | カード → `cardSpend`、銀行 → `otherDebit`、口座なし → `withdrawal` |
| `status` | `confirmed` |
| `occurredAt`・`effectiveAt` | 支払日の 0:00 |
| `merchant` | `name` |

取引と `recordedThrough` は 1 回の `commit` で保存する。`recordedThrough` があるので、記録した取引を消しても、「取引を消す」をしても、同じ月は作り直さない。iOS はアプリを決まった日に必ず動かすことができないので、アプリを開いたときとメールの取込で動いたときに実行する（DD-MNT-01）。

---

## 8. 残高・集計・予算（DD-BAL・DD-CAL）

### 8.1 DD-BAL-01 状態の解決 `StatusResolver`

```swift
static func effectiveStatus(_ t: Transaction, now: Date) -> TransactionStatus
// scheduled / failed で now >= effectiveAt なら confirmed、それ以外は status のまま（BR-04, BR-09）
static func isStaleProvisional(_ t: Transaction, now: Date, staleDays: Int, calendar: Calendar) -> Bool
// status == provisional かつ occurredAt から staleDays 日以上たった（BR-02 の「未確定」）
```

### 8.2 DD-BAL-02 推定残高 `BalanceCalculator.estimatedBalance(accountId:anchor:transactions:now:) -> Yen`（BR-07）

```mermaid
flowchart LR
    A["基準点<br/>（なければ 0 円・日時なし）"] --> S["合計"]
    T["反映日時 > 基準日時<br/>かつ 反映日時 ≤ now<br/>かつ 状態（DD-BAL-01）= 確定"] --> P["＋ deposit（accountId = 口座）<br/>＋ transfer（transferAccountId = 口座）"]
    T --> M["− withdrawal / otherDebit / cardPayment（accountId = 口座）<br/>− transfer（accountId = 口座）"]
    P --> S
    M --> S
```

`excluded`（計算対象外）は残高に含める（FR-TRX-03）。`amountNeedsInput` の取引は金額 0 なので自然に影響しない（BR-15）。

### 8.3 DD-BAL-03 カードの未払い額 `BalanceCalculator.cardUnpaid(cardId:anchor:transactions:now:) -> Yen`（BR-11）

基準額 ＋ Σ（`cardSpend`、`accountId = カード`、状態が仮か確定、反映日時 > 基準日時）− Σ（`cardPayment`、`transferAccountId = カード`、状態（DD-BAL-01）が確定、反映日時 > 基準日時 かつ ≤ now）。

### 8.4 DD-BAL-04 次の引落予定 `BalanceCalculator.nextDebit(cardId:transactions:now:) -> Transaction?`（FR-BAL-09）

`cardPayment`、`transferAccountId = カード`、状態（DD-BAL-01）が予定か未済のもののうち、`effectiveAt` が最も早いもの。

### 8.5 DD-CAL-01 月の集計 `LedgerCalculator.monthSummary(month:transactions:categories:now:calendar:) -> MonthSummary`（BR-10）

- 対象: `occurredAt` がその月にあり、`excluded == false`、状態（DD-BAL-01 で `now` 時点）が仮か確定。
- 支出: `type` が `cardSpend`・`otherDebit`・`withdrawal`。収入: `deposit`。
- 内訳: 支出を大項目（カテゴリの親。親がなければ自分。カテゴリなしは `uncategorized`）ごとに合計し、金額の大きい順。割合は合計に対する比（合計 0 なら 0）。
- 戻り値: `expense`、`income`、`balance = income − expense`、`breakdown: [(categoryId, amount, ratio)]`。

### 8.6 DD-CAL-02 前月比 `LedgerCalculator.compare(current:previous:) -> Yen`

`current.expense − previous.expense`（FR-SUM-02）。

### 8.7 DD-CAL-03 予算の状況 `BudgetCalculator.statuses(month:budgets:summary:) -> [BudgetStatus]`

1. 予算を対象（全体、または大項目カテゴリ）ごとにまとめ、`month == 対象月` のものがあればそれ、なければ `month == nil` のものを使う（FR-BUD-02）。
2. 使った額: 全体は `summary.expense`、カテゴリはその大項目の支出。
3. 消化率 = 使った額 ÷ 予算額（予算額 0 以下なら 0）。

### 8.8 DD-CAL-04 1 日あたりの使える額（FR-BUD-04）

`dailyAllowance(budget:spent:month:now:calendar:) -> Yen?`: 対象月が今月でなければ `nil`。残り日数 = 月の日数 − 今日の日 + 1。`max(0, 予算 − 使った額) / 残り日数` の整数除算（切り捨て）。

### 8.9 DD-CAL-05 予算通知の判定 `BudgetAlertEvaluator.evaluate(statuses:logs:month:) -> (notices, newLogs)`（FR-BUD-05）

閾値 80・100 のうち、消化率 × 100 ≥ 閾値で、`(budgetId, month, 閾値)` のログがないものを「新たに達した」とする。新たに達した閾値があれば、そのうち**最も大きい閾値だけ**を通知し、新たに達したすべての閾値をログに残す（80 と 100 を同時に超えたら 100 の通知 1 件）。

### 8.10 DD-BIL-01 請求の期間 `BillingSchedule`（BR-16）

| 関数 | 内容 |
| --- | --- |
| `period(closingMonth:billing:calendar:)` | 前月の締め日の翌日 0:00 〜 その月の締め日の翌日 0:00（含まない）。締め日・引落日が月の日数を超えたら月末。引落月 = 締め月 + `paymentMonthOffset`。引落予定日は `nextBusinessDay` でずらす |
| `period(dueMonth:billing:calendar:)` | 締め月 = 引落月 − `paymentMonthOffset` として上を呼ぶ |
| `period(containing:billing:calendar:)` | 日時の月を締め月として作り、`end` 以降なら翌月、`start` より前なら前月を締め月にする |
| `isHoliday(_:calendar:)`・`nextBusinessDay(_:calendar:)` | 土日と 12/31〜1/3 を休みとし、休みなら翌日へ（最大 10 日）。祝日は見ない |

### 8.11 DD-BIL-02 請求 `CardBillCalculator`（BR-17, BR-18）

`bills(card:transactions:now:calendar:from:) -> [CardBill]`: 締め日のないカードは空。カード支出（このカードの、仮・確定。計算対象外も含む）は `period(containing: occurredAt)` の請求に足す。カード代金（`transferAccountId` がこのカード）は `dueMonth(of:)` で結びつける。`dueMonth(of:)` は取引日の月とその前後の月の引落予定日のうち最も近いものを選び、差が 10 日（`matchWindowDays`）を超えたら `nil`。今の利用期間の請求は支出がなくても作る。締め済みで `now` が引落予定日の翌日 0:00 より前の請求（今の請求から 1〜`paymentMonthOffset + 1` 回前）も、記録がなくても作る（使い始める前の利用分の請求額を入れられるように）。`from` より前の引落月は除き、引落月の古い順に返す。

| 条件 | 金額 | 状態 |
| --- | --- | --- |
| 結びついた引落があり、すべて反映済みで確定 | 引落の合計 | `paid`（引落済み） |
| 結びついた引落がある（上以外。未済を含む） | 引落の合計 | `confirmed`（確定） |
| 引落なし、`now < end` | 支出の合計 | `open`（集計中） |
| 引落なし、`end ≤ now <` 引落予定日の翌日 0:00 | 支出の合計 | `closed`（締め済み） |
| 引落なし、それ以降 | 支出の合計 | `missing`（引落の記録なし） |

`scheduled(card:anchor:transactions:now:calendar:) -> ScheduledDebit`: 締め日のないカードは `cardUnpaid`（DD-BAL-03）を `unconfirmed` に入れる。あるカードは引落月が今月の 2 か月前（`lookbackMonths`）以降で `paid` でない請求の金額を、`confirmed` は状態が確定のもの、`unconfirmed` はそれ以外に足す。

### 8.12 DD-BIL-03 使えるお金と推移 `AvailableMoneyCalculator`（BR-18, BR-19）

`compute(accounts:anchors:transactions:now:calendar:) -> AvailableMoney`: アーカイブしていない口座ごとに、`now` 以前の最新の基準点を使い、銀行は DD-BAL-02、カードは DD-BIL-02 の `scheduled` を足す。`available = bankTotal − cards.total`。

`history(accounts:anchors:transactions:now:calendar:maxMonths: 12) -> [Point]`: 最初の月は基準点の最も古い日時の月（基準点がなければ取引の最も古い反映日時の月）と、12 か月前のうち遅い方。各月の時点 `at` は翌月 1 日 0:00（今月は `now`）。取引は `min(createdAt, effectiveAt) ≤ at` のもの（その時点で記録済みか反映済み）だけを使い、`compute(now: at)` を呼ぶ。

---

## 9. 取込ユースケース（DD-IMP）

### 9.1 DD-IMP-01 `ImportUseCase.execute(_ mail: MailInput) async -> ImportOutcome`

```mermaid
flowchart TD
    S(["開始"]) --> H["hash = MailHasher.hash（DD-HSH-02）"]
    H --> D{"store.rawMailExists(hash)"}
    D -- ある --> DUP(["duplicate を返す（何も保存しない）"])
    D -- ない --> P["outcome = TemplateEngine.parse（DD-PAR-06）"]
    P -- notApplicable / ignored --> IG["取込ログ（ignored）を commit"] --> RIG(["ignored を返す"])
    P -- failed --> FL["取込ログ（failed・理由）を commit<br/>notifyUnparsed"] --> RF(["failed を返す"])
    P -- parsed --> B["plan = TransactionBuilder.build（DD-BLD-01）"]
    B -- insert --> CS["ChangeSet = 取込ログ（success）＋取引＋口座"]
    B -- reconcileProvisional --> RC["候補を読み ProvisionalMatcher<br/>一致: 速報を上書き / 不一致: 新規"] --> CS
    B -- markDebitFailed --> FD["候補を読み FailedDebitMatcher"]
    FD -- 一致 --> CS
    FD -- 不一致 --> FL
    CS --> C{"store.commit"}
    C -- 失敗 --> FL2["取込ログ（failed・保存エラー）を commit<br/>notifyUnparsed"] --> RF
    C -- 成功 --> N["notifyRecorded（DD-NTC-01）"]
    N --> BG{"支出の取引？"}
    BG -- はい --> BA["予算通知の判定（DD-CAL-05）<br/>ログを commit・notifyBudget"] --> OK
    BG -- いいえ --> OK(["recorded を返す"])
```

- 取込ログの `body` はそのまま保存する（保持日数を過ぎたら DD-MNT-01 が消す）。
- 予算通知の処理で失敗しても、取込の結果は `recorded` のままにする（取引はすでに保存済み）。
- 例外は外に出さない（SAD AD-09）。

### 9.1.1 DD-IMP-04 まとめて渡ったメール `MailBatch.split(_:) -> Split`（FR-IMP-23）

オートメーションが一度に何通も受け取ると、ショートカットの「差出人」「件名」に全員分が改行でつながって渡り、本文も全員分がつながる（2026-12-16 に実機で確認）。`execute` は最初にこれを分ける。

```mermaid
flowchart TD
    S(["execute(mail)"]) --> SP{"MailBatch.split"}
    SP -- "single（差出人が 1 行）" --> ONE["1 通として DD-IMP-01 の流れ"]
    SP -- "unsplittable（件名の行数が合わない）" --> F1["全体を failed（unsplittableBatch）で取込ログに残す"]
    SP -- "items（差出人 i と件名 i の組）" --> L["i = 1…n を順に"]
    L --> P{"全体の本文では解析できるのに<br/>残りの本文では解析できない？"}
    P -- はい --> F2["failed（ambiguousBatch）で取込ログに残す"]
    P -- いいえ --> ONE2["残りの本文を読んで DD-IMP-01 の流れ<br/>読んだ分を除く（DD-PAR-09）"]
    F2 & ONE2 --> R(["結果は、ignored・duplicate でない最初のもの<br/>なければ最初のもの"])
```

- 差出人は空行を除いて 2 行以上のとき、まとめ渡しとみなす。件名は前後の空白を除いてから改行で分ける。
- 重複の判定（DD-HSH-02）は、1 通ずつ `MailHasher.hash(item, part: "i/n 件名")` で行う。`part` が `nil`（1 通だけ）のときは従来と同じ値になる。
- 本文は差出人と同じ順につながっているとみなす。取込ログの本文とハッシュは、つながったままの全体を使う（前の版と同じ値になり、版を上げても二重にならない）。
- 差出人が 1 行（`single`）でも、本文から日付を取るテンプレートなら、残りの本文を同じテンプレートで読めなくなるまで読み、2 件目からも記録する（`part` は `#2`, `#3`…）。日時・口座・金額が同じ取引があれば記録しない。転送されたメールではしない。

### 9.1.2 DD-IMP-05 もう一度読む `reread(rawMailId:) -> ImportOutcome`（FR-IMP-24）

対象外・未解析で本文が残っているメールを、今のテンプレートでもう一度読む。記録済み（`success`）か本文が `nil` なら `.failed(.notRereadable)`。

```mermaid
flowchart TD
    A([reread]) --> B{"記録済みでない<br/>本文がある"}
    B -- No --> X(["failed(notRereadable)"])
    B -- Yes --> S{"MailBatch.split"}
    S -- single --> O["executeOne(part: reread 元の id)"]
    S -- items --> M["executeBatch（1 通ずつ part: i/n 件名）"]
    S -- unsplittable --> F["failOne(part: reread 元の id)"]
    O & M & F --> R["元のメールを処理済み（isResolved）にする"]
    R --> Z([結果を返す])
```

- 1 通のメールは `part` に元のメールの id を入れるので、元のハッシュと重ならず、2 回読むと 2 回目は `duplicate` になる。
- まとめ渡しは 1 通ずつのハッシュ（DD-IMP-04）を使うので、ショートカットから同じものがもう一度渡っても二重にならない。
- 理由が `ambiguousBatch` のメールは、本文に全員分がつながっている。もう記録してある取引（同じテンプレート・口座・日時・金額）を除いて残りだけを記録し、新しく記録するものがなければ未解析のまま残す。
- 元のメールは消さずに残す（結果は元のまま、`isResolved` を `true`）。保存に失敗したときは処理済みにしない。
- `ImportService.reread(rawMailId:)` は取込と同じ順番待ちに並べる（DD-IMP-02）。

### 9.2 DD-IMP-02 直列化 `ImportService`

`actor ImportService` が `ImportUseCase` を持ち、`importMail(_:)` を 1 件ずつ順番に処理する。アクターは `await` の間に別の呼び出しが割り込めるので、前の処理の `Task` を待ってから次を始める（タスクの連鎖）。これで「重複判定 → 保存」の間に同じメールが割り込むことはない（SAD 8 章）。

### 9.3 DD-IMP-03 結果 `ImportOutcome` と App Intent が返す文字列（IF-01）

| ケース | 文字列の例 |
| --- | --- |
| `recorded(summary)` | `記録しました: Olive/クレジット 100円 モバイルPASMOチャージ` |
| `recorded`（要入力あり） | `記録しました（金額を入力してください）: 三井住友銀行 振込入金` |
| `reconciled(summary)` | `確定しました: JRE CARD 980円 ○○` |
| `debitFailed(summary)` | `引落未済を記録しました: 三井住友銀行 52,000円 ミツイスミトモカード（再引落 1/5）` |
| `duplicate` | `取込済みのメールです` |
| `ignored` | `対象外のメールです` |
| `failed(.emptyBody)` | `メールの中身が空でした。未解析トレイを確認してください` |
| `failed(.storeError)` | `保存できませんでした。未解析トレイになければ、次にアプリを開いたときに取り込みます` |
| `failed(reason)` | `解析できませんでした。未解析トレイを確認してください` |

金額の表示は `showAmountInNotification` に関係なく文字列に含める（ショートカットの実行結果はユーザーにしか見えないため）。

---

## 10. 取引の更新・通知の文言（DD-UPD・DD-NTC）

### 10.1 DD-UPD-01 `TransactionUpdater`

| 操作 | 内容 | 由来 |
| --- | --- | --- |
| `applyNoteInput(transactionId:text:)` | DD-UPD-02 で分けた値を反映する。金額を入れたら `amountNeedsInput = false`、店名を入れたら `merchantNeedsInput = false`。メモは既存のメモがあれば改行して後ろに足す。タグは名前（正規化）で探し、なければ作る | FR-NTF-02, 05, 06, IF-03 |
| `setCategory(transactionId:categoryId:)` | カテゴリを変える。店名のルールを作る（DD-CLS-02） | FR-NTF-03, FR-CAT-06 |
| `save(_ draft: TransactionDraft)` | 手入力の追加・編集。反映日時は DD-BLD-04 の手入力の規則。編集では `createdAt` を残す | FR-TRX-01, 02 |
| `saveMerchantRule(_:)`・`deleteMerchantRule(id:)` | 店名のルールの追加・変更・削除。空の店名はエラー。同じ店名・同じ一致のしかたのルールは置き換える | FR-CAT-05 |
| `saveFixedCost(_:)`・`deleteFixedCost(id:)` | 毎月の支払いの追加・変更・削除。名前が空、金額が 0 以下、日が 1〜31 でないときはエラー。`recordedThrough` は保存済みの値を残す。記録済みの取引は変えない | FR-FIX-01 |
| `delete(transactionId:)` | 取引だけを消す。取込ログは残し、`transactionId` を外す | DR-03 |
| `convertToTransfer(transactionId:counterAccountId:)` | 入金なら `accountId = 振替元（counter）`、`transferAccountId = 元の口座`。即時出金なら `transferAccountId = 振替先（counter）`。`type = transfer` | FR-TRX-05 |
| `reclassifyDebit(transactionId:asCardPaymentOf:)` | `otherDebit` を `cardPayment` にし、`transferAccountId = カード`。DD-REC-03 で内容名を学習 | FR-BAL-06, BR-06 |
| `reclassifyDebitAsOther(transactionId:)` | `cardPayment` を `otherDebit` に戻す（学習した内容名は消さない） | BR-06 |
| `addAnchor(accountId:amount:)` | 基準点（`at = clock.now`）を足す | FR-BAL-03, BR-08 |
| `createFromRawMail(rawMailId:draft:)` | 未解析トレイのメールから取引を作り、取込ログを `isResolved = true`・`transactionId` 付きにする | FR-IMP-14 |
| `discardRawMail(rawMailId:)` | `isResolved = true` にする（ログは残す） | FR-IMP-14 |
| `setCardBillAmount(cardId:dueMonth:amount:debitDate:)` | 金額 ≥ 0、締め日の設定、引落日が引落予定日の前後 10 日以内を確かめる。その請求に結びつくカード代金（DD-BIL-02）があれば金額・日付を直し、なければ引落口座（未設定ならエラー）から `scheduled` のカード代金を作る（内容名 = カードの最初の内容名、カテゴリ = カード代金）。日付は `debitDate`（既定は引落予定日）の 0:00。確定・未済だったものは予定に戻す | FR-BAL-14 |
| `addCardShortfall(cardId:dueMonth:amount:countAsExpense:memo:)` | 金額 > 0。その請求の利用期間の中（今が期間内なら今、そうでなければ最終日の 12:00）に、店名「メールで届かなかった分」・未分類のカード支出（確定）を作る。`countAsExpense` が false（既定）なら計算対象外 | FR-BAL-15 |
| `mergeAccount(sourceId:into:)`（DD-UPD-04, FR-BAL-17） | 同じ口座・違う種類はエラー。まとめ先に、発信元（なければ）・メール上の名前と引落の内容名（重ならないものを足す）・締め日と引落口座（なければ）を移す。元の口座が関わる取引（`accountId`・`transferAccountId`）と、元の口座を引落口座にしているカードをまとめ先に付け替え、元の口座はメール上の名前を空にしてアーカイブする。残高の補正は移さない。1 回の `commit` |

どの操作も、変更をまとめた `ChangeSet` を 1 回 `commit` する。

### 10.2 DD-UPD-02 テキスト入力の分解 `NoteInputParser.parse(_:needsAmount:needsMerchant:) -> NoteInput`（IF-03）

1. 文字列を正規化（DD-PAR-01）する。`＃` も `#` になる。
2. 空白で語に分け、`#` で始まる語（`#` だけの語は除く）をタグにする（`#` を除いた名前、重複は除く）。
3. `needsAmount` なら、残りの語のうち最初に金額として読める語（`^-?[\d,]+円?$`）を金額にして取り除く。
4. `needsMerchant` なら、入力（正規化後）が空でない行を 2 行以上持つときは、最初の行のタグ以外の語を空白でつないだもの、1 行だけのときは最初の語を店名にする（空白を含む店名は改行して入れてもらう）。
5. 残りの語を、行の区切りを保って空白でつないだものをメモにする（空なら `nil`）。

| 入力 | needsAmount | needsMerchant | 結果 |
| --- | --- | --- | --- |
| `#週末 まとめ買い` | false | false | タグ [週末]、メモ「まとめ買い」 |
| `スーパー○○ #週末 まとめ買い` | false | true | 店名「スーパー○○」、タグ [週末]、メモ「まとめ買い」 |
| `セブン イレブン`（改行）`#おやつ` | false | true | 店名「セブン イレブン」、タグ [おやつ]、メモなし |
| `250,000円 #給与 12月分` | true | false | 金額 250000、タグ [給与]、メモ「12月分」 |

### 10.3 DD-NTC-01 通知の文言 `NoticeFormatter`

| 通知 | タイトル | 本文 |
| --- | --- | --- |
| 記録（金額表示あり） | 口座名（例 `Olive/クレジット`） | `1,280円 セブン-イレブン → 食費/コンビニ` |
| 記録（金額表示なし） | 口座名 | `セブン-イレブン → 食費/コンビニ` |
| 記録（店名が要入力） | 口座名 | `1,280円（店名を入力）→ 未分類` |
| 記録（金額が要入力） | 口座名 | `振込入金がありました。長押しして金額を入力してください` |
| 速報の確定 | 口座名 | `確定 980円 ○○`（金額表示の設定に従う） |
| 未解析 | `未解析のメールがあります` | 件名 |
| 予算 | `予算の80%に達しました`／`予算を超えました` | `食費: 40,000円 / 50,000円`（全体予算は「全体」） |

カテゴリの表示は「大項目/中項目」、大項目だけのときは大項目名。

### 10.4 DD-FMT-01 金額の表示 `YenFormatter.format(_:)`

3 桁ごとに `,` を入れ、末尾に `円`。負の数は先頭に `-`。ロケールに依存しない自前の処理にする（Windows と iOS で結果を揃えるため）。

---

## 11. バックアップと保守（DD-BAK・DD-MNT）

### 11.1 DD-BAK-01 バックアップ JSON（IF-04）

```json
{
  "formatVersion": 2,
  "exportedAt": "2026-12-15T09:00:00Z",
  "accounts": [], "categories": [], "tags": [], "transactions": [],
  "budgets": [], "budgetAlertLogs": [], "balanceAnchors": [], "rawMails": [],
  "merchantRules": [], "fixedCosts": []
}
```

- `BackupCodec.encode(_ snapshot: BackupSnapshot) -> Data`: `JSONEncoder`、日付は ISO 8601（秒まで。DC-02 により欠けない）、キーは辞書順、整形あり。
- `BackupCodec.decode(_ data: Data) -> Result<BackupSnapshot, BackupError>`: `formatVersion` がこのアプリの対応する版（2）より大きければ `unsupportedVersion`。形が壊れていれば `corrupted`。
- 版 2 で `merchantRules` と `fixedCosts` を足した。版 1 のファイルにはないので、空として読む。
- 読み込みは `LedgerStore.replaceAll` で全件を置き換える（TBD-10）。

### 11.2 DD-BAK-02 取引 CSV（IF-05）

- 先頭に UTF-8 の BOM、改行は CRLF。
- 見出し: `日付,金額,種別,状態,口座,振替先,店名,大項目,中項目,タグ,メモ,計算対象外`
- 日付 `yyyy/MM/dd`、金額は数字のみ、種別・状態は日本語（カード支出、カード代金、その他の引落、出金、入金、振替／仮、確定、予定、未済。状態は DD-BAL-01 で解決したもの）、タグは `;` 区切り、計算対象外は `1` か空。
- `,`・`"`・改行を含む値は `"` で囲み、`"` は `""` にする。
- 並びは `occurredAt` の古い順。

### 11.3 DD-MNT-01 保守 `MaintenanceUseCase`

| 処理 | 内容 | いつ |
| --- | --- | --- |
| `purgeRawBodies()` | `rawMailRetentionDays > 0` のとき、`receivedAt < now − 日数` で `body != nil` の取込ログのうち、記録したもの（`success`）か処理済み（`isResolved`）の `body` を `nil` にする。記録しなかったメールは残す（DR-04） | アプリが前面に来たとき |
| `rescheduleBackupReminder(lastExportAt:firstLaunchAt:)` | 有効なら `(lastExportAt ?? firstLaunchAt) + 30 日` に予約（過去ならその 1 時間後）、無効なら取消（FR-BAK-04） | 起動時、書き出し後、設定の変更時 |
| `fillCardBillingDefaults(issuers:)` | 締め日のないカードのうち、発信元に `defaultBilling` があるものにそれを入れる（FR-BAL-12）。手で決めたものは変えない | 起動時（`AppEnvironment.prepare`） |
| `recordFixedCosts()` | 支払日が来た毎月の支払いを記録する（DD-FIX-01） | 起動時（`AppEnvironment.prepare`。メールの取込で動いたときも通る）、アプリが前面に来たとき、支払いを保存した直後 |
| `reset(.transactions)` | 全データを読み、口座・カテゴリ・タグ・予算・店名のルール・毎月の支払いだけを残して `replaceAll` する（FR-BAK-05） | 「データを消す」画面 |
| `reset(.everything)` | 空で `replaceAll` し、初期カテゴリを入れ直す（FR-BAK-05） | 同上 |

取込ユースケースの中では保守をしない（SAD RSK-02）。

---

## 12. アプリ側（App ターゲット）

### 12.1 DD-APP-01 起動と組み立て

```mermaid
sequenceDiagram
    autonumber
    participant iOS
    participant App as KakeiboApp
    participant Env as AppEnvironment
    participant DB as ModelContainer
    participant NS as NotificationResponder

    iOS->>App: 起動（前面 / インテント / 通知の応答）
    App->>Env: AppEnvironment.shared（初回だけ組み立て）
    Env->>DB: Application Support のストアを開く・保護レベルを設定
    Env->>Env: 初期データの投入（DD-DAT-03）
    Env->>Env: TemplateCatalog を読む（DD-TPL-03）
    App->>NS: UNUserNotificationCenter.delegate を設定
    App->>App: 通知カテゴリを登録（DD-NTF-01）
    Note over App: 前面のときだけ MaintenanceUseCase を実行
```

`AppEnvironment` は 1 プロセスに 1 つ（`static let shared`）。`ModelContainer`、`SwiftDataLedgerStore`、`ImportService`、`TransactionUpdater`、`TemplateCatalog`、`UserNotificationNotifier`、`AppSettings`、`SystemClock` を持つ。テンプレートの読込に失敗したら、取込は常に `failed` を返し、画面に警告を出す（出荷前の試験で見つかる誤りのため）。

### 12.2 DD-APP-02 プロジェクト設定（`App/project.yml`）

| 項目 | 値 |
| --- | --- |
| ターゲット | `Kakeibo`（application、iOS 17.0）、`KakeiboIntegrationTests`（unit-test、ホストは Kakeibo） |
| バンドル ID | `io.github.babibuuuu.kakeibo`（AltStore が署名時に Team ID を付け足す） |
| App Group | 使わない（SAD AD-05。v1 で追加） |
| 依存 | ローカルパッケージ `../KakeiboCore` |
| entitlement | なし（AltServer の無料署名に合わせる。保護レベルはファイル属性で設定） |
| 表示名 | `Kakeibo`（TBD-12） |

ストアは `Application Support/Kakeibo/Kakeibo.store`。フォルダを作るときに `FileProtectionType.completeUntilFirstUserAuthentication` を属性として付ける（NFR-02）。

### 12.3 DD-DAT-01 SwiftData のモデル（スキーマ版 3）

| `@Model` | 対応するドメイン型 | 備考 |
| --- | --- | --- |
| `AccountEntity` | `Account` | 配列（`mailAliases`、`debitLabels`）は `[String]` のまま保存。締め日・引落日は `billingClosingDay`・`billingPaymentMonthOffset`・`billingPaymentDay`（既定 0。`billingClosingDay == 0` なら `billing = nil`） |
| `TransactionEntity` | `Transaction` | `type`・`status` は `rawValue` の文字列で保存（述語で絞り込むため）。`tagIds` は `[UUID]` |
| `CategoryEntity` | `Category` | |
| `TagEntity` | `Tag` | |
| `BudgetEntity` | `Budget` | `month` は `"2026-12"` か `nil` |
| `BudgetAlertLogEntity` | `BudgetAlertLog` | |
| `BalanceAnchorEntity` | `BalanceAnchor` | |
| `RawMailEntity` | `RawMail` | `contentHash` で検索する |
| `MerchantRuleEntity` | `MerchantRule` | 版 3 で追加。`match` は `rawValue` の文字列 |
| `FixedCostEntity` | `FixedCost` | 版 3 で追加。`startMonth`・`recordedThrough` は `"2027-01"` の形 |

関連（`@Relationship`）は使わず、ID で参照する（ドメイン型との変換を単純にするため）。各エンティティの `id` に `@Attribute(.unique)` を付ける。スキーマは `KakeiboSchemaV3: VersionedSchema` とし、`KakeiboMigrationPlan` は版 1 → 版 2、版 2 → 版 3 の `lightweight` の段階を持つ（DR-06）。版 1 は `KakeiboSchemaV1` の中に締め日の列のない `AccountEntity` を残し、ほかのモデルはどの版も同じ型を使う。版 3 は版 2 に 2 つのモデルを足したもの。`StoreLocation.makeContainer(url:)` は指定した場所のストアを移行して開く（試験用）。

### 12.4 DD-DAT-02 `SwiftDataLedgerStore`

- `@ModelActor actor`。`LedgerStore` を実装する。
- `transactions(_ q:)`: `occurredFrom/To` か `effectiveAfter` があれば `#Predicate` で日付の範囲を絞り、残りの条件はメモリ上で絞る。
- `commit(_:)`: 変更を `ModelContext` に反映し、`save()` を 1 回呼ぶ。失敗したら `rollback()` して例外を投げる（AD-08）。
- `replaceAll(_:)`: 全エンティティを消してから入れ直し、`save()` を 1 回呼ぶ。
- 保存のたびに `Notification.Name.ledgerDidChange` をメインスレッドで出す。画面は `LedgerData`（`@Observable`）が読み直し、ドメイン型のまま計算に渡す。取引は全件を読まず、表示中の月とその前月、口座ごとの最新の基準点より後、予定・未済・仮、要入力だけを読む（別の月は開いたときに `ensureLoaded` で読み足す）。CSV の書き出しだけは保存先から全件を読む。
- `transactions(_:)` は、発生日時・反映日時・要入力・口座（1 件）・状態の条件を `#Predicate` で保存先に渡し、残りの条件だけをメモリで絞る（5 万件をすべてドメイン型に変えると 3 秒かかったため。IT-017）。

### 12.5 DD-DAT-03 初期データ

初回起動時（カテゴリが 0 件のとき）に `DefaultCategories.all` を入れる。口座は入れない（取込時に自動作成する。FR-IMP-22）。

### 12.6 DD-INT-01 `ImportMailIntent`（IF-01）

```swift
struct ImportMailIntent: AppIntent {
    static let title: LocalizedStringResource = "利用通知を取り込む"
    static let openAppWhenRun = false
    @Parameter(title: "本文") var body: String?
    @Parameter(title: "件名") var subject: String?
    @Parameter(title: "差出人") var sender: String?
    @Parameter(title: "受信日時") var receivedAt: Date?
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let now = Date()
        let mail = MailInput(body: body ?? "", subject: subject ?? "", sender: sender ?? "", receivedAt: receivedAt ?? now)
        return .result(value: await MailReceiver.receive(mail, at: now, env: { .shared }))   // DD-INT-03
    }
}
```

`perform` は KakeiboCore の失敗を例外にしない（AD-09）。引数はすべて省略できる（1.7）。必須にすると、メールの本文や件名が空のときショートカットが入力を求めて止まり、アプリが呼ばれないため記録も残らない。空のときは空文字・今の時刻で取り込む。MVP では `AppShortcutsProvider` に登録しない（引数が必須のインテントを登録すると Siri の言い回しの定義が要るため）。アクションはショートカット App の「Kakeibo」から選べる。

### 12.6.1 DD-INT-03 受け取りとやり直し `MailReceiver`（FR-IMP-26）

省電力モードや裏での動作の制限で、iPhone が取込の途中でアプリを止めることがある。先に控えを書き（DD-INT-02）、結果まで書けなかったものを、次にアプリが開いたときに控えから取り込む。

```mermaid
flowchart TD
    A(["receive(mail)"]) --> B["ImportLog.begin（控えを書く）"]
    B --> S{"保存先を開けた？"}
    S -- いいえ --> K["結果を書かずに終える"]
    S -- はい --> I["prepare → importMail"]
    I -- storeError --> K
    I -- それ以外 --> F["ImportLog.finish（結果を書く）"]
    I -. "iPhone に止められた" .-> K
    K --> R(["次に開いたとき retryUnfinished"])
    R --> C["ImportLog.claimUnfinished<br/>結果のない行を古い順に受け取る"]
    C --> S
```

- `retryUnfinished` は起動時と前面に来たとき（`KakeiboApp`）に呼ぶ。`claimUnfinished` は受け取った行を取込中の印（プロセスの中だけ）に入れるので、同時に呼んでも二重にやり直さない。いま取込中の行も対象にしない。
- 記録したあと結果を書く前に止まったメールは、ハッシュ（DD-HSH-02）が同じなので `duplicate` になる。
- 保存先を開けないときの `AppEnvironment` はメモリの上で動く。そこに記録すると消えるので、取り込まずに控えだけ残す。

### 12.7 DD-NTF-01 `UserNotificationNotifier`

| 項目 | 値 |
| --- | --- |
| 通知カテゴリ | `kakeibo.recorded`（アクション: タグ・メモ追加、カテゴリ変更）、`kakeibo.unparsed`、`kakeibo.budget`、`kakeibo.backup` |
| アクション | `kakeibo.action.note`: `UNTextInputNotificationAction`（タイトル「タグ・メモ追加」、ボタン「保存」、入力欄「#タグ メモ（金額・店名も入力できます）」、オプションなし = アプリを前面に出さない）。`kakeibo.action.category`: `UNNotificationAction`（タイトル「カテゴリ変更」、`.foreground`） |
| 通知 ID | 記録 `tx-<取引ID>`、未解析 `raw-<取込ログID>`、予算 `budget-<予算ID>-<月>-<閾値>`、バックアップ `backup-reminder` |
| `userInfo` | `transactionId` または `rawMailId` |
| 許可 | 初回起動時に `.alert`・`.sound`・`.badge` を求める |

### 12.8 DD-NTF-02 `NotificationResponder`（`UNUserNotificationCenterDelegate`）

| 応答 | 処理 |
| --- | --- |
| `kakeibo.action.note` | `TransactionUpdater.applyNoteInput`。取引の `needsAmount`・`needsMerchant` を読んでから渡す。終わったら完了ハンドラを呼ぶ |
| `kakeibo.action.category` | `AppRouter.shared.route = .categoryPicker(transactionId)` |
| 通知そのものをタップ | 記録 → `.transaction(id)`、未解析 → `.inbox`、予算 → `.budget`、バックアップ → `.backup` |
| 前面で受信 | バナーと音で表示する |

### 12.9 DD-SET-01 `AppSettings`

標準の `UserDefaults` に置く。キー: `showAmountInNotification`、`rawMailRetentionDays`、`backupReminderEnabled`、`lastBackupExportAt`、`firstLaunchAt`。`CoreSettings` に変換して KakeiboCore に渡す。

### 12.10 DD-UI 画面

| DD | 画面（SRS UI） | 主な表示と操作 | 使う計算 |
| --- | --- | --- | --- |
| DD-UI-01 | `RootTabView` | 5 タブ（ホーム・家計簿・予算・口座・その他）。`AppRouter` の `route` でシートや画面を開く | — |
| DD-UI-02 | `HomeView`（UI-01） | 枠（`CardBox`）を縦に並べる: ① 使えるお金（大きな数字、銀行の合計とカードの引落予定、確定と未確定の内訳。資産の推移を開く） ② 今月の支出（全体予算の消化率の棒、残り、1 日あたり、収入） ③ 使い道（支出の多い大項目 5 つをアイコンと棒で） ④ 確認が必要（未解析・要入力の件数。タップで一覧） ⑤ 口座とカード（銀行ごとの推定残高、カードごとの引落予定。カードは請求の画面を開く） ⑥ 最近の取引 5 件 | DD-CAL-01, 03, DD-BAL-02, DD-BIL-03 |
| DD-UI-03 | `LedgerView`（UI-02） | 月の切替、支出・収入・前月比、ドーナツ型の円グラフ（Swift Charts の `SectorMark`。色は大項目ごとに固定、中央に支出の合計）と大項目ごとのアイコン・金額・割合・棒、日付ごとの取引一覧（アイコン付き）、＋ボタンで手入力 | DD-CAL-01, 02 |
| DD-UI-04 | `BudgetView`（UI-03） | 全体と大項目の予算（アイコン、使った額と割合、消化率の色付きの棒）、1 日あたりの額、予算の編集（毎月 / この月だけ） | DD-CAL-03, 04 |
| DD-UI-05 | `AccountsView`（UI-04） | 銀行口座（推定残高・最終補正日・補正ボタン）、カード（引落予定と内訳・次の引落予定・未確定の速報。タップで DD-UI-10。未払いの補正は締め日のないカードだけ）、口座・カードの編集（締め日・引落月・引落日、引落の内容名・メール上のカード名） | DD-BAL-01〜04, DD-BIL-02 |
| DD-UI-06 | `TransactionEditView`（UI-06） | 日付・金額・店名・カテゴリ（大→中）・タグ・メモ・口座・種別・計算対象外、元メールの表示、削除。種別の変更（振替、カード代金 ⇔ その他の引落） | DD-UPD-01 |
| DD-UI-07 | `InboxView`（UI-07） | 未処理の失敗ログの一覧、本文の表示、「取引にする」（DD-UI-06 を下書き付きで開く）・「破棄」 | DD-UPD-01 |
| DD-UI-08 | `MoreView`（UI-05） | 取込設定（発信元ごとの差出人とコピー、ショートカットを開く、サンプルで試す）、カテゴリとタグ、通知設定、バックアップ（JSON 書き出し・読み込み、CSV 書き出し）、元メールの保持日数 | DD-TPL-02, DD-BAK-01, 02 |
| DD-UI-09 | `CategoryPickerView` | 大項目 → 中項目の 2 段で選ぶ。通知の「カテゴリ変更」からも開く | DD-UPD-01 |
| DD-UI-10 | `CardBillsView`（UI-04） | 引落予定の合計と内訳、請求ごと（新しい順）の金額・状態・利用期間・結びついた引落、「確定した請求額を入れる」（`BillAmountView`）、「メールで届かなかった分を足す」（`ShortfallView`）、カードの編集 | DD-BIL-02, DD-UPD-01 |
| DD-UI-11 | `NetWorthView`（UI-01） | 月末ごとの「銀行の合計」と「使えるお金」の折れ線（2 系列、凡例と最後の点に名前、点を選ぶと値を出す）と、月ごとの値の表。開いたときに、12 か月前より前の最新の基準点より後の取引（基準点のない銀行・締め日のないカードがあれば全件）を保存先から読み、別スレッドで計算する | DD-BIL-03 |
| DD-UI-12 | `ResetDataView`（UI-05） | 「取引を消す」「すべて消す」。確認ダイアログで元に戻せないことを示す | DD-MNT-01 |
| DD-UI-13 | `Theme`・`IconBadge`・`RateBar`・`CardBox`（見た目の共通部品） | 大項目の色は初期カテゴリの `key` で固定し（未分類だけ灰色）、ユーザーが作ったものは並び順で決める。カテゴリのない種別（振替・カード代金・入金）は種別のアイコン。アイコンは色で塗った丸に白い記号。口座は並び順で色を決める（銀行は青系、カードは赤系）。使えるお金の枠は橙から桃色のグラデーション（マイナスなら暗い赤と「足りません」の表示）。枠の見出しは色の付いた四角のアイコン。アプリの基本色（ボタン・タブ）は橙。予算の棒は 80% で橙、100% で赤。色だけで意味を伝えず名前と金額を必ず並べる（NFR-06）。取引の 1 行（`TransactionRow`）と口座の行の先頭に丸いアイコンを付ける | — |
| DD-UI-14 | `ImportHistoryView`・`RawMailDetailView`（UI-05） | その他 → 取り込んだメール。ショートカットからの呼び出し（DD-INT-02。結果がなければ「途中で止まりました」。開くと控えのメールと「もう一度読む」。控えを `importMail` に渡し、重複はハッシュで防ぐ）と、受け取ったメールの一覧（新しい順。記録した・対象外・未解析・処理済み）。メールを開くと差出人・件名・本文。対象外・未解析なら「もう一度読む」（DD-IMP-05）。口座の編集（DD-UI-05）に「ほかの口座にまとめる」（DD-UPD-04） | DD-IMP-05, DD-UPD-04 |
| DD-UI-15 | `MerchantRulesView`・`MerchantRuleEditView`（UI-05） | その他 → お店ごとのカテゴリ。ルールの一覧（店名・合わせ方・カテゴリ）、追加・編集・スワイプで削除。取引の編集画面では、メールから取り込んだ取引に「カテゴリを変えると、次から同じお店に同じカテゴリがつきます」と出す | DD-CLS-01, 02 |
| DD-UI-16 | `FixedCostsView`・`FixedCostEditView`（UI-05） | その他 → 毎月の支払い。毎月の合計、一覧（名前・支払う日・口座・次に記録する日・金額）、追加（今月から / 来月から）・編集・やめる。メールが届く支払いを入れないように注意を出す | DD-FIX-01 |

**サンプルで試す（FR-IMP-17）**: 同梱のサンプル（`Resources/Samples/samples.json`、架空の値）を、メモリ上の `LedgerStore` を使う別の `ImportUseCase` に通し、結果（選ばれたテンプレート、取り出した項目、作られる取引）を表示する。実データには保存しない。

すべての画面で、文字はシステムの文字スタイル、色はシステムの色を使い、金額には VoiceOver 用に「1280円」のように読める `accessibilityLabel` を付ける（NFR-06）。

### 12.11 DD-CI-01 CI

| ファイル | ジョブ | 内容 |
| --- | --- | --- |
| `.github/workflows/ci.yml` | `unit-tests` | macOS ランナーの `KakeiboCore` で `swift test --parallel --xunit-output`。結果の XML とログを成果物に残す |
| 同上 | `integration-tests` | `brew install xcodegen` → `xcodegen --spec App/project.yml` → 使える iPhone シミュレータを `simctl` で選ぶ → `xcodebuild test -scheme Kakeibo -destination id=<UDID> CODE_SIGNING_ALLOWED=NO`。ログと `.xcresult` を成果物に残す |
| 同上 | `ipa` | 試験の 2 ジョブと並行して、`xcodebuild build -sdk iphoneos CODE_SIGNING_ALLOWED=NO` でビルドし、`Payload/Kakeibo.app` を zip した `Kakeibo.ipa` を成果物として残す（AltServer で導入。SAD AD-11） |

---

## 13. トレーサビリティ（DD ↔ SAD・SRS・ソース）

| DD | コンポーネント | 主な要求 | ソース |
| --- | --- | --- | --- |
| DD-DOM-01〜09 | 共通 | DR-01, DR-02, BR-01, BR-02 | `KakeiboCore/Sources/KakeiboCore/Domain/Account.swift`・`Transaction.swift`・`Category.swift`・`Records.swift` |
| DD-PRT-01〜04 | 共通 | NFR-05, NFR-13 | `Ports/Ports.swift`、試験用 `Ports/InMemoryLedgerStore.swift` |
| DD-PAR-01 | C-04 | FR-IMP-21 | `Templates/TextNormalizer.swift` |
| DD-PAR-02 | C-04 | FR-IMP-05 | `Templates/TextNormalizer.swift`（`SenderAddress`） |
| DD-PAR-03 | C-04 | FR-IMP-05, FR-IMP-20 | `Templates/TemplateEngine.swift` |
| DD-PAR-04 | C-04 | FR-IMP-06, FR-IMP-07, FR-IMP-11 | `Templates/ValueParsers.swift`（`FieldExtractor`） |
| DD-PAR-05 | C-04 | FR-IMP-06, BR-14 | `Templates/ValueParsers.swift` |
| DD-PAR-06 | C-04 | FR-IMP-05〜07 | `Templates/TemplateEngine.swift` |
| DD-PAR-07 | C-04 | FR-IMP-05 | `Templates/TemplateEngine.swift` |
| DD-PAR-08 | C-04 | FR-IMP-25 | `Templates/ForwardedMail.swift`、`Templates/TemplateEngine.swift`、`Import/ImportUseCase.swift`（`hasSameTransaction`） |
| DD-PAR-09 | C-04 | FR-IMP-23 | `Templates/TemplateEngine.swift`（`remainder`、`hasDateInBody`） |
| DD-TPL-01, 02 | C-05 | FR-TPL-01, FR-IMP-15 | `Templates/MailTemplate.swift`（`Issuer` を含む）、`Resources/Templates/issuers.json` |
| DD-TPL-03, 04 | C-05 | FR-TPL-01, FR-TPL-02, NFR-11 | `Templates/TemplateCatalog.swift` |
| DD-TPL-05 | C-05 | FR-IMP-08〜10, FR-IMP-19, FR-IMP-20 | `Resources/Templates/*.json`、見本 `Resources/Samples/samples.json`・`Templates/SampleMails.swift` |
| DD-HSH-01, 02 | C-14 | FR-IMP-04 | `Import/SHA256.swift`（`MailHasher` を含む） |
| DD-BLD-01〜05 | C-06 | FR-IMP-06, 09, 10, 19, 22, FR-BAL-05, BR-03, BR-13, BR-15, FR-CAT-02 | `Import/TransactionBuilder.swift`（`AccountResolver`・`DebitClassifier` を含む） |
| DD-REC-01 | C-07 | FR-IMP-12, BR-05 | `Reconcile/Reconcilers.swift`（`ProvisionalMatcher`） |
| DD-REC-02 | C-07 | FR-BAL-08, BR-09 | `Reconcile/Reconcilers.swift`（`FailedDebitMatcher`） |
| DD-REC-03 | C-07 | FR-BAL-06, BR-06 | `Reconcile/Reconcilers.swift`（`DebitLabelLearner`） |
| DD-REC-04 | C-07 | FR-BAL-14, BR-17 | `Reconcile/Reconcilers.swift`（`ManualCardPaymentMatcher`）、`Import/ImportUseCase.swift` |
| DD-DOM-10, DD-BIL-01〜03 | C-09 | FR-BAL-11〜16, BR-16〜19 | `Ledger/CardBilling.swift` |
| DD-DOM-11, DD-CLS-01, 02 | C-10, C-20, C-03 | FR-CAT-05, 06 | `Domain/Rules.swift`、`Import/TransactionBuilder.swift`、`UseCases/TransactionUpdater.swift` |
| DD-DOM-12, DD-FIX-01 | C-16, C-20 | FR-FIX-01 | `Domain/Rules.swift`、`UseCases/MaintenanceUseCase.swift` |
| DD-BAL-01 | C-09 | FR-BAL-07, FR-IMP-13, BR-02, BR-04 | `Ledger/BalanceCalculator.swift`（`StatusResolver`） |
| DD-BAL-02〜04 | C-09 | FR-BAL-02, 04, 09, 10, BR-07, BR-11 | `Ledger/BalanceCalculator.swift` |
| DD-CAL-01, 02 | C-08 | FR-SUM-01, 02, 04, FR-TRX-03, BR-10 | `Ledger/LedgerCalculator.swift` |
| DD-CAL-03〜05 | C-08 | FR-BUD-01〜05 | `Ledger/BudgetCalculator.swift` |
| DD-IMP-01〜03 | C-03 | FR-IMP-01〜07, 12, 18, FR-NTF-01, FR-BUD-05, NFR-05 | `Import/ImportUseCase.swift`（`ImportService` を含む） |
| DD-IMP-04 | C-03 | FR-IMP-23 | `Import/MailBatch.swift`、`Import/ImportUseCase.swift`、`Import/SHA256.swift`（`MailHasher`） |
| DD-IMP-05 | C-03 | FR-IMP-24 | `Import/ImportUseCase.swift`（`reread`、`ImportService.reread`） |
| DD-UPD-01, 02 | C-20 | FR-NTF-02, 03, 05, 06, FR-TRX-01〜05, FR-BAL-03, 06, FR-IMP-14, DR-03, IF-03 | `UseCases/TransactionUpdater.swift`、`UseCases/NoticeFormatter.swift`（`NoteInputParser`） |
| DD-NTC-01, DD-FMT-01 | C-11（文言）, C-01 | FR-NTF-01, 04, 06, FR-BUD-05 | `UseCases/NoticeFormatter.swift`、`Domain/YenFormatter.swift` |
| DD-BAK-01, 02 | C-13 | FR-BAK-01〜03, IF-04, IF-05 | `Backup/BackupCodec.swift`（`CSVExporter` を含む） |
| DD-MNT-01 | C-16 | DR-04, FR-BAK-04, FR-BAK-05, FR-BAL-12, FR-FIX-01 | `UseCases/MaintenanceUseCase.swift` |
| DD-APP-01, 02 | C-16, C-12 | NFR-02, NFR-09, NFR-12 | `App/Kakeibo/App/KakeiboApp.swift`・`AppEnvironment.swift`、`App/project.yml` |
| DD-DAT-01〜03 | C-12 | DR-01, DR-05, DR-06, FR-CAT-01 | `App/Kakeibo/Persistence/Entities.swift`・`SwiftDataLedgerStore.swift` |
| DD-INT-01 | C-02 | FR-IMP-01, 02, IF-01 | `App/Kakeibo/Intents/ImportMailIntent.swift` |
| DD-INT-02 | C-02 | FR-IMP-24 | `App/Kakeibo/Intents/ImportLog.swift`（呼び出しの最初に UserDefaults へ書き、終わったら結果を書く。差出人・件名・本文の控えも残す。最近 50 回。端末の中だけ） |
| DD-INT-03 | C-02 | FR-IMP-26 | `App/Kakeibo/Intents/MailReceiver.swift`、`App/Kakeibo/App/KakeiboApp.swift`（起動時・前面でのやり直し） |
| DD-NTF-01, 02 | C-11 | FR-NTF-01〜06, FR-IMP-18, FR-BUD-05, FR-BAK-04 | `App/Kakeibo/Notifications/UserNotificationNotifier.swift`・`NotificationResponder.swift` |
| DD-SET-01 | C-15 | FR-NTF-04, DR-04 | `App/Kakeibo/App/AppEnvironment.swift`（`AppSettings`） |
| DD-UI-01〜16 | C-01 | UI-01〜08, FR-CAT-05, FR-FIX-01, FR-TRX-*, FR-SUM-*, FR-BUD-*, FR-BAL-*, FR-IMP-14〜17, FR-NTF-07, FR-BAK-*, NFR-06 | `App/Kakeibo/Views/*.swift`（`LedgerData` を含む） |
| DD-CI-01 | — | CON-08 | `.github/workflows/ci.yml` |
