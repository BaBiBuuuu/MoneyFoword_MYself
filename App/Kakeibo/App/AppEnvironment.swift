import Foundation
import SwiftData
import Observation
import KakeiboCore

/// DD-SET-01 アプリの設定（標準の UserDefaults）
enum AppSettings {
    private static var defaults: UserDefaults { .standard }

    enum Key {
        static let showAmountInNotification = "showAmountInNotification"
        static let rawMailRetentionDays = "rawMailRetentionDays"
        static let backupReminderEnabled = "backupReminderEnabled"
        static let lastBackupExportAt = "lastBackupExportAt"
        static let firstLaunchAt = "firstLaunchAt"
    }

    static func registerDefaults() {
        let base = CoreSettings()
        defaults.register(defaults: [
            Key.showAmountInNotification: base.showAmountInNotification,
            Key.rawMailRetentionDays: base.rawMailRetentionDays,
            Key.backupReminderEnabled: base.backupReminderEnabled
        ])
        if defaults.object(forKey: Key.firstLaunchAt) == nil {
            defaults.set(Date(), forKey: Key.firstLaunchAt)
        }
    }

    static var core: CoreSettings {
        var s = CoreSettings()
        s.showAmountInNotification = defaults.bool(forKey: Key.showAmountInNotification)
        s.rawMailRetentionDays = defaults.integer(forKey: Key.rawMailRetentionDays)
        s.backupReminderEnabled = defaults.bool(forKey: Key.backupReminderEnabled)
        return s
    }

    static var lastBackupExportAt: Date? {
        get { defaults.object(forKey: Key.lastBackupExportAt) as? Date }
        set { defaults.set(newValue, forKey: Key.lastBackupExportAt) }
    }

    static var firstLaunchAt: Date {
        defaults.object(forKey: Key.firstLaunchAt) as? Date ?? Date()
    }
}

/// DD-APP-01 部品の組み立て（1 プロセスに 1 つ）
final class AppEnvironment: @unchecked Sendable {
    static let shared = AppEnvironment()

    let container: ModelContainer?
    let store: LedgerStore
    let clock: Clock
    let notifier: Notifier
    let catalog: TemplateCatalog?
    let catalogError: String?
    let importService: ImportService
    let updater: TransactionUpdater
    let maintenance: MaintenanceUseCase
    let storeError: String?

    /// 本番用
    convenience init() {
        AppSettings.registerDefaults()
        do {
            let container = try StoreLocation.makeContainer()
            self.init(container: container, store: SwiftDataLedgerStore(modelContainer: container),
                      notifier: UserNotificationNotifier(), storeError: nil)
        } catch {
            // ストアを開けないときはメモリ上で動かし、画面に警告を出す
            self.init(container: nil, store: InMemoryLedgerStore(), notifier: UserNotificationNotifier(),
                      storeError: "データを開けませんでした: \(error.localizedDescription)")
        }
    }

    /// 結合試験用（DD-IT）
    init(container: ModelContainer?, store: LedgerStore, notifier: Notifier, storeError: String? = nil,
         clock: Clock = SystemClock(calendar: .japan),
         catalog: Result<TemplateCatalog, CatalogError> = TemplateCatalog.bundled()) {
        self.container = container
        self.store = store
        self.notifier = notifier
        self.clock = clock
        self.storeError = storeError
        switch catalog {
        case .success(let c):
            self.catalog = c
            self.catalogError = nil
        case .failure(let e):
            self.catalog = nil
            self.catalogError = e.description
        }
        let useCase = ImportUseCase(store: store, notifier: notifier, clock: clock, catalog: self.catalog,
                                    settings: { AppSettings.core })
        self.importService = ImportService(useCase: useCase)
        self.updater = TransactionUpdater(
            store: store, clock: clock,
            genericMerchants: Set((self.catalog?.templates ?? []).compactMap { $0.template.record?.defaultMerchant }))
        self.maintenance = MaintenanceUseCase(store: store, notifier: notifier, clock: clock)
    }

    /// 起動時の準備（DD-DAT-03）
    func prepare() async {
        _ = try? await maintenance.seedIfNeeded()
        if let catalog {
            _ = try? await maintenance.fillCardBillingDefaults(issuers: catalog.issuers)
        }
        _ = try? await maintenance.recordFixedCosts()
    }

    /// 前面に来たときの保守（DD-MNT-01）
    func runMaintenance() async {
        let s = AppSettings.core
        _ = try? await maintenance.recordFixedCosts()
        _ = try? await maintenance.purgeRawBodies(retentionDays: s.rawMailRetentionDays)
        _ = await maintenance.rescheduleBackupReminder(settings: s, lastExportAt: AppSettings.lastBackupExportAt,
                                                       firstLaunchAt: AppSettings.firstLaunchAt)
    }
}

/// 画面の行き先（通知のタップなどから開く）
enum Route: Hashable, Identifiable {
    case transaction(UUID)
    case categoryPicker(UUID)
    case newTransaction
    case inbox
    case needsInput
    case budget
    case backup

    var id: String {
        switch self {
        case .transaction(let id): return "tx-\(id)"
        case .categoryPicker(let id): return "cat-\(id)"
        case .newTransaction: return "new"
        case .inbox: return "inbox"
        case .needsInput: return "needsInput"
        case .budget: return "budget"
        case .backup: return "backup"
        }
    }
}

enum Tab: Hashable {
    case home, ledger, budget, accounts, more
}

@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var tab: Tab = .home
    /// シートで開くもの
    var sheet: Route?

    func open(_ route: Route) {
        switch route {
        case .budget:
            sheet = nil
            tab = .budget
        default:
            sheet = route
        }
    }
}
