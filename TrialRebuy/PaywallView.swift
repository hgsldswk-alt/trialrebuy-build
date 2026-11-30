import StoreKit
import SwiftUI

struct PremiumHero: View {
    let title: String
    let subtitle: String
    var compact = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(compact ? .headline : .title.bold()).accessibilityAddTraits(.isHeader)
                Text(subtitle).font(compact ? .caption : .subheadline).foregroundStyle(.white.opacity(0.94))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image("premiumKeepsakeBox")
                .resizable().scaledToFit()
                .frame(width: compact ? 47 : 76, height: compact ? 47 : 76)
                .accessibilityHidden(true)
        }
        .padding(compact ? 15 : 21)
        .foregroundStyle(.white)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(LinearGradient(colors: [Color(hex: 0x76364A), Theme.accent],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .shadow(color: Theme.accent.opacity(0.2), radius: 12, x: 0, y: 4)
    }
}

struct PaywallView: View {
    @EnvironmentObject private var commerce: Commerce
    @Environment(\.dismiss) private var dismiss
    let presentedModally: Bool

    init(presentedModally: Bool = false) { self.presentedModally = presentedModally }

    private var unlocked: Bool { commerce.entitlement?.purchasedPro == true }

    var body: some View {
        Screen {
            PremiumHero(title: L.t(unlocked ? "pay.unlocked" : "pay.title"), subtitle: L.t("pay.hero"))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(unlocked ? "pay.unlocked" : "pay.status")
            if !unlocked, commerce.legacyDaysLeft > 0 {
                Label(L.f("pay.remaining", commerce.legacyDaysLeft), systemImage: "clock")
                    .font(.footnote.weight(.semibold))
                    .padding(10).background(Theme.sand, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("pay.legacyRemaining")
            }
            VStack(spacing: 0) {
                feature("premium.records", "pay.recordsBenefit", "square.stack", Theme.rose)
                Divider()
                feature("premium.history", "pay.historyBenefit", "clock.arrow.circlepath", Theme.sand)
                Divider()
                feature("stats.title", "pay.statsBenefit", "chart.bar.xaxis", Theme.leaf)
                Divider()
                feature("pay.files", "pay.filesBenefit", "square.and.arrow.up", Theme.sand)
                Divider()
                feature("pay.personal", "pay.personalBenefit", "paintpalette", Theme.rose)
                Divider()
                feature("collections.title", "pay.collectionsBenefit", "rectangle.on.rectangle", Theme.leaf)
            }
            .padding(.horizontal, 12).whiteCard()
            comparison
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { checkout }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { dismiss() } label: {
                    Label(L.t(presentedModally && !unlocked ? "pay.continue" : "pay.close"), systemImage: "xmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                .accessibilityIdentifier("pay.continue")
            }
        }
        .task { if !unlocked { await commerce.fetchProducts() } }
    }

    private var checkout: some View {
        VStack(spacing: 7) {
            if !unlocked {
                Button {
                    Task { await commerce.buyPro() }
                } label: {
                    VStack(spacing: 3) {
                        Label(purchaseTitle, systemImage: "checkmark.seal.fill").font(.headline)
                        Text(L.t("pay.forever")).font(.caption.weight(.medium))
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(.white)
                    .background(Theme.accent.opacity(commerce.busy ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain).disabled(commerce.busy || commerce.loadingProduct).accessibilityIdentifier("pay.buy")
            }
            Text(L.t("pay.notice")).font(.caption).foregroundStyle(Theme.muted)
            Button(L.t("pay.restore")) { Task { await commerce.restore() } }
                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                .disabled(commerce.busy).accessibilityIdentifier("pay.restore")
            if commerce.busy { ProgressView() }
            if let message = commerce.message {
                Text(message).font(.footnote).multilineTextAlignment(.center).accessibilityIdentifier("pay.message")
            }
        }
        .padding(.top, 9).padding(.horizontal, 16)
        .frame(maxWidth: 600).frame(maxWidth: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private var purchaseTitle: String {
        if let price = commerce.product?.displayPrice { return L.f("pay.buyPrice", price) }
        if commerce.loadingProduct { return L.t("pay.loadingPrice") }
        return Launch.testing ? L.f("pay.buyPrice", "US$4.99") : L.t("pay.buy")
    }

    private func feature(_ title: String, _ benefit: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .frame(width: 39, height: 39)
                .background(tint, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(L.t(title)).font(.subheadline.bold())
                Text(L.t(benefit)).font(.footnote).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private var comparison: some View {
        VStack(spacing: 8) {
            compare(L.t("pay.compare"), L.t("pay.free"), L.t("pay.premium"), heading: true)
            Divider()
            compare(L.t("pay.productCount"), L.f("pay.limit", PremiumLimits.productLimit), L.t("pay.unlimited"))
            compare(L.t("pay.history"), L.t("pay.recent"), L.t("pay.allHistory"))
            compare(L.t("pay.reminders"), L.t("pay.basic"), L.t("pay.advanced"))
        }
        .padding(12).whiteCard()
    }

    private func compare(_ feature: String, _ free: String, _ premium: String, heading: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(feature).font(.caption.weight(heading ? .bold : .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(free).font(.caption).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
            Text(premium).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity).padding(5)
                .background(Theme.paleRose, in: RoundedRectangle(cornerRadius: 7))
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }
}
