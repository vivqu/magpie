import MagpieCore
import SwiftUI

/// A row on an owned item's page.
struct OwnedRow {
    let label: String
    var text = ""
    var link: URL?

    /// The filled ones, from the top. The rest can be added in Edit.
    static func all(of item: Item) -> [OwnedRow] {
        let price = item.price.map { Prices.main($0.details) }
        let day = item.dateBought.map(BoughtDay.text)
        return [
            OwnedRow(label: "Size", text: item.size),
            OwnedRow(label: "Fit", text: item.fit),
            OwnedRow(label: "Product page", link: item.url.flatMap { URL(string: $0) }),
            // The day and the price share a row once both are known.
            OwnedRow(label: day == nil ? "Paid" : "Bought", text: [day, price].compactMap(\.self).joined(separator: " for ")),
            OwnedRow(label: "Bought in", text: item.buyIn == .anywhere ? "" : item.buyIn.label),
            OwnedRow(label: "Type", text: [item.category, item.type].filter { !$0.isEmpty }.joined(separator: " › ")),
            OwnedRow(label: "Notes", text: item.notes),
            OwnedRow(label: "Description", text: item.details),
            OwnedRow(label: "Recommended by", text: item.recommendedBy, link: item.recommendedByURL.flatMap { URL(string: $0) }),
        ].filter { $0.link != nil || $0.text.contains { !$0.isWhitespace } }
    }

    static func host(of link: URL) -> String {
        guard let host = link.host() else { return "Link" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// The rows on an owned item's page.
struct OwnedDetails: View {
    let item: Item
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(OwnedRow.all(of: item), id: \.label) { row in
                RowLine()
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(row.label).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                        .frame(width: Theme.Size.formLabel, alignment: .leading)
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        if !row.text.isEmpty { Text(row.text) }
                        if let link = row.link {
                            Button { openURL(link) } label: { Text(OwnedRow.host(of: link)).underline().lineLimit(1) }.quiet()
                        }
                    }
                    .font(Theme.Fonts.body).lineSpacing(Theme.Size.bodyLeading).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, Theme.Space.s)
                .frame(minHeight: Theme.Size.ownedRow)
            }
        }
    }
}
