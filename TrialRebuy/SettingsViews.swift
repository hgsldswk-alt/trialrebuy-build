import Charts
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: LibraryModel
    @EnvironmentObject private var commerce: Commerce
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var path: [Route]

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        Screen {
            Text(L.t("settings.title")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if !Launch.isFree {
                Button { path.append(.paywall) } label: {
                    PremiumHero(title: L.t(commerce.entitlement?.purchasedPro == true ? "pay.unlocked" : "pay.title"),
                                subtitle: L.t("pay.lifetime"), compact: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.paywall")
            }
            StorageNotice()
            Text(L.t("settings.library")).sectionHeading()
            LazyVGrid(columns: columns, spacing: 9) {
                tile("share.title", "square.and.arrow.up", "settings.share", .share(nil))
                tile("code.title", "link", "settings.code", .code, tint: Theme.leaf)
                tile("backup.title", "tray.and.arrow.down", "settings.backup", .backup, tint: Theme.sand)
                tile("milestone.title", "sparkles", "settings.milestones", .milestones)
            }
            Text(L.t("settings.tools")).sectionHeading()
            LazyVGrid(columns: columns, spacing: 9) {
                premiumTile("stats.title", "chart.bar.xaxis", "settings.stats", .stats, .stats, tint: Theme.leaf, previewOnOpen: true)
                premiumTile("templates.title", "text.badge.plus", "settings.templates", .templates, .templates)
                tile("csv.title", "tablecells", "settings.csv", .csv, tint: Theme.sand)
                tile("reminders.title", "bell", "settings.reminders", .reminders, tint: Theme.leaf)
                tile("collections.title", "square.stack", "settings.collections", .collections, tint: Theme.sand)
                IconTile(title: L.t("settings.language"), symbol: "character.bubble", id: "settings.language") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        }
    }

    private func tile(_ key: String, _ icon: String, _ id: String, _ route: Route, tint: Color = Theme.rose) -> some View {
        IconTile(title: L.t(key), symbol: icon, id: id, tint: tint) { path.append(route) }
            .disabled(!model.ready)
    }

    private func premiumTile(_ key: String, _ icon: String, _ id: String, _ route: Route, _ feature: PremiumFeature,
                             tint: Color = Theme.rose, previewOnOpen: Bool = false) -> some View {
        IconTile(title: L.t(key), symbol: icon, id: id, tint: tint) {
            if previewOnOpen {
                commerce.usePremium(feature) { path.append(route); return true }
            } else {
                commerce.openPremium(feature) { path.append(route) }
            }
        }
        .disabled(!model.ready)
    }
}

struct MilestonesView: View {
    @EnvironmentObject private var model: LibraryModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var path: [Route]

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        Screen {
            EmptyIllustration().frame(maxWidth: .infinity)
            ForEach([5, 15, 30], id: \.self) { count in
                if model.library.milestones.contains(count) {
                    IconTile(title: L.f("milestone.reached", count), symbol: "sparkles", id: "milestone." + String(count)) {
                        path.append(.milestone(count))
                    }
                } else {
                    Label(L.f("milestone.target", count), systemImage: "circle.dotted")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(10).whiteCard()
                }
            }
        }
        .navigationTitle(L.t("milestone.title")).navigationBarTitleDisplayMode(.inline)
    }
}

struct StatsView: View {
    @EnvironmentObject private var model: LibraryModel
    @State private var brand: String?

    private var groups: [Date: [Trial]] {
        let records = model.library.records.filter { brand == nil || $0.brand == brand }
        let calendar = Calendar.current
        return Dictionary(grouping: records.flatMap(\.trials)) { trial in
            calendar.dateInterval(of: .month, for: trial.date)?.start ?? trial.date
        }
    }

    var body: some View {
        Screen {
            Text(L.t("stats.brand")).sectionHeading()
            let brands = Set(model.library.records.map(\.brand).filter { !$0.isEmpty }).sorted()
            Menu {
                Button(L.t("records.all")) { brand = nil }
                ForEach(brands, id: \.self) { name in Button(name) { brand = name } }
            } label: {
                Label(brand ?? L.t("records.all"), systemImage: "line.3.horizontal.decrease")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 12).whiteCard()
            }
            .accessibilityIdentifier("stats.brand")
            if groups.isEmpty {
                EmptyIllustration().frame(maxWidth: .infinity)
                Text(L.t("stats.empty"))
            }
            ForEach(groups.keys.sorted(by: >), id: \.self) { month in
                VStack(alignment: .leading, spacing: 8) {
                    Label(month.formatted(.dateTime.year().month(.wide)), systemImage: "calendar").font(.headline)
                    Chart(Verdict.allCases) { verdict in
                        let count = (groups[month] ?? []).filter { $0.verdict == verdict }.count
                        BarMark(x: .value(L.t("stats.count"), count), y: .value(L.t("stats.verdict"), verdict.label))
                            .foregroundStyle(verdict.hue)
                            .annotation(position: .trailing) { Text(count, format: .number).font(.caption) }
                    }
                    .frame(height: 118)
                }
                .padding(12).whiteCard()
            }
        }
        .navigationTitle(L.t("stats.title")).navigationBarTitleDisplayMode(.inline)
    }
}

