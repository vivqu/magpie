import SwiftUI

enum Screen: Hashable {
    case explore, all, add
}

struct MainWindow: View {
    @State private var screen = Screen.all

    var body: some View {
        VStack(spacing: 0) {
            (screen == .all ? Theme.Colors.ink : Theme.Colors.line).frame(height: Theme.Size.line)
            switch screen {
            case .explore: PlaceholderScreen(text: "Explore comes in milestone 4.")
            case .all: AllScreen()
            case .add: PlaceholderScreen(text: "Adding from a link comes in milestone 3.")
            }
        }
        .background(Theme.Colors.paper)
        .toolbar { header }
        .toolbarBackground(Theme.Colors.paper, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
    }

    @ToolbarContentBuilder private var header: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            HStack(spacing: Theme.Space.xxl) {
                tab("Explore", .explore)
                tab("All", .all)
            }
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .primaryAction) {
            Button { screen = .add } label: {
                Image(systemName: "plus")
                    .font(Theme.Fonts.plusIcon)
                    .foregroundStyle(Theme.Colors.ink)
                    .frame(width: Theme.Space.xxl, height: Theme.Space.xxl)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add an item")
        }
        .sharedBackgroundVisibility(.hidden)
    }

    private func tab(_ title: String, _ target: Screen) -> some View {
        let isSelected = screen == target
        return Button { screen = target } label: {
            // The hidden bold copy keeps the tabs from shifting when the selection changes.
            Text(title).font(Theme.Fonts.controlSelected).hidden()
                .overlay {
                    Text(title)
                        .font(isSelected ? Theme.Fonts.controlSelected : Theme.Fonts.control)
                        .foregroundStyle(isSelected ? Theme.Colors.ink : Theme.Colors.inkSoft)
                        .fixedSize()
                }
                .padding(.vertical, Theme.Space.s)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Stands in for a screen that hasn't been built yet.
struct PlaceholderScreen: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.inkSoft)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
