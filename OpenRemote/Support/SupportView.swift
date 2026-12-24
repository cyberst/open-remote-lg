import SwiftUI
import StoreKit

struct SupportView: View {
    @Bindable var store: SupportManager

    var body: some View {
        List {
            Section {
                ForEach(SupportProduct.allCases) { tier in
                    let owned = store.history.dates[tier] != nil
                    Button {
                        if owned { store.letter = tier }
                        else { Task { await store.purchase(tier) } }
                    } label: {
                        LabeledContent {
                            if owned {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.accent)
                                    .accessibilityLabel("Purchased. Read thank-you note")
                            } else if let item = store.products[tier] {
                                Text(item.displayPrice).foregroundStyle(Theme.accent)
                            } else if store.loading {
                                ProgressView()
                            } else {
                                Text("Unavailable")
                            }
                        } label: {
                            Label {
                                Text(tier.name).foregroundStyle(.primary)
                            } icon: {
                                Text(tier.symbol).accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.busy || (!owned && store.products[tier] == nil))
                }
            } header: {
                VStack(spacing: 12) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.largeTitle).foregroundStyle(Theme.accent).accessibilityHidden(true)
                    Text("Buy Me a Coffee").font(.title.bold()).foregroundStyle(.primary)
                    Text("Open Remote is free and open source, with no ads or tracking. If you enjoy using it, you can treat me to something nice.")
                        .font(.body)
                }
                .textCase(nil).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding(.bottom, 16)
            } footer: {
                Text("Each treat is a one-time purchase that adds the same supporter badge to Settings. All remote features stay free.")
            }
            if !store.loading && SupportProduct.allCases.contains(where: {
                store.products[$0] == nil && store.history.dates[$0] == nil
            }) {
                Button("Retry Loading Prices") { Task { await store.load() } }
            }
            Button("Restore Purchases") { Task { await store.restore() } }
                .disabled(store.busy)
        }
        .navigationTitle("Support Open Remote")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.skipNextReview = true }
        .task { await store.load() }
        .sheet(item: $store.letter) { tier in
            ThankYouView(tier: tier)
        }
        .alert("Support Open Remote", isPresented: Binding(
            get: { store.message != nil }, set: { if !$0 { store.message = nil } }
        )) { Button("OK") {} } message: { Text(store.message ?? "") }
    }
}

struct SupporterBadge: View {
    let since: Date

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Proud Supporter")
                Text("Supporting Open Remote since \(since.formatted(.dateTime.month(.wide).year()))")
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "heart.fill")
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
        }
    }
}

struct ThankYouView: View {
    let tier: SupportProduct
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrate = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    ZStack {
                        Text(tier.symbol).font(.system(size: 66))
                        ForEach(0..<8) { index in
                            Image(systemName: index.isMultiple(of: 2) ? "heart.fill" : "sparkle")
                                .foregroundStyle(Theme.accent)
                                .offset(y: celebrate ? -74 : -38)
                                .rotationEffect(.degrees(Double(index) * 45))
                                .opacity(celebrate ? 1 : 0)
                        }
                    }
                    .frame(height: 180).accessibilityHidden(true)
                    Text(tier.thanks).font(.title.bold())
                    Text("I built Open Remote because I believe controlling your TV should be simple, private and free.\n\nYour support helps me keep it that way. Thank you for making my day.")
                        .font(.body).lineSpacing(4)
                    Text("— Simber").font(.title2.italic())
                }
                .multilineTextAlignment(.center).padding(24)
                .frame(maxWidth: 440).frame(maxWidth: .infinity)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.6)) { celebrate = true }
        }
    }
}
