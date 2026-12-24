# ソフトウェアアーキテクチャ設計書（SAD）自動家計簿アプリ

| 項目 | 内容 |
| --- | --- |
| 文書番号 | SAD-001 |
| 版 | 1.5 |
| 作成日 | 2026-12-15 |
| 上流 | [01_SRS.md](01_SRS.md)（SRS-001 1.3） |
| 次の文書 | 03_SDD.md |

## 改版履歴

| 版 | 日付 | 内容 |
| --- | --- | --- |
| 1.0 | 2026-12-15 | 初版。TBD-09（通知からのカテゴリ変更）の扱いを AD-06 で決めた |
| 1.3 | 2026-12-16 | SRS 1.3 に合わせ、C-09 にカードの請求・使えるお金・資産の推移、C-16 に締め日の初期値とデータの消去、C-12 にスキーマ版 2 と移行、C-07 に手入力の請求額と事前通知の照合を加えた。7.3 節と 13.1 節を更新 |
| 1.4 | 2026-12-23 | SRS 1.9 に合わせ、C-10 の店名のルールと C-16 の毎月の支払いを MVP にし、C-12 をスキーマ版 3 にした |
| 1.5 | 2026-12-24 | SRS 1.10 に合わせ、C-02 に途中で止まった取込のやり直しを加えた |
| 1.2 | 2026-12-15 | 実機導入を AltServer に変更（AD-05, AD-11, 9 章） |
| 1.1 | 2026-12-15 | SRS 1.1（実メールの反映）に合わせ、C-04 に正規化と「取込しない」テンプレート、C-06 に口座の自動作成と金額要入力、C-20 に金額の入力を加えた。13.1 節に FR-IMP-19〜22、FR-NTF-06・07、FR-REC-03 を追加 |

---

## 1. はじめに

### 1.1 目的

SRS-001 の要求を満たすためのソフトウェアの全体構造（コンポーネント、その責務と境界、コンポーネント間のインタフェース、配置、ビルドと試験の構成）を定める。SDD はここで決めたコンポーネントごとに詳細を書き、結合試験はここで決めたインタフェース（IFC）を対象にする。

### 1.2 範囲

v1 までの全体を設計の対象にする。各コンポーネントには SRS と同じリリース区分（MVP / v1 / EXT）を付け、今回のサイクルでは MVP の部分を作る。

---

## 2. アーキテクチャを決める要因

| 要因 | 内容 | 由来 |
| --- | --- | --- |
| 端末内で完結する | サーバーを持たず、通信はテンプレート取得だけ | CON-02, NFR-01, UR-07 |
| 画面を開かずに取り込む | ショートカットから呼ばれ、ロック中でも 1 秒以内に終える | FR-IMP-02, NFR-02, NFR-03 |
| 規則が複雑 | 速報・確報の照合、引落の予定・確定・未済、推定残高など、誤ると家計簿全体が狂う | BR-01〜14 |
| 解析規則がデータ | 発信元の追加・書式変更をテンプレートだけで済ませる | FR-TPL-01, NFR-11 |
| Mac がない | ビルド・試験はクラウドの macOS で行う。手元（Windows）でも規則の試験を回せると速い | CON-08, NFR-13 |

---

## 3. アーキテクチャ上の決定（AD）

