import Foundation

enum PremiumLimits {
    static let productLimit = 5
    static let historyDays = 30

    static func canAddProducts(_ existing: Int, adding: Int = 1, hasPro: Bool) -> Bool {
        adding == 0 || hasPro || (existing <= productLimit && adding <= productLimit - existing)
    }

    static func recentHistory(for product: ProductRecord, at date: Date = .now) -> [Trial] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -historyDays, to: date) ?? date
        let latest = product.latest?.id
        return product.trials.filter { $0.id == latest || $0.date >= cutoff }
    }
}
