import MurmureKit
import SwiftUI

/// Le contenu de la palette: champ de recherche et résultats, sur verre.
struct PaletteView: View {
    @Bindable var model: PaletteModel
    let activate: (PaletteRow) -> Void
    @FocusState private var focus: Field?

    enum Field { case search, heard, written }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                searchField
                if let item = model.correcting {
                    Divider().padding(.horizontal, 16)
                    correctionForm(item)
                } else if !model.rows.isEmpty {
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
        .onAppear { focus = .search }
        .onChange(of: model.correcting?.id) { _, id in
            focus = id == nil ? .search : .heard
        }
    }

    /// « Corriger… »: une correction du dictionnaire tirée d'une dictée de l'historique.
    private func correctionForm(_ item: HistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Corriger partout", "Fix Everywhere"))
                .font(.headline)
            Text(item.text)
                .lineLimit(4)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text(tr("Entendu", "Heard"))
                    TextField(tr("ex. on shape", "e.g. on shape"), text: $model.heard)
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: .heard)
                }
                GridRow {
                    Text(tr("Écrit", "Written"))
                    TextField(tr("ex. Onshape", "e.g. Onshape"), text: $model.written)
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: .written)
                }
            }
            Text(tr(
                "Vaut dès la prochaine dictée. Les dictées passées ne changent pas.",
                "Applies from the next dictation. Past dictations stay as they are."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(tr("Chercher une dictée ou une commande", "Search dictations or commands"), text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 24, weight: .regular))
                .focused($focus, equals: .search)
        }
        .padding(.horizontal, 20)
        .frame(height: 60)
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        PaletteRowView(row: row, selected: index == model.selection) { item in
                            model.startCorrection(item)
                        }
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
            if model.correcting != nil {
                Text(tr("↩ Ajouter au dictionnaire", "↩ Add to Dictionary"))
                Text(tr("esc Retour", "esc Back"))
            } else if let notice = model.notice {
                Text(notice)
            } else {
                Text(tr("↩ Coller", "↩ Paste"))
                Text(tr("⌘↩ Copier", "⌘↩ Copy"))
                if model.selectedHistory != nil {
                    Text(tr("⌘E Corriger", "⌘E Fix"))
                }
                Text(tr("esc Fermer", "esc Close"))
            }
            Spacer()
            Text("murmure")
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
    let correct: (HistoryItem) -> Void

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
            if selected, case .history(let item) = row {
                Button(tr("Corriger…", "Fix…")) { correct(item) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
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