struct TemplatesView: View {
    @EnvironmentObject private var model: LibraryModel
    @EnvironmentObject private var commerce: Commerce
    @State private var text = ""
    @State private var editing: UUID?
    @State private var busy = false

    var body: some View {
        Screen {
            Text(L.t("templates.intro")).font(.subheadline).foregroundStyle(Theme.muted)
            TextField(L.t("reason.prompt"), text: $text)
                .padding(12).whiteCard().accessibilityIdentifier("templates.field")
                .onChange(of: text) { _, value in if value.count > 100 { text = String(value.prefix(100)) } }
            PrimaryButton(title: L.t("action.save"), symbol: "checkmark", id: "templates.save") {
                let reason = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !reason.isEmpty else { return }
                let id = editing ?? UUID()
                commerce.usePremium(.templates) {
                    busy = true
                    defer { busy = false }
                    let write = model.update { library in
                        if let index = library.templates.firstIndex(where: { $0.id == id }) {
                            library.templates[index].text = reason
                        } else {
                            library.templates.append(ReasonTemplate(id: id, text: reason))
                        }
                    }
                    guard await write?.value == true else { editing = id; return false }
                    text = ""
                    editing = nil
                    return true
                }
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            StorageNotice()
            ForEach(model.library.templates) { item in
                HStack(spacing: 8) {
                    Button {
                        editing = item.id
                        text = item.text
                    } label: {
                        Label(item.text, systemImage: "text.bubble")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("templates.edit." + item.id.uuidString)
                    Button(role: .destructive) {
                        model.update { $0.templates.removeAll { $0.id == item.id } }
                        if editing == item.id { editing = nil; text = "" }
                    } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(L.t("record.delete"))
                    .accessibilityIdentifier("templates.delete." + item.id.uuidString)
                }
                .padding(.horizontal, 10).whiteCard()
            }
        }
        .disabled(busy)
        .navigationTitle(L.t("templates.title")).navigationBarTitleDisplayMode(.inline)
    }
}

struct CSVView: View {
    @EnvironmentObject private var model: LibraryModel
    @EnvironmentObject private var commerce: Commerce
    @State private var selecting = false
    @State private var busy = false
    @State private var pending: [ProductRecord] = []
    @State private var status: String?
    @State private var report: LibraryExportDocument?
    @State private var exportingReport = false
    @State private var previewReport = false

    var body: some View {
        Screen {
            Text(L.t("csv.intro")).font(.subheadline)
            Text(verbatim: "brand,product,shade,verdict,reason")
                .font(.system(.footnote, design: .monospaced)).padding(10).whiteCard()
            PrimaryButton(title: L.t("csv.choose"), symbol: "doc", id: "csv.choose") {
                commerce.openPremium(.csv) {
                    if Launch.testing, let text = ProcessInfo.processInfo.environment["TRIALREBUY_CSV"] {
                        loadFixture(text)
                    } else {
                        selecting = true
                    }
                }
            }
            .disabled(busy)
            PrimaryButton(title: L.t("csv.export"), symbol: "square.and.arrow.up", id: "csv.export", secondary: true) {
                commerce.authorizePremium(.report) { preview in
                    previewReport = preview
                    report = LibraryExportDocument(data: CSVReport.encode(model.library.records))
                    if Launch.testing { finishReport(succeeded: true) }
                    else { exportingReport = true }
                }
            }
            .disabled(busy || model.library.records.isEmpty)
            if !pending.isEmpty {
                Text(L.f("csv.preview", pending.count)).font(.headline).accessibilityIdentifier("csv.preview")
                PrimaryButton(title: L.t("action.import"), symbol: "square.and.arrow.down", id: "csv.confirm") {
                    commerce.updateClock()
                    guard canImport else { commerce.showingPaywall = true; return }
                    commerce.usePremium(.csv) { await commit() }
                }
                .disabled(busy)
            }
            if busy { ProgressView() }
            if let status { Text(status).font(.footnote).accessibilityIdentifier("csv.status") }
            StorageNotice()
        }
        .navigationTitle(L.t("csv.title")).navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            Task {
                busy = true
                pending = []
                status = nil
                defer { busy = false }
                do { pending = try await model.disk.parseCSV(result.get()) }
                catch { status = L.t("csv.invalid") }
            }
        }
        .fileExporter(isPresented: $exportingReport, document: report, contentType: .commaSeparatedText,
                      defaultFilename: "TrialRebuy-Report") { result in
            switch result {
            case .success: finishReport(succeeded: true)
            case .failure: finishReport(succeeded: false)
            }
        }
    }

    private func finishReport(succeeded: Bool) {
        if succeeded && previewReport { commerce.consumePreview(.report) }
        status = L.t(succeeded ? "csv.exported" : "csv.exportError")
        report = nil
        previewReport = false
    }

    private func loadFixture(_ text: String) {
        status = nil
        do { pending = try CSVImport.parse(Data(text.utf8)) }
        catch { status = L.t("csv.invalid") }
    }

    private var canImport: Bool {
        let ids = Set(model.library.records.map(\.id))
        let newCount = pending.filter { !ids.contains($0.id) }.count
        return PremiumLimits.canAddProducts(model.library.records.count, adding: newCount, hasPro: commerce.hasPro)
    }

    @MainActor private func commit() async -> Bool {
        guard !busy, !pending.isEmpty else { return false }
        guard canImport else { commerce.showingPaywall = true; return false }
        busy = true
        defer { busy = false }
        let records = pending
        let saved = await model.update { library in
            let ids = Set(library.records.map(\.id))
            library.records += records.filter { !ids.contains($0.id) }
            for threshold in [5, 15, 30] where library.records.count >= threshold {
                library.milestones.insert(threshold)
            }
        }?.value
        if saved == true { pending = [] }
        status = L.t(saved == true ? "csv.done" : "storage.saveError")
        return saved == true
    }
}

struct LibraryExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw LibraryDisk.Failure.invalid }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupView: View {
    @EnvironmentObject private var model: LibraryModel
    @EnvironmentObject private var commerce: Commerce
    @State private var selecting = false
    @State private var exporting = false
    @State private var busy = false
    @State private var document: LibraryExportDocument?
    @State private var previewExport = false
    @State private var pending: Backup?
    @State private var status: String?

