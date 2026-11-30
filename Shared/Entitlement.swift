import Foundation

struct Entitlement: Codable, Equatable {
    static let legacyTrialDays = 30
    private static let secondsInDay: TimeInterval = 86_400
    var firstOpen: Date
    var proStartedAt: Date?
    var trialClaimedAt: Date?
    var purchasedPro: Bool
    var trialDays: Int

    init(firstOpen: Date = .now, proStartedAt: Date? = nil, trialClaimedAt: Date? = nil,
         purchasedPro: Bool = false, trialDays: Int = 0) {
        self.firstOpen = firstOpen
        self.proStartedAt = proStartedAt
        self.trialClaimedAt = trialClaimedAt
        self.purchasedPro = purchasedPro
        self.trialDays = trialDays
    }

    private enum CodingKeys: String, CodingKey {
        case firstOpen, proStartedAt, trialClaimedAt, purchasedPro, trialDays
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(firstOpen: try values.decode(Date.self, forKey: .firstOpen),
                  proStartedAt: try values.decodeIfPresent(Date.self, forKey: .proStartedAt),
                  trialClaimedAt: try values.decodeIfPresent(Date.self, forKey: .trialClaimedAt),
                  purchasedPro: try values.decode(Bool.self, forKey: .purchasedPro),
                  trialDays: try values.decodeIfPresent(Int.self, forKey: .trialDays) ?? Self.legacyTrialDays)
    }

    var trialStart: Date {
        let local = proStartedAt ?? firstOpen
        return min(local, trialClaimedAt ?? local)
    }
    var trialEnd: Date { trialStart.addingTimeInterval(Double(trialDays) * Self.secondsInDay) }

    mutating func startPaidMode(at date: Date) {
        if trialDays > 0, proStartedAt == nil { proStartedAt = date }
    }

    mutating func restoreLegacyTrial(at date: Date) {
        if trialDays == 0 { trialDays = Self.legacyTrialDays }
        trialClaimedAt = min(trialClaimedAt ?? date, date)
    }

    func hasPro(at date: Date, free: Bool = Launch.isFree) -> Bool {
        free || purchasedPro || (trialDays > 0 && date >= trialStart && date < trialEnd)
    }

    func remainingDays(at date: Date) -> Int {
        guard trialDays > 0, date < trialEnd else { return 0 }
        let days = ceil(trialEnd.timeIntervalSince(date) / Self.secondsInDay)
        return Int(min(Double(trialDays), days))
    }
}
