import AppKit
import Testing
@testable import MurmureKit

/// On a clipboard of its own, so the tests never touch the user's.
@MainActor
@Suite struct ClipboardLoanTests {
    private let pasteboard = NSPasteboard.withUniqueName()

    private func fill(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private var contents: String? { pasteboard.string(forType: .string) }

    private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    @Test func slowAppStillGetsTheText() async throws {
        fill("before")
        let loan = ClipboardLoan(pasteboard: pasteboard, grace: 0.1, timeout: 10)
        loan.lend("dictated")
        try await wait(0.8)
        #expect(contents == "dictated")
        try await wait(0.4)
        #expect(contents == "before")
    }

    @Test func comesBackEvenWhenNobodyReads() async throws {
        fill("before")
        let loan = ClipboardLoan(pasteboard: pasteboard, grace: 0.1, timeout: 0.2)
        loan.lend("dictated")
        try await wait(0.6)
        #expect(contents == "before")
    }

    @Test func aNewCopyIsNotOverwritten() async throws {
        fill("before")
        let loan = ClipboardLoan(pasteboard: pasteboard, grace: 0.1, timeout: 0.2)
        loan.lend("dictated")
        fill("copied since")
        try await wait(0.6)
        #expect(contents == "copied since")
    }

    @Test func twoPastesInARowGiveBackTheOriginal() async throws {
        fill("before")
        let loan = ClipboardLoan(pasteboard: pasteboard, grace: 0.1, timeout: 10)
        loan.lend("first")
        loan.lend("second")
        #expect(contents == "second")
        try await wait(0.5)
        #expect(contents == "before")
    }

    @Test func emptyClipboardEndsEmpty() async throws {
        pasteboard.clearContents()
        let loan = ClipboardLoan(pasteboard: pasteboard, grace: 0.1, timeout: 0.2)
        loan.lend("dictated")
        try await wait(0.6)
        #expect(contents == nil)
    }
}