    var body: some View {
        Screen {
            Text(L.t("backup.intro")).font(.subheadline).foregroundStyle(Theme.muted)
            IconTile(title: L.t("backup.export"), symbol: "square.and.arrow.up", id: "backup.export") {
                commerce.authorizePremium(.backup) { isPreview in
                    Task { await prepareExport(isPreview: isPreview) }
                }
            }
            .disabled(!model.ready || busy)
            IconTile(title: L.t("backup.restore"), symbol: "tray.and.arrow.down", id: "backup.restore", tint: Theme.leaf) {
                if Launch.testing, let data = document?.data {
                    Task { await preview { try await model.disk.preview(data) } }
                } else {
                    selecting = true
                }
            }
            .disabled(!model.ready || busy)
            if let pending {
                Text(L.f("backup.preview", pending.library.records.count)).font(.headline).accessibilityIdentifier("backup.preview")
                Text(L.t("backup.keep")).font(.footnote)
                PrimaryButton(title: L.t("backup.apply"), symbol: "checkmark", id: "backup.confirm") {
                    Task { await restore(pending) }
                }.disabled(busy)
            }
            if busy { ProgressView() }
            if let status { Text(status).font(.footnote).accessibilityIdentifier("backup.status") }
            StorageNotice()
        }
        .navigationTitle(L.t("backup.title")).navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.json]) { result in
            Task {
                await preview {
                    let url = try result.get()
                    let data = try await model.disk.read(url, limit: LibraryDisk.backupLimit)
                    return try await model.disk.preview(data)
                }
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "TrialRebuy-Backup") { result in
            switch result {
            case .success:
                if previewExport { commerce.consumePreview(.backup) }
                status = L.t("backup.exported")
            case .failure: status = L.t("backup.exportError")
            }
            previewExport = false
            document = nil
        }
    }

    @MainActor private func prepareExport(isPreview: Bool) async {
        guard !busy else { return }
        busy = true
        status = nil
        defer { busy = false }
        do {
            let data = try await model.disk.export(model.library)
            document = LibraryExportDocument(data: data)
            if Launch.testing {
                if isPreview { commerce.consumePreview(.backup) }
                status = L.t("backup.exported")
            } else {
                previewExport = isPreview
                exporting = true
            }
        } catch {
            status = L.t("backup.exportError")
        }
    }

    @MainActor private func preview(_ operation: () async throws -> Backup) async {
        busy = true
        status = nil
        pending = nil
        defer { busy = false }
        do { pending = try await operation() }
        catch { status = L.t("backup.invalid") }
    }

    @MainActor private func restore(_ backup: Backup) async {
        busy = true
        status = nil
        defer { busy = false }
        do {
            try await model.restore(backup)
            status = L.t("backup.restored")
            pending = nil
        } catch {
            status = L.t("backup.restoreError")
        }
    }
}
