import MagpieCore
import SwiftUI

/// What can be missing on an owned item's page. Clicking its prompt opens Edit with the cursor there.
enum OwnedField: Hashable {
    case brand, size, fit, link, bought, paid, boughtIn, notes

    var prompt: String {
        switch self {
        case .brand: "Who makes it?"
        case .size: "What size did you buy?"
        case .fit: "How does it fit?"
        case .link: "Paste the shop’s link"
        case .bought: "When did you buy it?"
        case .paid: "How much was it?"
        case .boughtIn: "Where did you buy it?"
        case .notes: "Anything else"
        }
    }

    /// The prompts an item's page shows, from the top.
    static func missing(on item: Item) -> [OwnedField] {
        let fields: [(OwnedField, Bool)] = [
            (.brand, item.brand.isEmpty), (.size, item.size.isEmpty), (.fit, item.fit.isEmpty), (.link, item.url == nil),
            (.bought, item.dateBought == nil), (.paid, item.price == nil), (.boughtIn, item.buyIn == .anywhere), (.notes, item.notes.isEmpty),
        ]
        return fields.filter(\.1).map(\.0)
    }
}

/// The rows on an owned item's page, with a prompt in each empty one.
struct OwnedDetails: View {
    let item: Item
    let fill: (OwnedField) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        let missing = OwnedField.missing(on: item)
        func prompt(_ label: String, _ field: OwnedField) -> some View {
            row(label) { Prompt(label: label, text: field.prompt) { fill(field) } }
        }
        return VStack(alignment: .leading, spacing: 0) {
            if missing.contains(.brand) { prompt("Brand", .brand) }
            if missing.contains(.size) { prompt("Size", .size) } else { text("Size", item.size) }
            if missing.contains(.fit) { prompt("Fit", .fit) } else { text("Fit", item.fit) }
            if let link = item.url.flatMap({ URL(string: $0) }) {
                row("Product page") {
                    Button { openURL(link) } label: { Text(Self.host(of: link)).underline().lineLimit(1) }.quiet()
                }
            } else {
                prompt("Product page", .link)
            }
            bought(prompt)
            if missing.contains(.boughtIn) { prompt("Bought in", .boughtIn) } else { text("Bought in", item.buyIn.label) }
            if !item.category.isEmpty || !item.type.isEmpty {
                text("Type", [item.category, item.type].filter { !$0.isEmpty }.joined(separator: " › "))
            }
            if missing.contains(.notes) { prompt("Notes", .notes) } else { text("Notes", item.notes) }
            if !item.details.isEmpty { text("Description", item.details) }
            if !item.recommendedBy.isEmpty || item.recommendedByURL != nil {
                row("Recommended by") {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        if !item.recommendedBy.isEmpty { Text(item.recommendedBy) }
                        if let link = item.recommendedByURL.flatMap({ URL(string: $0) }) {
                            Button { openURL(link) } label: { Text(Self.host(of: link)).underline().lineLimit(1) }.quiet()
                        }
                    }
                }
            }
        }
    }

    /// The day and the price share a row once both are known.
    @ViewBuilder private func bought(_ prompt: (String, OwnedField) -> some View) -> some View {
        let price = item.price.map { Prices.main($0.details) }
        if let day = item.dateBought.map(BoughtDay.text) {
            text("Bought", price.map { "\(day) for \($0)" } ?? day)
            if price == nil { prompt("Paid", .paid) }
        } else {
            prompt("Bought", .bought)
            if let price { text("Paid", price) } else { prompt("Paid", .paid) }
        }
    }

    static func host(of link: URL) -> String {
        guard let host = link.host() else { return "Link" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private func text(_ label: String, _ value: String) -> some View { row(label) { Text(value) } }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RowLine()
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(label).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                    .frame(width: Theme.Size.formLabel, alignment: .leading)
                content().font(Theme.Fonts.body).lineSpacing(Theme.Size.bodyLeading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Theme.Space.s)
            .frame(minHeight: Theme.Size.ownedRow)
        }
    }
}

/// A dashed box that asks for something the item doesn't have yet.
private struct Prompt: View {
    let label: String
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text).foregroundStyle(Theme.Colors.inkSoft)
                .lineLimit(1)
                .padding(.horizontal, Theme.Space.m)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.prompt, alignment: .leading)
                .overlay { Rectangle().strokeBorder(Theme.Colors.edge, style: Theme.Size.dashed) }
                .contentShape(.rect)
        }
        .quiet()
        .accessibilityLabel("\(label): \(text)")
        .accessibilityHint("Opens Edit")
    }
}
