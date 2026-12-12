import Foundation
import Testing
@testable import MurmureKit

@Test func comparesVersionsByNumber() {
    #expect(AppUpdater.isNewer("0.2.0", than: "0.1.1"))
    #expect(AppUpdater.isNewer("0.10.0", than: "0.9.2"))
    #expect(AppUpdater.isNewer("1.0", than: "0.9.9"))
    #expect(!AppUpdater.isNewer("0.1.1", than: "0.1.1"))
    #expect(!AppUpdater.isNewer("0.1", than: "0.1.0"))
    #expect(!AppUpdater.isNewer("0.1.0", than: "0.1.1"))
}

@Test func readsTheLatestReleaseFromGitHub() {
    let json = """
        {"tag_name": "v0.2.0", "body": "Langue de sortie.\\n", "html_url": "https://github.com/fil-dum/murmure/releases/tag/v0.2.0",
         "assets": [{"name": "autre.txt", "browser_download_url": "https://example.com/autre.txt"},
                    {"name": "Murmure.zip", "browser_download_url": "https://github.com/fil-dum/murmure/releases/download/v0.2.0/Murmure.zip"}]}
        """
    let release = AppUpdater.parse(Data(json.utf8))
    #expect(release?.version == "0.2.0")
    #expect(release?.notes == "Langue de sortie.")
    #expect(release?.archiveURL.lastPathComponent == "Murmure.zip")
}

@Test func aReleaseWithoutTheArchiveIsIgnored() {
    let json = """
        {"tag_name": "v0.2.0", "body": null, "html_url": "https://github.com/fil-dum/murmure/releases/tag/v0.2.0", "assets": []}
        """
    #expect(AppUpdater.parse(Data(json.utf8)) == nil)
    #expect(AppUpdater.parse(Data("pas du json".utf8)) == nil)
}

@Test func refusesToUpdateATranslocatedApp() async {
    let release = AppRelease(
        version: "9.0.0", notes: "", archiveURL: URL(string: "https://example.com/Murmure.zip")!,
        pageURL: URL(string: "https://example.com")!)
    let app = URL(fileURLWithPath: "/private/var/folders/xx/T/AppTranslocation/ABCD/d/Murmure.app")
    await #expect(throws: UpdateError.self) {
        try await AppUpdater.install(release, over: app)
    }
}