| ID | 決定 | 理由 | 主な代替案と退けた理由 | 由来 |
| --- | --- | --- | --- | --- |
| AD-01 | 画面は SwiftUI、データ保存は SwiftData とする | iOS 17 以上が前提なので両方使える。保存先・保護レベル・移行を標準の仕組みで扱える | Core Data: 記述量が多い。SQLite 直: 移行を自前で書く必要がある | CON-05, DR-01, DR-06 |
| AD-02 | 規則（解析・照合・残高・集計・バックアップの変換・重複判定）を、Foundation だけに依存する Swift Package **KakeiboCore** に切り出す。KakeiboCore は SwiftData・UIKit・UserNotifications を import しない | 規則を iOS シミュレーターなしに `swift test` で試験できる。macOS の CI で速く回り、Swift for Windows を入れれば手元でも回せる | 規則をアプリ本体に置く: 試験にシミュレーターが要り、遅い | NFR-13, CON-08 |
| AD-03 | KakeiboCore は値型のドメインモデルと、保存・通知・時計の**プロトコル**を持つ。SwiftData の `@Model` と通知の実装はアプリ側（アダプタ）に置き、プロトコルを実装する（ポートとアダプタ） | 規則が保存方法から独立し、単体試験ではメモリ上の偽物（フェイク）で置き換えられる | `@Model` を KakeiboCore で直接使う: Windows で動かず、試験にデータベースが要る | NFR-13 |
| AD-04 | App Intent はアプリ本体のターゲットに置き、`openAppWhenRun = false` でアプリのプロセスをバックグラウンド起動して実行する | 画面と同じデータベースと同じコードをそのまま使える | App Intents 拡張に分ける: データベースの共有と同時書き込みの扱いが増える | FR-IMP-01, FR-IMP-02 |
| AD-05 | MVP ではデータベースと設定をアプリ自身のコンテナ（Application Support と標準の UserDefaults）に置き、ファイル保護を `completeUntilFirstUserAuthentication` にする。v1 でウィジェットを作るときに App Group のコンテナへ移す | ロック中の取込で書き込める。AltServer（無料の Apple ID）での署名では App Group の扱いに制約があるため、MVP では使わない | 最初から App Group: 無料の署名で入らない恐れがある | NFR-02, CON-08 |
| AD-06 | 通知のアクションは 2 つ。「タグ・メモ追加」はテキスト入力のアクションで、アプリを開かずに処理する。「カテゴリ変更」はアプリを前面に開き、その取引のカテゴリ選択画面を直接出す（TBD-09 の MVP の扱いを確定）。v1 で通知の長押し画面（Notification Content Extension）の中で選べるようにする | MVP ではアプリ本体だけで作れ、拡張を足さずに済む | 最初から Content Extension: 拡張とデータ共有の作り込みが MVP では重い | FR-NTF-02, FR-NTF-03 |
| AD-07 | 状態の時間変化（予定 → 確定、未済 → 確定、仮 → 未確定の表示）は保存せず、読むたびに現在時刻から求める（BR-04）。推定残高と未払い額も保存せず、基準点と取引から毎回計算する | バックグラウンドの定期処理に頼らずに済み、データの食い違いが起きない | 定期処理で状態を書き換える: iOS では実行時刻が保証されない | BR-04, BR-07, BR-11 |
| AD-08 | 取込は「取込ログの保存」と「取引の作成・更新」を 1 つの保存単位で行う。失敗したら両方取り消し、取込ログだけを「失敗」として別に保存する | 途中の異常でデータを壊さない | 段階ごとに保存: 途中で止まると取引だけが残る | NFR-05 |
| AD-09 | App Intent はエラーを投げずに必ず結果の文字列を返す。解析の失敗は未解析トレイと通知で知らせる | ショートカットのオートメーションが失敗表示で止まるのを避ける | エラーを投げる: 毎回ショートカットの失敗通知が出る | IF-01, FR-IMP-18 |
| AD-10 | Xcode のプロジェクトファイルは XcodeGen の `project.yml` から CI 上で作る。プロジェクトファイルはリポジトリに入れない | Windows でもテキストで編集でき、差分が読める | `.xcodeproj` を手で管理: Mac なしでは編集できない | CON-08 |
| AD-11 | CI は GitHub Actions の macOS ランナー。MVP の実機導入は、CI が作る署名なしの IPA（成果物）をダウンロードし、AltServer で署名して入れる。entitlement（権限）は使わない。v1 の公開時は App Store Connect API キーでの署名・アップロードを足す | Mac も有料の登録もなしに、ビルド・試験・実機導入までできる | 手元の Mac: ない。TestFlight: 有料の登録が要る | CON-07, CON-08 |
| AD-12 | 外部ライブラリは使わない（SHA-256 も KakeiboCore 内に実装する） | 通信やデータ収集を持ち込まない。Windows でも同じコードが動く。CryptoKit は Windows にない | CryptoKit: Apple 以外で動かない。swift-crypto: 依存が増える | NFR-01, NFR-08, AD-02 |

---

## 4. 論理構成

### 4.1 層構成

上の層は下の層だけに依存する。KakeiboCore（ドメイン層とユースケース層）は、外側のアダプタを知らない。

```mermaid
flowchart TB
    subgraph APP["アプリ本体ターゲット Kakeibo（iOS）"]
        direction TB
        P["プレゼンテーション層<br/>SwiftUI 画面・ViewModel"]
        E["入口<br/>App Intent・通知の応答・起動時処理"]
        AD["アダプタ層<br/>SwiftData の保存・通知の送信・ファイル・設定"]
    end
    subgraph CORE["Swift Package KakeiboCore（Foundation のみ）"]
        direction TB
        UC["ユースケース層<br/>取込・取引更新・残高補正・バックアップ・保守"]
        DM["ドメイン層<br/>テンプレートエンジン・照合・残高・集計・ハッシュ"]
        PORT["ポート<br/>保存・通知・時計・テンプレート提供のプロトコル"]
    end

    P --> UC
    E --> UC
    UC --> DM
    UC --> PORT
    AD -. 実装する .-> PORT
    P --> AD
```

### 4.2 コンポーネント構成

```mermaid
flowchart LR
    subgraph IOS["iOS"]
        SC["ショートカット"]
        UN["通知センター"]
    end

    subgraph APP["アプリ本体 Kakeibo"]
        C01["C-01 画面"]
        C02["C-02 取込インテント"]
        C11["C-11 通知アダプタ"]
        C12["C-12 永続化アダプタ"]
        C15["C-15 設定"]
        C16A["C-16 起動時処理"]
    end

    subgraph CORE["KakeiboCore"]
        C03["C-03 取込ユースケース"]
        C04["C-04 テンプレートエンジン"]
        C05["C-05 テンプレートカタログ"]
        C06["C-06 取引生成"]
        C07["C-07 照合"]
        C08["C-08 集計・予算"]
        C09["C-09 残高計算"]
        C10["C-10 自動分類"]
        C13["C-13 バックアップ変換"]
        C14["C-14 重複判定"]
        C16["C-16 保守ユースケース"]
        C20["C-20 取引更新ユースケース"]
    end

    subgraph EXT["拡張（v1 以降）"]
        C17["C-17 ウィジェット"]
        C18["C-18 テンプレート取得"]
        C19["C-19 今月の支出インテント"]
    end

    SC -- "IFC-01" --> C02
    C02 --> C03
    C03 --> C14
    C03 --> C05
    C03 --> C04
    C03 --> C06
    C03 --> C07
    C03 --> C10
    C03 --> C08
    C03 -- "IFC-04" --> C11
    C03 -- "IFC-03" --> C12
    C11 --> UN
    UN -- "IFC-08" --> C11
    C11 --> C20
    C01 --> C20
    C01 --> C08
    C01 --> C09
    C01 --> C13
    C01 --> C12
    C20 --> C07
    C20 --> C10
    C20 --> C12
    C16A --> C16
    C16 --> C12
    C17 -.-> C12
    C18 -.-> C05
    C19 -.-> C08
```

