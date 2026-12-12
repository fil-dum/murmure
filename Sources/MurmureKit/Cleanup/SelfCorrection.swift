import Foundation

/// Repère les marques par lesquelles on se reprend en dictant (« non, je veux dire »,
/// « je me suis trompé », « scratch that »…). Une dictée qui en contient peut légitimement
/// raccourcir beaucoup au nettoyage: le garde-fou de longueur s'assouplit pour elle.
public enum SelfCorrection {
    private static let cues = [
        #"je (?:veux|voulais) dire"#,
        #"en fait,? non"#,
        #"non,? (?:attends?|pardon|non|en fait|c'est pas ça)"#,
        #"je me suis tromp[ée]e?"#, #"je me trompe"#, #"je me reprends"#, #"je recommence"#,
        #"je corrige"#, #"correction"#, #"oups"#, #"pardon"#, #"attends?"#,
        #"i mean"#, #"scratch that"#, #"actually,? no"#, #"wait,? no"#, #"sorry"#, #"oops"#,
    ]

    private static let pattern = "(?i)(?<![\\p{L}])(?:" + cues.joined(separator: "|") + ")(?![\\p{L}])"

    public static func hasCue(_ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
