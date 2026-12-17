import SwiftUI

/// Modo loja: letra grande, um corredor de cada vez, ecrã sempre ligado e progresso.
struct ShoppingModeView: View {
    @ObservedObject var listVM: ListViewModel
    @ObservedObject var shopVM: ShopViewModel
    let accentColor: Color
    @Environment(\.dismiss) private var dismiss
    @State private var showFinish = false

    private var sections: [(category: ItemCategory, items: [ShoppingItem])] {
        listVM.items.filter { !$0.isChecked }.byAisle(shopVM.selectedStore)
    }
    private var inCart: [ShoppingItem] { listVM.items.filter(\.isChecked) }
    private var total: Int { listVM.items.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                progress
                if sections.isEmpty { allDone } else { list }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(Text(verbatim: shopVM.selectedStore?.name ?? L("shopping.title")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("catalog.close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("trip.finish") { showFinish = true }
                        .fontWeight(.semibold)
                        .disabled(inCart.isEmpty)
                }
            }
            .sheet(isPresented: $showFinish) {
                FinishTripView(shopVM: shopVM, listVM: listVM, accentColor: accentColor) { dismiss() }
            }
        }
        .tint(accentColor)
        .messageAlert(listVM.errorMessage, enabled: !showFinish) { listVM.errorMessage = nil }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(format: L("shopping.progress"), inCart.count, total))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
            ProgressView(value: Double(inCart.count), total: Double(max(total, 1)))
                .tint(accentColor)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var list: some View {
        List {
            ForEach(sections, id: \.category) { section in
                Section {
                    ForEach(section.items) { row($0) }
                } header: {
                    Label(section.category.localizedKey, systemImage: section.category.icon)
                        .font(.headline)
                        .foregroundStyle(accentColor)
                }
            }
            if !inCart.isEmpty {
                Section("home.section.incart") {
                    ForEach(inCart) { row($0) }
                }
            }
        }
        .animation(.default, value: listVM.items)
    }

    private func row(_ item: ShoppingItem) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            listVM.setChecked(item.id, !item.isChecked)
        } label: {
            HStack(spacing: 16) {
                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                    .font(.title)
                    .foregroundStyle(item.isChecked ? accentColor : Color(.systemGray3))
                Text(item.name)
                    .font(.title2.weight(.semibold))
                    .strikethrough(item.isChecked)
                    .foregroundStyle(item.isChecked ? .secondary : .primary)
                Spacer(minLength: 8)
                if let amount = item.amountText {
                    Text(amount)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item.isChecked ? .isSelected : [])
    }

    private var allDone: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72))
                .foregroundStyle(accentColor)
            Text("shopping.done").font(.title2.weight(.bold))
            if !inCart.isEmpty {
                Button("trip.title") { showFinish = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
