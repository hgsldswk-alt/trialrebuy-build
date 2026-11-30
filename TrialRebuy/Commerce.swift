import StoreKit
import SwiftUI
import Security

private enum CommerceDisk {
    static func keychain(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "TrialRebuy.Entitlement",
         kSecAttrAccount as String: key]
    }

    static func load() -> Entitlement? {
        let query = keychain("v1").merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { _, new in new }
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
           let value = try? JSONDecoder().decode(Entitlement.self, from: data) { return value }
        if let data = UserDefaults.standard.data(forKey: "entitlement.v1"),
           let value = try? JSONDecoder().decode(Entitlement.self, from: data) { return value }
        return nil
    }

    static func save(_ value: Entitlement) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: "entitlement.v1")
        let query = keychain("v1")
        let fields = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, fields as CFDictionary) == errSecItemNotFound {
            let item = query.merging(fields) { _, new in new }
                .merging([kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { _, new in new }
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}

private actor EntitlementStore {
    func load() -> Entitlement? { CommerceDisk.load() }
    func save(_ value: Entitlement) { CommerceDisk.save(value) }
}

enum PremiumFeature: String, Hashable {
    case history, stats, templates, csv, report, backup, palette, earlyReminder, extraReminder
}

@MainActor
final class Commerce: ObservableObject {
    @Published private(set) var entitlement: Entitlement?
    @Published private(set) var product: StoreKit.Product?
    @Published private(set) var loadingProduct = false
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    @Published private(set) var startupReady = false
    @Published private(set) var usedPreviews: Set<String> = []
    @Published private var accessDate = Date.now
    @Published var showingPaywall = false
    @Published var confirmingPreview = false
    private(set) var newInstall = false
    private var pendingPreview: (@MainActor () -> Void)?
    private var ongoingPreviews: Set<PremiumFeature> = []
    private let disk = EntitlementStore()
    private var listener: Task<Void, Never>?
    private var loading = false
    private var entitlementEpoch = 0

    var hasPro: Bool { Launch.isFree || (entitlement?.hasPro(at: accessDate) ?? false) }
    var legacyDaysLeft: Int { hasPro ? (entitlement?.remainingDays(at: accessDate) ?? 0) : 0 }
    private var storagePrefix: String { Launch.testing ? "ui.premium." : "premium." }

    func updateClock() { accessDate = .now }

    func claimWelcomePaywall(hasExistingLibrary: Bool) -> Bool {
        let key = storagePrefix + "welcomeSeen"
        guard newInstall, !hasExistingLibrary, !hasPro, entitlement?.trialDays == 0,
              !Launch.arguments.contains("-skip-first-paywall"),
              !UserDefaults.standard.bool(forKey: key) else { return false }
        UserDefaults.standard.set(true, forKey: key)
        return true
    }

    func openPremium(_ feature: PremiumFeature, action: @escaping @MainActor () -> Void) {
        updateClock()
        guard entitlement != nil || Launch.isFree else { return }
        if !hasPro && usedPreviews.contains(feature.rawValue) { showingPaywall = true }
        else { action() }
    }

    func usePremium(_ feature: PremiumFeature, action: @escaping @MainActor () async -> Bool) {
        authorizePremium(feature) { preview in
            if preview { self.ongoingPreviews.insert(feature) }
            Task {
                defer { if preview { self.ongoingPreviews.remove(feature) } }
                if await action(), preview { self.consumePreview(feature) }
            }
        }
    }

    func authorizePremium(_ feature: PremiumFeature, action: @escaping @MainActor (_ preview: Bool) -> Void) {
        updateClock()
        guard entitlement != nil || Launch.isFree else { return }
        if hasPro {
            action(false)
        } else if usedPreviews.contains(feature.rawValue) {
            showingPaywall = true
        } else if pendingPreview == nil, !ongoingPreviews.contains(feature) {
            pendingPreview = { action(!self.hasPro) }
            confirmingPreview = true
        }
    }

    func consumePreview(_ feature: PremiumFeature) {
        usedPreviews.insert(feature.rawValue)
        UserDefaults.standard.set(usedPreviews.sorted(), forKey: storagePrefix + "previews")
    }

    func finishPreviewPrompt(confirmed: Bool) {
        let action = pendingPreview
        pendingPreview = nil
        if confirmed { action?() }
    }

    func start() async {
        guard !loading, entitlement == nil else { return }
        loading = true
        defer {
            loading = false
            startupReady = true
        }
        if Launch.testing, Launch.arguments.contains("-reset") {
            for key in ["previews", "welcomeSeen"] { UserDefaults.standard.removeObject(forKey: storagePrefix + key) }
        }
        usedPreviews = Set(UserDefaults.standard.stringArray(forKey: storagePrefix + "previews") ?? [])
        if Launch.testing {
            var value = Entitlement()
            if Launch.arguments.contains("-legacy") || Launch.arguments.contains("-expired") {
                value.trialDays = Entitlement.legacyTrialDays
                value.startPaidMode(at: Launch.arguments.contains("-expired")
                                    ? Date.now.addingTimeInterval(-31 * 86_400) : .now)
            }
            value.purchasedPro = Launch.arguments.contains("-purchased")
            newInstall = value.trialDays == 0
            updateClock()
            entitlement = value
            return
        }
        let existing = await disk.load()
        newInstall = existing == nil
        var value = existing ?? Entitlement()
        if !Launch.isFree { value.startPaidMode(at: .now) }
        updateClock()
        entitlement = value
        await disk.save(value)
        if existing != nil { startupReady = true }
        guard !Launch.isFree else { return }
        listener = Task { [weak self] in
            for await update in StoreKit.Transaction.updates {
                guard let self, case .verified(let transaction) = update else { continue }
                guard [Launch.proID, Launch.trialID].contains(transaction.productID) else { continue }
                await self.consume(transaction)
                await self.refresh()
                await transaction.finish()
            }
        }
        await refresh()
    }

    func fetchProducts() async {
        guard product == nil, !loadingProduct, !Launch.testing, !Launch.isFree else { return }
        loadingProduct = true
        defer { loadingProduct = false }
        do {
            let available = try await StoreKit.Product.products(for: [Launch.proID])
            product = available.first
            message = product == nil ? L.t("pay.offline") : nil
        } catch {
            message = L.t("pay.offline")
        }
    }

    private func consume(_ transaction: StoreKit.Transaction) async {
        entitlementEpoch += 1
        guard var value = entitlement else { return }
        if transaction.productID == Launch.proID {
            value.purchasedPro = transaction.revocationDate == nil
        } else if transaction.productID == Launch.trialID, transaction.revocationDate == nil {
            value.restoreLegacyTrial(at: transaction.originalPurchaseDate)
        }
        updateClock()
        entitlement = value
        await disk.save(value)
    }

    private func refresh() async {
        let epoch = entitlementEpoch
        var purchase: StoreKit.Transaction?
        var uncertainPro = false
        var claimDate: Date?
        for await result in StoreKit.Transaction.currentEntitlements {
            switch result {
            case .verified(let item):
                guard item.revocationDate == nil else { continue }
                if item.productID == Launch.proID { purchase = item }
                if item.productID == Launch.trialID {
                    claimDate = min(claimDate ?? item.originalPurchaseDate, item.originalPurchaseDate)
                }
            case .unverified(let item, _):
                if item.productID == Launch.proID { uncertainPro = true }
            }
        }
        let latest = await StoreKit.Transaction.latest(for: Launch.proID)
        guard epoch == entitlementEpoch, var value = entitlement else { return }
        if purchase != nil { value.purchasedPro = true }
        else if !uncertainPro, case .verified(let transaction)? = latest {
            value.purchasedPro = transaction.revocationDate == nil
        }
        if let claimDate { value.restoreLegacyTrial(at: claimDate) }
        updateClock()
        entitlement = value
        await disk.save(value)
    }

    func buyPro() async {
        guard !busy, !Launch.isFree, entitlement?.purchasedPro != true else { return }
        busy = true
        message = nil
        defer { busy = false }
        if Launch.testing {
            if var value = entitlement {
                value.purchasedPro = true
                entitlement = value
            }
            return
        }
        guard let product else {
            await fetchProducts()
            return
        }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await consume(transaction)
                await transaction.finish()
            case .success(.unverified): message = L.t("pay.unverified")
            case .pending: message = L.t("pay.pending")
            case .userCancelled: break
            @unknown default: message = L.t("pay.offline")
            }
        } catch {
            message = L.t("pay.offline")
        }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            if !Launch.testing {
                try await AppStore.sync()
                await refresh()
            }
            if hasPro { message = L.t("pay.restored") }
            else if entitlement?.trialClaimedAt != nil { message = L.t("pay.receiptsSynced") }
            else { message = L.t("pay.nothing") }
        } catch {
            message = L.t("pay.offline")
        }
    }
}