### 4.3 コンポーネント一覧

| ID | コンポーネント | 置き場所 | 責務 | リリース |
| --- | --- | --- | --- | --- |
| C-01 | 画面 | App | 5 つのタブ、取引の編集、未解析トレイ、口座・残高補正、予算、設定、バックアップの画面。表示用の値は C-08・C-09 に計算させる | MVP（グラフ・検索などは v1） |
| C-02 | 取込インテント | App | App Intent「利用通知を取り込む」。引数を `MailInput` にして C-03 を呼び、結果の文字列を返す。エラーを投げない（AD-09）。途中で止まった取込を、次にアプリが開いたときに控えからやり直す（FR-IMP-26） | MVP |
| C-03 | 取込ユースケース | Core | 取込の手順全体の制御。重複判定 → テンプレート選択・解析 → 取引生成 → 照合 → 分類 → 保存 → 通知 → 予算の閾値判定 | MVP |
| C-04 | テンプレートエンジン | Core | 本文・件名を正規化（FR-IMP-21）し、差出人・件名でテンプレートを選び、正規表現で項目を取り出して `ParsedMail` を作る。「取込しない」テンプレート（FR-IMP-20）は対象外として返す。発信元ごとの処理はテンプレートの記述で表し、コードに書かない | MVP |
| C-05 | テンプレートカタログ | Core | テンプレート JSON の読込と検証。同梱分（MVP）と取得分（EXT）を合わせ、同じ ID は版の新しい方を使う | MVP |
| C-06 | 取引生成 | Core | `ParsedMail` から取引の下書きを作る。口座の特定と自動作成（FR-IMP-22）、引落の振り分け（BR-03）、店名・金額の要入力判定（FR-IMP-09, FR-IMP-19）、反映日時（BR-13） | MVP |
| C-07 | 照合 | Core | 速報・確報の照合（BR-05）、未済通知の照合（BR-09）、引落の内容名の学習（BR-06）、手入力の請求額と事前通知の照合（BR-17） | MVP |
| C-08 | 集計・予算 | Core | 月の支出・収入・カテゴリ別内訳・前月比（BR-10）、予算の消化率・1 日あたりの使える額、予算通知の閾値判定 | MVP |
| C-09 | 残高計算 | Core | 状態の時間変化（BR-04, BR-09）、推定残高（BR-07）、未払い額（BR-11）、次の引落予定、未確定の速報（BR-02）、カードの請求の期間と金額（BR-16, BR-17）、使えるお金（BR-18）、資産の推移（BR-19） | MVP |
| C-10 | 自動分類 | Core | 店名ルールでカテゴリを決める。ユーザーのルールを先に使い、なければテンプレートが指定するカテゴリ（「交通費」など）を付ける。カテゴリの変更からルールを作る | MVP |
| C-11 | 通知アダプタ | App | 通知の許可、通知の組み立てと送信、アクションの登録、通知への応答の受け取り（AD-06）。予算・バックアップのリマインダーの送信 | MVP |
| C-12 | 永続化アダプタ | App | SwiftData の `@Model` とスキーマの版（版 2 で口座に締め日・引落日）、ドメインモデルとの変換、保存ポート（IFC-03）の実装、保存場所と保護レベルの設定（AD-05） | MVP |
| C-13 | バックアップ変換 | Core | 全データ ⇔ バックアップ JSON（IF-04）、取引 → CSV（IF-05） | MVP |
| C-14 | 重複判定 | Core | 差出人・受信日時・本文から SHA-256 を作る（FR-IMP-04） | MVP |
| C-15 | 設定 | App | 通知に金額を出すか、元メールの保持日数、バックアップのリマインダー、最後に書き出した日。標準の UserDefaults に置く（v1 で App Group へ） | MVP |
| C-16 | 保守ユースケース / 起動時処理 | Core / App | 起動時・前面に戻ったとき・取込の後に、毎月決まった支払いの記録（FR-FIX-01）、元メール本文の削除（DR-04）とバックアップのリマインダーの予約（FR-BAK-04）を行う。起動時に締め日のないカードへ発信元の初期値を入れる（FR-BAL-12）。データの消去（FR-BAK-05） | MVP |
| C-17 | ウィジェット | Widget 拡張 | 今月の支出・予算の残り・直近の取引（FR-WGT-01） | v1 |
| C-18 | テンプレート取得 | App | 配信されたテンプレート一覧を HTTPS で取得し C-05 に渡す（FR-TPL-03） | EXT |
| C-19 | 今月の支出インテント | App | App Intent「今月の支出を聞く」（FR-SIRI-01） | v1 |
| C-20 | 取引更新ユースケース | Core | 取引の追加・編集・削除、種別の変更（振替・カード代金）、通知のテキスト入力の反映（IF-03。金額・店名・タグ・メモ）、残高補正の追加、未解析メールの取引化・破棄 | MVP |

