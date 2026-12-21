import Foundation
import MurmureKit

// murmure-bench: compare les moteurs de transcription sur un dossier d'enregistrements.
//
//   murmure-bench <dossier> [--engines parakeet-v3,whisper-turbo,apple] [--out rapport.md]
//
// Chaque fichier audio (wav, m4a, mp3) peut avoir une référence: un .txt du même nom.
// Sans référence, le rapport montre les transcriptions côte à côte et les délais.

struct Sample {
    let name: String
    let samples: [Float]
    let reference: String?
    var seconds: Double { Double(samples.count) / AudioConstants.sampleRate }
}

struct EngineRun {
    let engine: EngineID
    var prepareSeconds: Double = 0
    var error: String?
    var outputs: [String] = []
    var latencies: [Double] = []
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func median(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
}

var arguments = Array(CommandLine.arguments.dropFirst())

// murmure-bench cleanup [style|translate|structure] [--output auto|french|english] "texte brut" ["autre texte"…]: mesure le
// nettoyage par IA, la traduction ou la mise en paragraphes et en listes.
// murmure-bench update <Murmure.app> [--install]: montre la dernière release et dit si elle
// remplacerait cette app (signature, version). Avec --install, la remplace vraiment. Marche aussi pour canif.
if arguments.first == "update" {
    arguments.removeFirst()
    guard let path = arguments.first else { fail("Usage: murmure-bench update <Murmure.app> [--install]") }
    let app = URL(fileURLWithPath: path)
    do {
        // --archive <zip> --version <x.y.z>: essaie une archive du disque au lieu de la release.
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        let name = app.deletingPathExtension().lastPathComponent
        let updater = AppUpdater(appName: name, repository: "fil-dum/\(name.lowercased())", archiveName: "\(name).zip")
        let release = if let archive = value("--archive"), let version = value("--version") {
            AppRelease(version: version, notes: "", archiveURL: URL(fileURLWithPath: archive), pageURL: app)
        } else {
            try await updater.latest()
        }
        let current = AppUpdater.version(of: app) ?? "?"
        print("Installée: \(current). Dernière release: \(release.version) (\(release.archiveURL.lastPathComponent)).")
        print("Plus récente: \(AppUpdater.isNewer(release.version, than: current) ? "oui" : "non")")
        if arguments.contains("--install") {
            try await updater.install(release, over: app)
            print("Remplacée. Version sur le disque: \(AppUpdater.version(of: app) ?? "?")")
        }
    } catch {
        fail("Mise à jour: \(error.localizedDescription)")
    }
    exit(0)
}

if arguments.first == "cleanup" {
    arguments.removeFirst()
    var task = LLMCleaner.Task.clean(.standard)
    // « structure »: mise en paragraphes et en listes d'un texte déjà nettoyé.
    var structures = false
    if let first = arguments.first {
        if first == "translate" {
            task = .translate(to: "anglais")
            arguments.removeFirst()
        } else if first == "structure" {
            structures = true
            arguments.removeFirst()
        } else if let style = CleanupStyle(rawValue: first) {
            task = .clean(style)
            arguments.removeFirst()
        }
    }
    // --output auto|french|english: langue de sortie (défaut: auto).
    var output = OutputLanguage.auto
    if arguments.first == "--output" {
        arguments.removeFirst()
        guard let value = arguments.first.flatMap(OutputLanguage.init) else { fail("Langue de sortie: auto, french ou english") }
        output = value
        arguments.removeFirst()
    }
    guard LLMCleaner.isAvailable else {
        fail("Modèle de langage indisponible: \(LLMCleaner.unavailableReason ?? "raison inconnue")")
    }
    let cleaner = LLMCleaner()
    let rules = RuleCleaner()
    let clock = ContinuousClock()
    var start = clock.now
    if structures {
        await cleaner.prewarmStructure()
    } else {
        await cleaner.prewarm(task)
        _ = await cleaner.run(task, on: "Bonjour, ceci est un test.")
    }
    print(String(format: "Réchauffement: %.0f ms", (clock.now - start).seconds * 1000))
    for text in arguments {
        let ruled = rules.clean(text)
        start = clock.now
        let cleaned: String
        if structures {
            cleaned = await cleaner.structure(ruled)
        } else if case .clean(let style) = task {
            cleaned = await DictationCleanup(rules: rules, cleaner: cleaner, style: style, output: output)(text)
        } else {
            cleaned = await cleaner.run(task, on: ruled)
        }
        let elapsed = (clock.now - start).seconds
        let words = text.split(separator: " ").count
        print(String(format: "\n%d mots en %.0f ms%@", words, elapsed * 1000, cleaned == ruled ? " (inchangé ou rejeté)" : ""))
        print("  brut:    \(text)")
        print("  nettoyé: \(cleaned)")
    }
    exit(0)
}

guard let folder = arguments.first, !folder.hasPrefix("--") else {
    fail("Usage: murmure-bench <dossier> [--engines a,b] [--out rapport.md]\nMoteurs: \(EngineID.allCases.map(\.rawValue).joined(separator: ", "))")
}
arguments.removeFirst()

var engines = EngineID.allCases
var outPath: String?
while !arguments.isEmpty {
    let flag = arguments.removeFirst()
    guard !arguments.isEmpty else { fail("Valeur manquante pour \(flag)") }
    let value = arguments.removeFirst()
    switch flag {
    case "--engines":
        engines = value.split(separator: ",").map { name in
            guard let engine = EngineID(rawValue: String(name)) else { fail("Moteur inconnu: \(name)") }
            return engine
        }
    case "--out":
        outPath = value
    default:
        fail("Option inconnue: \(flag)")
    }
}

let folderURL = URL(fileURLWithPath: folder)
let audioExtensions: Set<String> = ["wav", "m4a", "mp3", "aiff", "caf", "flac"]
let files = ((try? FileManager.default.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil)) ?? [])
    .filter { audioExtensions.contains($0.pathExtension.lowercased()) }
    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
