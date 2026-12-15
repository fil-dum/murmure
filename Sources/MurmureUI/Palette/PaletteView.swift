import IslandKit
import MurmureKit
import SwiftUI

/// Le contenu de la palette, noire comme l'île: champ de recherche, résultats, rappel des touches.
struct PaletteView: View {
    @Bindable var model: PaletteModel
    let activate: (PaletteRow) -> Void
    @FocusState private var focus: Field?

    enum Field { case search, edited }

    /// Marge transparente autour: assez large pour que l'ombre ne soit pas coupée.
    static let margin: CGFloat = 48
    static let width: CGFloat = 660
    static let windowSize = CGSize(width: width + 2 * margin, height: 460 + 2 * margin)

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                searchField
                if let item = model.correcting {
                    separator
                    correctionForm(item)
                } else if !model.rows.isEmpty {
                    separator
                    results
                }
                footer
            }
            .background(.black, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 20, y: 10)
            Spacer(minLength: 0)
        }
        .padding(Self.margin)
        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .top)
        .environment(\.colorScheme, .dark)
        .onAppear { focus = .search }
        .onChange(of: model.correcting?.id) { _, id in
            focus = id == nil ? .search : .edited
        }
    }

    private var separator: some View {
        Rectangle().fill(Color(white: 0.13)).frame(height: 1).padding(.horizontal, 22)
    }

    /// « Corriger »: on retouche le texte; chaque mot changé devient une correction du dictionnaire.
    private func correctionForm(_ item: HistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Corriger partout", "Fix Everywhere"))
                .font(.system(size: 13, weight: .semibold))
            TextEditor(text: $model.edited)
                .font(.system(size: 14))
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(IslandColor.hover, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .frame(height: 140)
                .focused($focus, equals: .edited)
            let pairs = model.pendingPairs
            if pairs.isEmpty {
                Text(tr("Corrige les mots mal transcrits directement dans le texte.", "Fix the misheard words right in the text."))
                    .foregroundStyle(IslandColor.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(pairs, id: \.self) { pair in
                        HStack(spacing: 8) {
                            Text(pair.heard).foregroundStyle(IslandColor.secondary)
                            Image(systemName: "arrow.right").foregroundStyle(IslandColor.secondary)
                            Text(pair.written).fontWeight(.semibold)
                        }
                    }
                }
            }
            Text(tr(
                "Vaut dès la prochaine dictée. Les dictées passées ne changent pas.",
                "Applies from the next dictation. Past dictations stay as they are."))
                .font(.system(size: 11))
                .foregroundStyle(IslandColor.secondary)
        }
        .font(.system(size: 13))
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var searchField: some View {
        HStack(spacing: 14) {
            Image(systemName: "waveform")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(IslandColor.secondary)
                .frame(width: 24)
            TextField("", text: $model.query)
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .focused($focus, equals: .search)
                // Le texte d'invite de macOS est trop clair sur le noir.
                .background(alignment: .leading) {
                    if model.query.isEmpty {
                        Text(tr("Chercher une dictée ou une commande", "Search dictations or commands"))
                            .foregroundStyle(Color(white: 0.35))
                    }
                }
                .font(.system(size: 22))
                .accessibilityLabel(tr("Chercher une dictée ou une commande", "Search dictations or commands"))
        }
        .padding(.horizontal, 22)
        .frame(height: 62)
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Pas de LazyVStack ni d'identité par position: la liste gardait les rangées d'avant
                // quand on tapait une recherche.
                VStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        PaletteRowView(row: row, selected: index == model.selection) { model.startCorrection($0) }
                            .id(row.id)
                            .contentShape(Rectangle())
                            .onTapGesture { activate(row) }
                            .onHover { if $0 { model.selection = index } }
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.never)
            .frame(maxHeight: 350)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: model.selection) { _, selection in
                if model.rows.indices.contains(selection) { proxy.scrollTo(model.rows[selection].id) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 15) {
            if model.correcting != nil {
                Text(tr("↩ Ajouter au dictionnaire", "↩ Add to Dictionary"))
                Text(tr("esc Retour", "esc Back"))
            } else if let notice = model.notice {
                Text(notice).lineLimit(1)
            } else {
                Text(tr("↩ Coller", "↩ Paste"))
                Text(tr("⌘↩ Copier", "⌘↩ Copy"))
                if model.selectedHistory != nil {
                    Text(tr("⌘E Corriger", "⌘E Fix"))
                }
                Text(tr("esc Fermer", "esc Close"))
            }
            Spacer()
            Text(model.state.host.appName)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(Color(white: 0.45))
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 15)
    }
}

struct PaletteRowView: View {
    let row: PaletteRow
    let selected: Bool
    let correct: (HistoryItem) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 24)
                .foregroundStyle(IslandColor.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(IslandColor.secondary)
                }
            }
            Spacer(minLength: 0)
            if selected, case .history(let item) = row {
                Button(tr("Corriger", "Fix")) { correct(item) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IslandColor.secondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: subtitle == nil ? 38 : 48)
        .background(selected ? IslandColor.selected : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
        case .history(let item): item.text.replacingOccurrences(of: "\n", with: " ")
        }
    }

    private var subtitle: String? {
        guard case .history(let item) = row else { return nil }
        let when = item.date.formatted(.relative(presentation: .named))
        return [when, item.appName].compactMap { $0 }.joined(separator: " · ")
    }
}