---

## 5. コンポーネント間インタフェース（IFC）

型名は SDD で確定する。ここでは境界と受け渡す情報を決める。

| ID | 提供側 → 利用側 | 内容 | 主な型（案） |
| --- | --- | --- | --- |
| IFC-01 | ショートカット → C-02 | App Intent の引数と戻り値（SRS IF-01） | `ImportMailIntent(body, subject, sender, receivedAt) -> String` |
| IFC-02 | C-03 → C-04 / C-05 | メールとテンプレート一覧を渡し、解析結果を受け取る | `TemplateEngine.parse(MailInput, [MailTemplate]) -> ParseOutcome`（成功 / 失敗 / 対象外） |
| IFC-03 | C-12 → Core | 保存ポート。取引・口座・カテゴリ・タグ・予算・基準点・取込ログの読み書きと、1 つの保存単位でのまとめた保存（AD-08） | `protocol LedgerStore` |
| IFC-04 | C-11 → Core | 通知ポート。取引を記録した通知、未解析の通知、予算の通知、リマインダーの予約 | `protocol Notifier` |
| IFC-05 | App → Core | 時計ポート。現在時刻とタイムゾーン（試験で時刻を固定するため） | `protocol Clock` |
| IFC-06 | App → C-05 | テンプレートの提供元。同梱ファイル（MVP）、取得したファイル（EXT） | `protocol TemplateSource` |
| IFC-07 | C-01 → C-13 | バックアップの書き出し・読み込み・CSV 書き出し | `BackupCodec.encode(Snapshot) -> Data` など |
| IFC-08 | 通知センター → C-11 → C-20 | 通知への応答（アクション ID、取引 ID、入力文字列）を取引更新に渡す | `TransactionUpdater.applyNoteInput(id, text)` |
| IFC-09 | C-01 → C-08 / C-09 | 画面に出す集計値と残高の問い合わせ | `LedgerCalculator.monthSummary(...)`、`BalanceCalculator.estimatedBalance(...)` |
| IFC-10 | C-03 / C-20 → C-07 | 照合の問い合わせ。候補の取引を渡し、上書きか新規かを受け取る | `Reconciler.matchProvisional(...)` など |

---

## 6. 動的な振る舞い

### 6.1 SQ-01 メールの取込（成功）

FR-IMP-01〜06, FR-NTF-01, FR-BUD-05, NFR-03, NFR-05

```mermaid
sequenceDiagram
    autonumber
    participant M as 純正メール
    participant S as ショートカット
    participant I as C-02 取込インテント
    participant U as C-03 取込ユースケース
    participant H as C-14 重複判定
    participant T as C-04/05 テンプレート
    participant B as C-06 取引生成
    participant R as C-07 照合
    participant D as C-12 永続化
    participant N as C-11 通知

    M->>S: 利用通知メールを受信
    S->>I: 本文・件名・差出人・受信日時
    I->>U: execute(MailInput)
    U->>H: hash(差出人, 受信日時, 本文)
    U->>D: 同じハッシュの取込ログはあるか
    D-->>U: なし
    U->>T: parse(MailInput, テンプレート一覧)
    T-->>U: 成功（ParsedMail）
    U->>B: 取引の下書きを作る
    B-->>U: 取引の下書き
    U->>R: 照合が必要か（速報・確報 / 未済）
    R-->>U: 新規 or 既存の取引を上書き
    U->>D: 取込ログ＋取引をまとめて保存（AD-08）
    D-->>U: 保存済み
    U->>N: 記録の通知（金額表示は設定に従う）
    U->>U: 予算の閾値を判定（C-08）
    opt 80% / 100% に初めて達した
        U->>N: 予算の通知
    end
    U-->>I: 結果（成功・取引の要約）
    I-->>S: 結果の文字列
```

### 6.2 SQ-02 取込の分岐（重複・対象外・失敗）

FR-IMP-03〜05, FR-IMP-07, FR-IMP-18, AD-09

```mermaid
flowchart TD
    A["MailInput を受け取る"] --> B{"同じハッシュの<br/>取込ログがある？"}
    B -- はい --> DUP["取込ログに「重複」を残さず<br/>「重複」を返す"]
    B -- いいえ --> C{"差出人と件名に<br/>一致するテンプレート？"}
    C -- なし・未登録の差出人 --> OUT["取込ログ「対象外」を保存<br/>「対象外」を返す"]
    C -- なし・登録済みの差出人 --> FAIL
    C -- あり --> D{"必須項目を<br/>取り出せた？"}
    D -- いいえ --> FAIL["取込ログ「失敗」を保存<br/>未解析トレイへ<br/>未解析の通知"]
    D -- はい --> E["取引を作って保存<br/>（SQ-01）"]
    E -- 保存に失敗 --> FAIL
    FAIL --> RET["「未解析」を返す<br/>（エラーは投げない）"]
```

