import Foundation

/// Traduzioni: file JSON in lang/ (copiati in Resources/lang dal build). La lingua è sempre quella del Mac.
enum Lang {
    static let current = Locale.preferredLanguages.first?.hasPrefix("it") == true ? "it" : "en"
    static let locale = Locale(identifier: current == "it" ? "it_IT" : "en_US")
    private static var cache: [String: [String: String]] = [:]

    private static func table(_ code: String) -> [String: String] {
        if let cached = cache[code] { return cached }
        let url = Bundle.main.url(forResource: code, withExtension: "json", subdirectory: "lang")
        let loaded = url.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] } ?? [:]
        cache[code] = loaded
        return loaded
    }

    /// Frase tradotta; {0}, {1}… sono sostituiti dagli argomenti. Se manca, torna l'inglese, poi la chiave.
    static func text(_ name: String, _ args: [String] = []) -> String {
        var out = table(current)[name] ?? table("en")[name] ?? name
        for (i, arg) in args.enumerated() { out = out.replacingOccurrences(of: "{\(i)}", with: arg) }
        return out
    }
}

func L(_ name: String, _ args: String...) -> String { Lang.text(name, args) }
