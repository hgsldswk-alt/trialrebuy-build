import SwiftUI
import StoreKit
import UIKit

struct CaptureDraft: Equatable, Hashable {
    enum Mode: String { case record, query }
    let id: UUID
    var photo: UUID?
    var existing: UUID?

    init(id: UUID = UUID(), photo: UUID? = nil, existing: UUID? = nil) {
        self.id = id
        self.photo = photo
        self.existing = existing
    }
}

enum Route: Hashable {
    case capture(CaptureDraft), match(CaptureDraft), detail(UUID), share(UUID?), milestone(Int)
    case code, backup, paywall, stats, templates, csv, milestones, reminders, collections
}

enum Tab: String, CaseIterable {
    case home, records, settings
    var symbol: String {
        switch self {
        case .home: "house"
        case .records: "square.stack"
        case .settings: "gearshape"
        }
    }
}

@main
struct TrialRebuyApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.light)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @StateObject private var model = LibraryModel()
    @StateObject private var commerce = Commerce()
    @State private var tab = Tab.home
    @State private var path: [Route] = []
    @State private var keyboard = false
    @State private var homeBusy = false
    @State private var initialized = false
    @State private var awaitingWelcome = false
    @Environment(\.scenePhase) private var scene
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        Group {
            if initialized && !awaitingWelcome {
                mainInterface
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.base)
            }
        }
        .environment(\.libraryPalette, model.library.style.palette)
        .tint(Theme.accent(for: model.library.style.palette))
        .environmentObject(model)
        .environmentObject(commerce)
        .fullScreenCover(isPresented: $commerce.showingPaywall, onDismiss: { awaitingWelcome = false }) {
            NavigationStack { PaywallView(presentedModally: true) }
                .environmentObject(commerce)
                .tint(Theme.accent)
        }
        .alert(L.t("premium.preview"), isPresented: $commerce.confirmingPreview) {
            Button(L.t("premium.previewConfirm")) { commerce.finishPreviewPrompt(confirmed: true) }
                .accessibilityIdentifier("premium.previewConfirm")
            Button(L.t("action.cancel"), role: .cancel) { commerce.finishPreviewPrompt(confirmed: false) }
        }
        .task { await model.load() }
        .task { await commerce.start() }
        .onChange(of: commerce.startupReady && !commerce.hasPro) { _, free in
            if free { ProductReminders.clearPremiumRepeats() }
        }
        .onChange(of: commerce.startupReady && (model.ready || model.failed), initial: true) { _, ready in
            guard ready, !initialized else { return }
            if Launch.testing, Launch.arguments.contains("-paywall") { path = [.paywall] }
            else if commerce.claimWelcomePaywall(hasExistingLibrary: model.hadExistingData || model.failed) {
                awaitingWelcome = true
                commerce.showingPaywall = true
            }
            initialized = true
        }
        .task(id: commerce.entitlement?.trialEnd) {
            guard let entitlement = commerce.entitlement, entitlement.trialDays > 0 else { return }
            let seconds = entitlement.trialEnd.timeIntervalSinceNow
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            if !Task.isCancelled { commerce.updateClock() }
        }
        .onChange(of: scene) { _, phase in
            if phase == .active {
                commerce.updateClock()
                if !Launch.testing { model.update { $0.review.use(at: .now) } }
            }
            if phase == .background { model.flushInBackground() }
        }
    }

    private var mainInterface: some View {
        NavigationStack(path: $path) {
            Group {
                switch tab {
                case .home: HomeView(path: $path, homeBusy: $homeBusy)
                case .records: RecordsView(path: $path)
                case .settings: SettingsView(path: $path)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !keyboard { tabs }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                destination(route).toolbar(.visible, for: .navigationBar)
            }
        }
        .onChange(of: path) { old, new in
            let removed = Set(old.compactMap(temporaryPhoto)).subtracting(new.compactMap(temporaryPhoto))
            for id in removed where !model.library.photoIDs.contains(id) {
                Task { await model.disk.discardPhoto(id) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
        .task(id: reviewEligible) {
            guard reviewEligible else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, reviewEligible else { return }
            Task { @MainActor in
                guard reviewEligible else { return }
                let previous = model.library.review.requestedVersion
                let task = model.update { $0.review.markRequested(version: version) }
                if await task?.value == true, reviewIdle {
                    requestReview()
                } else {
                    model.update {
                        $0.review.requestedVersion = previous
                        $0.review.qualified = true
                    }
                }
            }
        }
    }

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1" }
    private var reviewIdle: Bool {
        scene == .active && tab == .home && path.isEmpty && !keyboard && !model.failed &&
        model.undoRecord == nil && model.library.pendingMilestones.isEmpty && !homeBusy &&
        !commerce.showingPaywall && !commerce.confirmingPreview
    }
    private var reviewEligible: Bool {
        !Launch.testing && reviewIdle && model.library.review.canRequest(version: version)
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .capture(let draft): CaptureView(draft: draft)
        case .match(let draft): MatchView(draft: draft, path: $path)
        case .detail(let id): DetailView(id: id, path: $path)
        case .share(let id): ShareView(productID: id)
        case .milestone(let count): ShareView(milestone: count)
        case .code: CodeView()
        case .backup: BackupView()
        case .paywall: PaywallView()
        case .stats: StatsView()
        case .templates: TemplatesView()
        case .csv: CSVView()
        case .reminders: RemindersView()
        case .collections: CollectionsView()
        case .milestones: MilestonesView(path: $path)
        }
    }

    private func temporaryPhoto(_ route: Route) -> UUID? {
        switch route {
        case .capture(let draft), .match(let draft): draft.photo
        default: nil
        }
    }

    private var tabs: some View {
        HStack(spacing: 5) {
            ForEach(Tab.allCases, id: \.self) { item in
                Button {
                    if tab != item { tab = item }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol).font(.system(size: 17, weight: .medium))
                        Text(L.t("tab." + item.rawValue)).font(.caption2.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 45)
                    .background(tab == item ? Theme.paleRose : .clear, in: RoundedRectangle(cornerRadius: 11))
                    .foregroundStyle(tab == item ? Theme.accent : Theme.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == item ? [.isSelected] : [])
                .accessibilityIdentifier("tab." + item.rawValue)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 5)
        .background(.white)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