重複のときに取込ログを足さないのは、同じメールのログが増え続けないようにするため。

### 6.3 SQ-03 通知からタグ・メモを入れる

FR-NTF-02, FR-NTF-05, IF-03, AD-06

```mermaid
sequenceDiagram
    autonumber
    actor User as ユーザー
    participant NC as 通知センター
    participant N as C-11 通知アダプタ
    participant W as C-20 取引更新
    participant D as C-12 永続化

    User->>NC: 通知を長押し → 「タグ・メモ追加」
    User->>NC: 「スーパー○○ #週末 まとめ買い」
    NC->>N: 応答（アクション ID・取引 ID・文字列）
    Note over N: アプリはバックグラウンドで起動される
    N->>W: applyNoteInput(取引 ID, 文字列)
    W->>W: 文字列を店名・タグ・メモに分ける（IF-03）
    W->>D: 取引を更新、無いタグを作成
    D-->>W: 保存済み
    W-->>N: 完了
    N-->>NC: completionHandler()
```

「カテゴリ変更」はアプリを前面に開き、`kakeibo://transaction/{id}/category` に相当する画面遷移でカテゴリ選択を出す。

### 6.4 SQ-04 JRE CARD の速報と確報

FR-IMP-12, FR-IMP-13, BR-05

```mermaid
sequenceDiagram
    autonumber
    participant S as ショートカット
    participant U as C-03 取込ユースケース
    participant R as C-07 照合
    participant D as C-12 永続化

    S->>U: 速報（12/10 1,000円）
    U->>D: カード支出・仮 を保存
    Note over D: 未払い額 +1,000（BR-11）
    S->>U: 確報（12/10 980円・加盟店名）
    U->>D: 同じカードの仮の取引を取得
    D-->>U: 候補一覧
    U->>R: matchProvisional(確報, 候補)
    R-->>U: 速報の取引を上書き
    U->>D: 金額 980・店名・確定 で更新
    Note over D: 未払い額は 980 になる
```

### 6.5 SQ-05 口座引落の一生

FR-BAL-05, FR-BAL-07, FR-BAL-08, BR-03, BR-04, BR-09

```mermaid
sequenceDiagram
    autonumber
    participant S as ショートカット
    participant U as C-03 取込ユースケース
    participant B as C-06 取引生成
    participant R as C-07 照合
    participant D as C-12 永続化
    participant K as C-09 残高計算

    S->>U: 引落の事前通知（12/26・ミツイスミトモカード・52,000円）
    U->>B: 内容名でカード代金か判定（BR-03）
    B-->>U: Olive のカード代金
    U->>D: 口座引落・予定 を保存
    Note over K: 12/25 時点では残高に反映しない
    Note over K: 12/26 0:00 以降は確定として計算（BR-04）
    S->>U: 引落未済の通知（再引落日 1/5）
    U->>R: 同じ引落を探す（BR-09）
    R-->>U: 該当あり
    U->>D: 未済・予定日を 1/5 に更新
    Note over K: 1/5 0:00 以降は確定として計算
```

### 6.6 SQ-06 バックアップと復元

FR-BAK-01〜04, IF-04, IF-05

```mermaid
sequenceDiagram
    autonumber
    actor User as ユーザー
    participant V as C-01 画面
    participant D as C-12 永続化
    participant X as C-13 バックアップ変換
    participant F as 共有シート / ファイル
    participant N as C-11 通知

    User->>V: 「JSON で書き出す」
    V->>D: 全データのスナップショット
    D-->>V: Snapshot
    V->>X: encode(Snapshot)
    X-->>V: JSON データ
    V->>F: 保存先を選んで保存
    V->>N: 30 日後のリマインダーを予約し直す
    User->>V: 「JSON を読み込む」→ 確認で「置き換える」
    V->>F: ファイルを選ぶ
    F-->>V: JSON データ
    V->>X: decode(Data)
    X-->>V: Snapshot（形式の版を検査）
    V->>D: 全データを置き換え（1 つの保存単位）
```

---

## 7. データの構成

### 7.1 保存場所と保護

| 項目 | 決定 | 由来 |
| --- | --- | --- |
| データベース | SwiftData（SQLite）。Application Support/Kakeibo/`Kakeibo.store`（v1 で App Group へ移す） | AD-01, AD-05 |
| ファイル保護 | `completeUntilFirstUserAuthentication` | NFR-02 |
| iPhone のバックアップ | 対象に含める（除外フラグを付けない） | NFR-12 |
| 設定 | 標準の UserDefaults | C-15 |
| 同梱テンプレート | アプリバンドル内の `Templates/*.json`。KakeiboCore のリソースとして持ち、単体試験でも同じファイルを使う | FR-TPL-02 |

### 7.2 モデルの対応

KakeiboCore の値型と、C-12 の `@Model` は 1 対 1 に対応させる。エンティティは SRS 7.1 節のとおり。

```mermaid
flowchart LR
    subgraph CORE["KakeiboCore（値型）"]
        T1["TransactionRecord"]
        A1["AccountRecord"]
        R1["RawMailRecord"]
        O1["…ほか SRS 7.1 の各エンティティ"]
    end
    subgraph APP["C-12（SwiftData）"]
        T2["@Model TransactionEntity"]
        A2["@Model AccountEntity"]
        R2["@Model RawMailEntity"]
        O2["…"]
    end
    T1 <--> T2
    A1 <--> A2
    R1 <--> R2
    O1 <--> O2
```

