import AppKit

/// Borrows the clipboard for a paste, then gives it back once the text has been read.
///
/// The target app reads the clipboard whenever it gets to the Cmd+V, which can take a while when
/// it is busy. The text is therefore only promised: macOS asks for it at the moment someone reads
/// it, and the previous contents return a little after that instead of after a fixed delay.
@MainActor
final class ClipboardLoan {
    /// Marker known to clipboard managers: short-lived contents, not worth keeping.
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let pasteboard: NSPasteboard
    /// Wait after the first read: that reader may be a clipboard manager rather than the target app.
    private let grace: TimeInterval
    /// Without any read (no text field was active), the previous contents still come back.
    private let timeout: TimeInterval

    private struct Pending {
        let changeCount: Int
        let saved: [NSPasteboardItem]
        let provider: Provider
    }
    private var pending: Pending?

    init(pasteboard: NSPasteboard, grace: TimeInterval = 1, timeout: TimeInterval = 10) {
        self.pasteboard = pasteboard
        self.grace = grace
        self.timeout = timeout
    }

    func lend(_ text: String) {
        // A second paste before the first one is settled: what must come back is still what was
        // there before the first, not the text of the first.
        let saved = if let pending, pending.changeCount == pasteboard.changeCount {
            pending.saved
        } else {
            snapshot()
        }

        let provider = Provider(text: text)
        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.string])
        item.setData(Data(), forType: Self.transientType)
        pasteboard.clearContents()
        pasteboard.writeObjects([item])

        let ours = pasteboard.changeCount
        pending = Pending(changeCount: ours, saved: saved, provider: provider)
        provider.onRead = { [weak self] in self?.giveBack(ours, after: self?.grace ?? 0) }
        giveBack(ours, after: timeout)
    }

    private func giveBack(_ ours: Int, after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard let pending, pending.changeCount == ours else { return }
            self.pending = nil
            // Something else was copied in the meantime: it stays.
            guard pasteboard.changeCount == ours else { return }
            pasteboard.clearContents()
            if !pending.saved.isEmpty { pasteboard.writeObjects(pending.saved) }
        }
    }

    private func snapshot() -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private final class Provider: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
        private let text: String
        @MainActor var onRead: (() -> Void)?

        init(text: String) { self.text = text }

        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                        provideDataForType type: NSPasteboard.PasteboardType) {
            item.setString(text, forType: type)
            DispatchQueue.main.async {
                self.onRead?()
                self.onRead = nil
            }
        }
    }
}
