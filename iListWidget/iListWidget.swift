import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Timeline

struct ShoppingEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct ShoppingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShoppingEntry {
        ShoppingEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ShoppingEntry) -> Void) {
        let saved = WidgetSnapshot.load() ?? (context.isPreview ? .placeholder : .empty)
        completion(ShoppingEntry(date: .now, snapshot: saved))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShoppingEntry>) -> Void) {
        let entry = ShoppingEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .empty)
        // A app pede um reload explícito (WidgetCenter) sempre que a lista muda;
        // este refresh periódico é só uma rede de segurança.
        let nextRefresh = Calendar.current.date(byAdding: .hour, value: 4, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

// MARK: - Textos (nos dois idiomas, sem depender do bundle da app)

private struct WidgetStrings {
    let english: Bool
    init(_ language: String) { english = language == "en" }

    var toBuy: String { english ? "to buy" : "por comprar" }
    var allDone: String { english ? "All done! 🎉" : "Tudo comprado! 🎉" }
    func more(_ count: Int) -> String { english ? "+\(count) more" : "+\(count) mais" }
    func bought(_ name: String) -> String { english ? "Mark \(name) as bought" : "Marcar \(name) como comprado" }

    /// Galeria de widgets: segue o idioma do telemóvel.
    static var system: WidgetStrings {
        WidgetStrings((Locale.preferredLanguages.first ?? "pt").lowercased().hasPrefix("pt") ? "pt-PT" : "en")
    }
    var galleryDescription: String {
        english ? "See what's left and check it off without opening the app."
                : "Vê o que falta comprar e marca sem abrir a app."
    }
}

// MARK: - View

struct iListWidgetEntryView: View {
    var entry: ShoppingEntry
    @Environment(\.widgetFamily) private var family

    private var strings: WidgetStrings { WidgetStrings(entry.snapshot.language) }
    private var maxItems: Int {
        switch family {
        case .systemLarge: 8
        case .systemMedium: 4
        case .accessoryRectangular: 2
        default: 3
        }
    }
    private var visibleItems: [WidgetShoppingItem] { Array(entry.snapshot.items.prefix(maxItems)) }
    private var overflow: Int { max(0, entry.snapshot.totalCount - visibleItems.count) }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            default: home
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    // MARK: Ecrã bloqueado
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "cart.fill").font(.caption)
                Text("\(entry.snapshot.totalCount)").font(.title3.weight(.bold))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.snapshot.totalCount) \(strings.toBuy)")
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("\(entry.snapshot.totalCount) \(strings.toBuy)", systemImage: "cart.fill")
                .font(.headline)
            if visibleItems.isEmpty {
                Text(strings.allDone)
            } else {
                Text(visibleItems.map(\.name).joined(separator: ", ")).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Ecrã principal
    private var home: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("\(entry.snapshot.totalCount) \(strings.toBuy)", systemImage: "cart.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)

            if visibleItems.isEmpty {
                Spacer()
                Text(strings.allDone)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(visibleItems.enumerated()), id: \.offset) { _, item in row(item) }
                if overflow > 0 {
                    Text(strings.more(overflow))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ item: WidgetShoppingItem) -> some View {
        if let id = item.id {
            Button(intent: MarkBoughtIntent(itemId: id)) { rowLabel(item, icon: "circle") }
                .buttonStyle(.plain)
                .accessibilityLabel(strings.bought(item.name))
        } else {
            rowLabel(item, icon: item.icon)
        }
    }

    private func rowLabel(_ item: WidgetShoppingItem, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(.green)
                .frame(width: 18)
            Text(item.name)
                .font(.subheadline)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Widget

struct iListWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.widgetKind, provider: ShoppingProvider()) { entry in
            iListWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("iList")
        .description(Text(verbatim: WidgetStrings.system.galleryDescription))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}

#Preview(as: .systemSmall) {
    iListWidget()
} timeline: {
    ShoppingEntry(date: .now, snapshot: .placeholder)
}