guard !files.isEmpty else { fail("Aucun fichier audio dans \(folder)") }

var samples: [Sample] = []
for file in files {
    do {
        let reference = try? String(contentsOf: file.deletingPathExtension().appendingPathExtension("txt"), encoding: .utf8)
        samples.append(Sample(
            name: file.deletingPathExtension().lastPathComponent,
            samples: try AudioFileLoader.load(file),
            reference: reference?.trimmingCharacters(in: .whitespacesAndNewlines)))
    } catch {
        fail("Lecture impossible: \(file.lastPathComponent): \(error.localizedDescription)")
    }
}
print("\(samples.count) enregistrement(s), \(engines.count) moteur(s)")

var runs: [EngineRun] = []
for engine in engines {
    var run = EngineRun(engine: engine)
    let transcriber = engine.make()
    print("\n[\(engine.title)] chargement…")
    let clock = ContinuousClock()
    do {
        let start = clock.now
        try await transcriber.prepare()
        run.prepareSeconds = (clock.now - start).seconds
        print("[\(engine.title)] prêt en \(String(format: "%.1f", run.prepareSeconds)) s")
        for sample in samples {
            let start = clock.now
            let text = try await transcriber.transcribe(sample.samples)
            let elapsed = (clock.now - start).seconds
            run.outputs.append(text)
            run.latencies.append(elapsed)
            print(String(format: "  %@ (%.1f s d'audio) en %.0f ms: %@", sample.name, sample.seconds, elapsed * 1000, text))
        }
    } catch {
        run.error = error.localizedDescription
        print("[\(engine.title)] ÉCHEC: \(error.localizedDescription)")
    }
    runs.append(run)
}

// Rapport Markdown
var report = "# Banc d'essai Murmure\n\n"
report += "\(samples.count) enregistrements, \(String(format: "%.0f", samples.reduce(0) { $0 + $1.seconds })) s d'audio au total.\n\n"
let hasReferences = samples.contains { $0.reference != nil }
report += "| Moteur | Chargement | Délai médian | Délai max |" + (hasReferences ? " Erreur de mots |" : "") + "\n"
report += "|---|---|---|---|" + (hasReferences ? "---|" : "") + "\n"
for run in runs {
    if let error = run.error {
        report += "| \(run.engine.title) | échec: \(error) | | |" + (hasReferences ? " |" : "") + "\n"
        continue
    }
    var line = String(
        format: "| %@ | %.1f s | %.0f ms | %.0f ms |",
        run.engine.title, run.prepareSeconds, median(run.latencies) * 1000, (run.latencies.max() ?? 0) * 1000)
    if hasReferences {
        let rates = zip(samples, run.outputs).compactMap { sample, output in
            sample.reference.map { WordErrorRate.compute(hypothesis: output, reference: $0) }
        }
        let mean = rates.isEmpty ? 0 : rates.reduce(0, +) / Double(rates.count)
        line += String(format: " %.1f %% |", mean * 100)
    }
    report += line + "\n"
}
report += "\n## Transcriptions\n"
for (index, sample) in samples.enumerated() {
    report += "\n### \(sample.name) (\(String(format: "%.1f", sample.seconds)) s)\n"
    if let reference = sample.reference { report += "- **Référence:** \(reference)\n" }
    for run in runs where run.error == nil && index < run.outputs.count {
        report += String(format: "- **%@** (%.0f ms): %@\n", run.engine.title, run.latencies[index] * 1000, run.outputs[index])
    }
}

if let outPath {
    try report.write(toFile: outPath, atomically: true, encoding: .utf8)
    print("\nRapport: \(outPath)")
} else {
    print("\n" + report)
}

extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
