// HistoryPanel.swift
// List of all undo steps, like Photoshop's History. Newest step at the top, "Start" at the
// bottom. Click a row to show the board right after that step. Undone steps (redo) are
// dimmed; a new action removes them. Header and collapsing come from `SidebarPanel`.

import SwiftUI

struct HistoryPanel: View {
    var model: CanvasModel

    private let rowH: CGFloat = 26

    var body: some View {
        let history = model.history

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    // Newest first: walk the steps backwards.
                    ForEach(Array(history.steps.enumerated()).reversed(), id: \.element.id) { index, step in
                        row(title: step.name, position: index + 1, current: history.position) {
                            model.jumpInHistory(to: step.id)
                        }
                    }
                    // Position 0 = the board before the first step.
                    row(title: String(localized: "Start"), position: 0, current: history.position) {
                        model.jumpInHistory(to: nil)
                    }
                }
            }
            .onChange(of: history.position) { _, new in
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(new) }
            }
            .onAppear { proxy.scrollTo(history.position) }
        }
    }

    /// One line per step; too long = "…" at the end, full name on hover.
    private func row(title: String, position: Int, current: Int,
                     action: @escaping () -> Void) -> some View {
        let isCurrent = position == current
        let isUndone = position > current

        return Text(title)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: rowH)
            .background(isCurrent ? Color.accentColor.opacity(0.2) : Color.clear)
            .opacity(isUndone ? 0.4 : 1)
            .overlay(HoverToolTip(text: title))
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .id(position)
    }
}