### 7.3 移行

スキーマは `VersionedSchema` と `SchemaMigrationPlan` で版を管理し、版を上げるたびに移行の段階を足す（DR-06）。MVP のスキーマを版 1 とする。版 2（SRS 1.3）は口座に締め日・引落月・引落日の 3 列（既定値 0 = 未設定）を足しただけなので、自動の移行（lightweight）で版 1 のストアを開ける。版 1 の口座のモデルは移行のために残す（IT-020 で確かめる）。版 3（SRS 1.9）は店名のルールと毎月の支払いの 2 つの表を足しただけなので、これも自動の移行で開ける（IT-022 で確かめる）。

### 7.4 性能への配慮（NFR-03, NFR-04）

- 取引には `occurredAt`（取引日）、`effectiveAt`（反映日時）、`accountId`、`status` で絞り込めるようにする。索引の付け方は SDD で決める。
- 推定残高は「最新の基準点より後」の取引だけを読む（AD-07）。補正をしない人でも全件を読み続けないよう、集計は保存側の絞り込みで件数を減らしてから C-09 に渡す。
- 取込（NFR-03）で読むのは、重複判定の 1 件と、照合の候補（同じカード・日数窓内の仮の取引）だけにする。

---

## 8. 並行処理

| 場面 | 方針 |
| --- | --- |
| 画面の表示 | メインスレッドの `ModelContext` を使う |
| 取込・通知への応答 | `@ModelActor` で作る専用のアクターの中で、別の `ModelContext` を使う。保存後、画面側は SwiftData の変更通知で再表示する |
| 取込が同時に 2 件来た | アクターで 1 件ずつ順に処理する。重複判定と保存が同じアクターの中で行われるので、同じメールが 2 件保存されることはない |
| KakeiboCore | 状態を持たない関数と値型で作り、`Sendable` にする |

---

## 9. 配置とビルド

### 9.1 配置

```mermaid
flowchart TB
    subgraph DEV["開発環境（Windows）"]
        SRC["ソースとドキュメント<br/>（Git）"]
        SW["Swift for Windows（任意）<br/>KakeiboCore の単体試験"]
    end
    subgraph GH["GitHub"]
        REPO["リポジトリ（非公開を推奨）"]
        CI["GitHub Actions<br/>macOS ランナー"]
        PAGES["GitHub Pages<br/>テンプレート配信（EXT）"]
    end
    subgraph APPLE["Apple"]
        ART["CI の成果物<br/>署名なし IPA"]
    end
    subgraph PHONE["iPhone（iOS 17 以上）"]
        ALTS["AltStore"]
        KAPP["Kakeibo.app<br/>＋ Widget 拡張（v1）"]
        GRP[("アプリのコンテナ<br/>Kakeibo.store")]
        MAILAPP["純正メール"]
        SCAPP["ショートカット"]
    end

    SRC -- push --> REPO
    SW -.-> SRC
    REPO --> CI
    CI -- "xcodebuild（署名なし）" --> ART
    ART -- ダウンロード --> ALTSV["AltServer（Windows）<br/>無料の Apple ID で署名"]
    ALTSV -- インストール --> ALTS
    ALTS -- "7 日ごとに更新" --> KAPP
    KAPP --- GRP
    MAILAPP --> SCAPP
    SCAPP --> KAPP
    PAGES -. テンプレート JSON .-> KAPP
```

### 9.2 リポジトリの構成

```text
/
├─ docs/                     開発文書（本書など）
├─ samples/                  実メールの見本（氏名・口座番号を伏せたもの。公開しない）
├─ KakeiboCore/              Swift Package（AD-02）
│  ├─ Package.swift
│  ├─ Sources/KakeiboCore/
│  │  ├─ Domain/             値型のモデル
│  │  ├─ Ports/              LedgerStore, Notifier, Clock, TemplateSource
│  │  ├─ Templates/          C-04, C-05
│  │  ├─ Import/             C-03, C-06, C-14
│  │  ├─ Reconcile/          C-07
│  │  ├─ Ledger/             C-08, C-09, C-10
│  │  ├─ Backup/             C-13
│  │  ├─ UseCases/           C-16, C-20
│  │  └─ Resources/Templates/*.json
│  └─ Tests/KakeiboCoreTests/   単体試験（UT）
├─ App/
│  ├─ project.yml            XcodeGen（AD-10）
│  ├─ Kakeibo/               C-01, C-02, C-11, C-12, C-15, C-16
│  └─ KakeiboIntegrationTests/  結合試験（IT）
└─ .github/workflows/
   ├─ ci.yml                 push のたびに UT と IT
   （ci.yml の ipa ジョブが署名なし IPA を成果物として残す）
```

`samples/` は個人情報を含みうるので、リポジトリを公開する場合は `.gitignore` に入れ、試験用には架空の値に置き換えた見本だけを `KakeiboCore/Tests` に置く。

### 9.3 CI の流れ

