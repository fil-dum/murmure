import MurmureKit
import SwiftUI

/// Le contenu de la palette: champ de recherche et résultats, sur verre.
struct PaletteView: View {
    @Bindable var model: PaletteModel
    let activate: (PaletteRow) -> Void
    @FocusState private var focus: Field?

    enum Field { case search, edited }

    /// Marge transparente autour du verre: assez large pour que l'ombre ne soit pas coupée.
    static let margin: CGFloat = 48
    /// Le verre garde 660 × 440 au plus; la fenêtre ajoute la marge tout autour.
    static let windowSize = CGSize(width: 660 + 2 * margin, height: 440 + 2 * margin)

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
            .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
            Spacer(minLength: 0)
        }
        .padding(Self.margin)
        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .top)
        .onAppear { focus = .search }
        .onChange(of: model.correcting?.id) { _, id in
            focus = id == nil ? .search : .edited
        }
    }

    /// « Corriger… »: l'utilisateur corrige les mots dans le texte; chaque mot changé devient
    /// une correction du dictionnaire.
    private func correctionForm(_ item: HistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Corriger partout", "Fix Everywhere"))
                .font(.headline)
            TextEditor(text: $model.edited)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                .frame(height: 140)
                .focused($focus, equals: .edited)
            let pairs = model.pendingPairs
            if pairs.isEmpty {
                Text(tr("Corrige les mots mal transcrits directement dans le texte.", "Fix the misheard words right in the text."))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(pairs, id: \.self) { pair in
                        HStack(spacing: 8) {
                            Text(pair.heard).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Text(pair.written).fontWeight(.medium)
                        }
                    }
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
