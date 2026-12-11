import MurmureKit
import SwiftUI

/// Le contenu de la palette: champ de recherche et résultats, sur verre.
struct PaletteView: View {
    @Bindable var model: PaletteModel
    let activate: (PaletteRow) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                searchField
                if !model.rows.isEmpty {
                    Divider().padding(.horizontal, 16)
                    results
                }
                footer
            }
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 680, height: 460, alignment: .top)
        .onAppear { focused = true }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Chercher une dictée ou une commande", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 24, weight: .regular))
                .focused($focused)
        }
        .padding(.horizontal, 20)
        .frame(height: 60)
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        PaletteRowView(row: row, selected: index == model.selection)
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture { activate(row) }
                            .onHover { if $0 { model.selection = index } }
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 330)
            .onChange(of: model.selection) { _, selection in
                proxy.scrollTo(selection)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Text("↩ Coller")
            Text("⌘↩ Copier")
            Text("esc Fermer")
            Spacer()
            Text("Murmure")
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}

struct PaletteRowView: View {
    let row: PaletteRow
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 24)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(2)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? AnyShapeStyle(.selection) : AnyShapeStyle(.clear)))
    }

    private var symbol: String {
        switch row {
        case .command(let command): command.symbol
        case .history(let item):
            switch item.kind {
            case "translation": "translate"
            case "file": "doc.text"
            default: "text.quote"
            }
        }
    }

    private var title: String {
        switch row {
        case .command(let command): command.title
        case .history(let item): item.text
        }
    }

    private var subtitle: String? {
        guard case .history(let item) = row else { return nil }
        let when = item.date.formatted(.relative(presentation: .named))
        return [when, item.appName].compactMap { $0 }.joined(separator: " · ")
    }
}
