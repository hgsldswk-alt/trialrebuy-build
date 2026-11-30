import SwiftUI
import UserNotifications

enum ExpiryReminders {
    static func id(_ record: ProductRecord) -> String { "expiry." + record.id.uuidString }

    static func sync(_ record: ProductRecord) {
        guard !Launch.testing else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id(record)])
        guard let expires = record.expires,
              let fire = Calendar.current.date(byAdding: .day, value: -14, to: expires), fire > .now else { return }
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = L.t("expiry.notificationTitle")
            content.body = L.f("expiry.notificationBody", record.title, expires.formatted(date: .abbreviated, time: .omitted))
            content.sound = .default
            var parts = Calendar.current.dateComponents([.year, .month, .day], from: fire)
            parts.hour = 10
            try? await center.add(UNNotificationRequest(identifier: id(record), content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}

enum ProductReminders {
    enum Slot: String, CaseIterable {
        case daily, early, extra
        var repeatingID: String { "check-in." + rawValue }
        var singleID: String { repeatingID + ".once" }
    }

    static func schedule(_ slot: Slot, at time: Date, repeating: Bool) async throws -> Bool {
        if Launch.testing { return true }
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { return false }
        let calendar = Calendar.current
        var components = calendar.dateComponents([.hour, .minute], from: time)
        if !repeating {
            guard let nextDate = calendar.nextDate(after: .now, matching: components, matchingPolicy: .nextTime) else { return false }
            components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nextDate)
        }
        let content = UNMutableNotificationContent()
        content.title = L.t("app.name")
        content.body = L.t("reminders.notification")
        content.sound = .default
        let id = repeating ? slot.repeatingID : slot.singleID
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: repeating)
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        if repeating { center.removePendingNotificationRequests(withIdentifiers: [slot.singleID]) }
        return true
    }

    static func clearPremiumRepeats() {
        guard !Launch.testing else { return }
        let ids = [Slot.early, Slot.extra].map(\.repeatingID)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    static func clearAll() {
        guard !Launch.testing else { return }
        let ids = Slot.allCases.flatMap { [$0.repeatingID, $0.singleID] }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }
}

struct RemindersView: View {
    @EnvironmentObject private var commerce: Commerce
    @AppStorage("checkIn.minutes") private var savedMinutes = 20 * 60
    @State private var time = Date.now
    @State private var busy = false
    @State private var status: String?

    var body: some View {
        Screen {
            Text(L.t("reminders.intro")).font(.subheadline).foregroundStyle(Theme.muted)
            DatePicker(L.t("reminders.time"), selection: $time, displayedComponents: .hourAndMinute)
                .padding(12).whiteCard().accessibilityIdentifier("reminders.time")
            PrimaryButton(title: L.t("reminders.daily"), symbol: "bell", id: "reminders.daily") {
                Task { _ = await save(.daily, at: time, repeating: true) }
            }
            PrimaryButton(title: L.t("reminders.early"), symbol: "clock.arrow.circlepath", id: "reminders.early", secondary: true) {
                commerce.usePremium(.earlyReminder) {
                    await save(.early, at: time.addingTimeInterval(-3_600), repeating: commerce.hasPro)
                }
            }
            PrimaryButton(title: L.t("reminders.extra"), symbol: "bell.badge", id: "reminders.extra", secondary: true) {
                commerce.usePremium(.extraReminder) {
                    await save(.extra, at: time.addingTimeInterval(7_200), repeating: commerce.hasPro)
                }
            }
            Button(L.t("reminders.clear")) {
                ProductReminders.clearAll()
                status = L.t("reminders.cleared")
            }
            .frame(minHeight: 44).accessibilityIdentifier("reminders.clear")
            if let status { Text(status).font(.footnote).accessibilityIdentifier("reminders.status") }
        }
        .disabled(busy)
        .navigationTitle(L.t("reminders.title")).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            time = Calendar.current.date(bySettingHour: savedMinutes / 60, minute: savedMinutes % 60,
                                         second: 0, of: .now) ?? .now
        }
    }

    @MainActor private func save(_ slot: ProductReminders.Slot, at time: Date, repeating: Bool) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            guard try await ProductReminders.schedule(slot, at: time, repeating: repeating) else {
                status = L.t("reminders.permission")
                return false
            }
            if slot == .daily {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                savedMinutes = (parts.hour ?? 20) * 60 + (parts.minute ?? 0)
            }
            status = L.t(repeating ? "reminders.saved" : "reminders.savedOnce")
            return true
        } catch {
            status = L.t("reminders.error")
            return false
        }
    }
}
