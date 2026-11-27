import SwiftUI

/// Popover listing the tags of the current results with counts; checked tags narrow the results.
struct TagFilterView: View {
    @Bindable var browser: BrowserModel
    let facets: [Library.Facet<String>]
    @State private var query = ""

    private var visibleFacets: [Library.Facet<String>] {
        let active = browser.tokens.compactMap { token -> String? in
            if case .tag(let tag) = token { tag } else { nil }
        }
        var rows = facets
        for tag in active where !rows.contains(where: { $0.value.caseInsensitiveCompare(tag) == .orderedSame }) {
            rows.insert(Library.Facet(value: tag, count: 0), at: 0)
        }
        let needle = SearchFolding.fold(query.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return rows }
        return rows.filter { SearchFolding.fold($0.value).contains(needle) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Tags filtern", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(10)
            Divider()
            if visibleFacets.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxHeight: .infinity)
            } else {
                List(visibleFacets, id: \.value) { facet in
                    Toggle(isOn: Binding(
                        get: { browser.contains(.tag(facet.value)) },
                        set: { _ in browser.toggle(.tag(facet.value)) }
                    )) {
                        HStack {
                            Text(facet.value)
                            Spacer()
                            Text(facet.count, format: .number)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .accessibilityLabel("\(facet.value), \(facet.count) Einträge")
                }
                .listStyle(.plain)
            }
        }
        .frame(width: 300, height: 420)
    }
}

/// Lays out children in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews: subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews: subviews, width: bounds.width)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row(y: current.y + current.height + spacing)
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
