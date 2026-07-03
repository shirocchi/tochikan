import SwiftUI

struct BottomNavigationItem<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    let systemImage: String
    var selectedSystemImage: String? = nil
    var isAction: Bool = false
}

struct FloatingNavigationControls<ID: Hashable>: View {
    let items: [BottomNavigationItem<ID>]
    let selected: ID
    let action: ID
    let onSelect: (ID) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                Button {
                    onSelect(item.id)
                } label: {
                    navigationButton(for: item)
                }
                .buttonStyle(FloatingNavigationButtonStyle())
                .accessibilityLabel(item.title)
            }
        }
        .frame(maxWidth: 350)
        .padding(.horizontal, 26)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .bottom)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func navigationButton(for item: BottomNavigationItem<ID>) -> some View {
        let isSelected = item.id == selected
        let isAction = item.id == action || item.isAction

        return Image(systemName: iconName(for: item, isSelected: isSelected))
            .font(.az(isAction ? 27 : 22))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(foregroundColor(isSelected: isSelected, isAction: isAction))
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .contentShape(Rectangle())
    }

    private func iconName(for item: BottomNavigationItem<ID>, isSelected: Bool) -> String {
        if isSelected, let selectedSystemImage = item.selectedSystemImage {
            return selectedSystemImage
        }
        return item.systemImage
    }

    private func foregroundColor(isSelected: Bool, isAction: Bool) -> Color {
        if isAction {
            return .primary
        }
        return isSelected ? .primary : Color(.systemGray3)
    }
}

private struct FloatingNavigationButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