```mermaid
flowchart LR
    P["push / pull request"] --> J1["UT ジョブ<br/>swift test（KakeiboCore）<br/>カバレッジを出力"]
    P --> J2["IT ジョブ<br/>xcodegen → xcodebuild test<br/>iOS シミュレーター"]
    J1 & J2 --> OK{"すべて成功？"}
    OK -- はい --> MRG["main に取り込める"]
    OK -- はい --> J3["IPA ジョブ<br/>iphoneos 向けに署名なしでビルド<br/>Kakeibo.ipa を成果物に"]
    J3 --> TF["AltServer で実機に入れ<br/>システム試験"]
```

IPA は署名なしで作るので、CI に秘密情報は要らない。署名は AltServer が作者の Apple ID で行う（AD-11）。

---

## 10. 試験の構成

| 試験 | 対象 | 本物を使うもの | 偽物（フェイク）にするもの | 実行場所 | 観点の出どころ |
| --- | --- | --- | --- | --- | --- |
| 単体試験（UT） | KakeiboCore の各 DD | テンプレート JSON、見本メール | LedgerStore（メモリ上）、Notifier（記録するだけ）、Clock（固定） | CI の `swift test`（任意で Windows でも） | SDD |
| 結合試験（IT） | IFC-01〜10 をまたぐ流れ | KakeiboCore、C-12（メモリ上の SwiftData）、C-02、C-11 の組み立て部分 | 通知センター（送信要求を記録する偽物）、Clock | CI の iOS シミュレーター | SAD（本書） |
| システム試験（ST） | アプリ全体 | すべて（実際のメール、ショートカット、通知） | なし | 実機（AltServer で導入） | SRS |

```mermaid
flowchart LR
    subgraph UT["単体試験"]
        U1["C-04 テンプレート"]
        U2["C-06 取引生成"]
        U3["C-07 照合"]
        U4["C-08/09 集計・残高"]
        U5["C-13/14 変換・ハッシュ"]
    end
    subgraph IT["結合試験"]
        I1["C-02 → C-03 → C-12<br/>（IFC-01/02/03）"]
        I2["C-03 → C-11<br/>（IFC-04）"]
        I3["C-11 → C-20 → C-12<br/>（IFC-08）"]
        I4["C-01 → C-13 → C-12<br/>（IFC-07）"]
    end
    subgraph ST["システム試験（実機）"]
        S1["メール受信 → 記録 → 通知"]
        S2["引落・残高の 1 か月運用"]
        S3["VER-01〜07"]
    end
    UT --> IT --> ST
```

---

## 11. 非機能要求の実現方法

| NFR | 実現方法 | 関係する AD・C |
| --- | --- | --- |
| NFR-01 通信の制限 | 通信するのは C-18（EXT）だけ。外部ライブラリを入れない。MVP は通信の実装がない | AD-12, C-18 |
| NFR-02 ロック中の書き込み | 保護レベルを `completeUntilFirstUserAuthentication` にする | AD-05, C-12 |
| NFR-03 取込 1 秒以内 | 読む件数を重複判定と照合候補に限る。テンプレートの正規表現はカタログ読込時に 1 回だけコンパイルする | 7.4 節, C-04, C-05 |
| NFR-04 5 万件の一覧・集計 | 月で絞り込んで読む。残高は最新の基準点より後だけ読む | 7.4 節, AD-07 |
| NFR-05 データを壊さない | 取込ログと取引を 1 つの保存単位にする | AD-08 |
| NFR-06 アクセシビリティ | 標準の SwiftUI 部品とシステムの文字スタイル・色を使う。金額・グラフに VoiceOver の読み上げ文を付ける | C-01 |
| NFR-07 表記 | 画面・同梱データにロゴを入れない。発信元の名前は取込設定の説明にだけ使う | C-01, C-05 |
| NFR-08 データの収集なし | 分析・広告・クラッシュ収集を入れない | AD-12 |
| NFR-09 iOS 17 以上 | `project.yml` の配布先を iOS 17.0 にする | AD-10 |
| NFR-10 課金なし | StoreKit を組み込まない | — |
| NFR-11 テンプレートで対応 | 発信元ごとの処理をテンプレートの記述（項目・種別・状態・照合・固定カテゴリ・店名の要入力語）で表す | C-04, C-05 |
| NFR-12 iPhone のバックアップ | データベースをバックアップ対象から外さない | 7.1 節 |
| NFR-13 試験容易性 | 規則を KakeiboCore に集め、ポートで外部を差し替える | AD-02, AD-03 |

---

## 12. リスク

| ID | リスク | 影響 | 対策 |
| --- | --- | --- | --- |
| RSK-01 | メール受信オートメーションが確認なしで動かない、または引数を渡せない（VER-01・02） | 自動取込が成り立たない | MVP の実装の最初に C-02 と最小の解析だけを AltServer で実機に入れ、VER-01〜04 を先に確かめる |
| RSK-02 | バックグラウンド起動での取込が 1 秒を超える | オートメーションが打ち切られる恐れ | 起動時の処理を最小にする（C-16 の保守処理は取込では後回しにする）。システム試験で実測する |
| RSK-03 | Mac がなく、ビルドエラーの確認が CI 頼みになる | 修正の往復が遅い | 規則を KakeiboCore に寄せる（AD-02）。Swift for Windows で手元でも KakeiboCore を試験できるようにする |
| RSK-04 | JRE CARD の実メールが手に入らない（TBD-02） | 解析の正しさを実機まで確かめられない | 公式サイトの説明で仮テンプレートを作り、システム試験で作者の実メールを当てて直す。テンプレートだけの修正で済む（NFR-11） |
| RSK-05 | カード会社がメールの書式を変える | 取込が止まる | 未解析トレイと未解析の通知（FR-IMP-18）ですぐ気づく。テンプレートの修正で直す |

---

## 13. トレーサビリティ

### 13.1 要求 → コンポーネント

| 要求 | コンポーネント |
| --- | --- |
| FR-IMP-01, 02 | C-02, C-03 |
| FR-IMP-03, 04 | C-03, C-14, C-12 |
| FR-IMP-05〜08, 11 | C-04, C-05 |
| FR-IMP-09, 10 | C-04, C-06, C-10 |
| FR-IMP-12, 13 | C-07, C-09, C-01 |
| FR-IMP-14 | C-01, C-20 |
| FR-IMP-15〜17 | C-01, C-05 |
| FR-IMP-18 | C-03, C-11 |
| FR-IMP-19 | C-04, C-06, C-09 |
| FR-IMP-20, 21 | C-04, C-05 |
| FR-IMP-22 | C-06, C-03 |
| FR-IMP-23 | C-03 |
| FR-IMP-24 | C-02, C-03, C-01 |
| FR-IMP-25 | C-04, C-03 |
| FR-IMP-26 | C-02, C-03, C-04, C-16 |
| FR-NTF-01, 04 | C-03, C-11, C-15 |
| FR-NTF-02, 03, 05, 06 | C-11, C-20, C-01 |
| FR-NTF-07 | C-01, C-12 |
| FR-TRX-01〜06 | C-01, C-20, C-12 |
| FR-SUM-01〜04 | C-08, C-01 |
| FR-SUM-05 | C-08, C-01（v1） |
| FR-BUD-01〜04 | C-08, C-01 |
| FR-BUD-05 | C-08, C-03, C-11 |
| FR-BAL-01, 03 | C-01, C-20, C-12 |
| FR-BAL-02, 04, 07, 09, 10 | C-09, C-01 |
| FR-BAL-05 | C-06 |
| FR-BAL-06 | C-07, C-20 |
| FR-BAL-08 | C-07, C-03 |
| FR-BAL-11, 13, 16 | C-09, C-01 |
| FR-BAL-12 | C-06, C-16, C-05, C-01, C-12 |
| FR-BAL-14, 15 | C-20, C-07, C-03, C-01 |
| FR-BAL-17 | C-20, C-01 |
| FR-REC-01〜03 | C-09, C-03, C-11（v1） |
| FR-BAK-01〜03 | C-13, C-01, C-12 |
| FR-BAK-04 | C-16, C-11, C-15 |
| FR-BAK-05 | C-16, C-12, C-01 |
| FR-CAT-01〜03 | C-12（初期データ）, C-01, C-20 |
| FR-CAT-04 | C-01, C-20（v1） |
| FR-CAT-05, 06 | C-10, C-01, C-03, C-07, C-12, C-20 |
| FR-TPL-01, 02 | C-04, C-05 |
| FR-TPL-03 | C-18（EXT） |
| FR-TPL-04, 05 | C-01, C-05（EXT。設計は拡張時） |
| FR-FIX-01 | C-16, C-20, C-12, C-01 |
| FR-SRC-01 | C-01, C-12（v1） |
| FR-WGT-01 | C-17（v1） |
| FR-SIRI-01 | C-19（v1） |
| FR-ONB-01 | C-01（v1） |
| FR-SEC-01 | C-01（v1） |
| DR-01〜06 | C-12, C-16 |
| BR-01〜03, 13 | C-06 |
| BR-04, 07, 11, 12 | C-09 |
| BR-05, 06, 09 | C-07 |
| BR-10 | C-08 |
| BR-14 | C-04, C-12 |
| BR-15 | C-06, C-08, C-09, C-20 |

### 13.2 インタフェース → 結合試験の観点

| IFC | 結合試験で確かめること |
| --- | --- |
| IFC-01 | App Intent の引数がそのまま MailInput になり、結果の文字列が SRS IF-01 のとおりに返る |
| IFC-02 | 同梱テンプレートを C-05 が読み込み、C-04 が実際の見本メールを解析できる |
| IFC-03 | SwiftData に保存した取引を読み戻すと同じ値になる。取込の保存が 1 単位で、途中の失敗で取引が残らない |
| IFC-04 | 取込の結果に応じて、正しい内容と設定どおりの金額表示で通知の要求が出る |
| IFC-05 | 時計を差し替えると、予定 → 確定の判定が変わる |
| IFC-06 | 同梱テンプレートの全ファイルが読み込め、検証に通る |
| IFC-07 | 書き出した JSON を読み込むと全データが一致する。CSV の形式が IF-05 のとおり |
| IFC-08 | 通知の応答（テキスト入力）で取引の店名・タグ・メモが更新される |
| IFC-09 | 画面に渡す集計値・残高が、保存した取引から正しく計算される |
| IFC-10 | 速報・確報、未済の照合が保存データに対して正しく行われる |
