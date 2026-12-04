import Foundation

/// Come riconoscere una chat: il titolo che vedi nell'app e la cartella del progetto.
public struct Chat: Equatable {
    public var title: String?
    public var folder: String?
    public init(title: String? = nil, folder: String? = nil) { self.title = title; self.folder = folder }
}

/// Cerca titolo e cartella direttamente nei byte: leggere ogni riga come JSON costerebbe troppo.
/// Nei testi delle chat le virgolette sono precedute da "\", quindi si trovano solo le voci vere.
func updateChat(_ chat: inout Chat, from data: Data) {
    func value(_ key: String, last: Bool) -> String? {
        let marker = Data("\"\(key)\":\"".utf8)
        guard let found = data.range(of: marker, options: last ? .backwards : []) else { return nil }
        var end = found.upperBound
        while end < data.endIndex, data[end] != UInt8(ascii: "\"") { end += data[end] == UInt8(ascii: "\\") ? 2 : 1 }
        guard end < data.endIndex else { return nil }
        let quoted = Data("\"".utf8) + data[found.upperBound..<end] + Data("\"".utf8)
        return (try? JSONSerialization.jsonObject(with: quoted, options: .fragmentsAllowed)) as? String
    }
    // vale la cartella più recente: una chat si può spostare
    if let path = value("cwd", last: true) { chat.folder = (path as NSString).lastPathComponent }
    // il titolo scelto (custom) vale più di quello automatico; se cambia, vale l'ultimo
    if let title = value("customTitle", last: true) ?? (chat.title == nil ? value("aiTitle", last: true) : nil) { chat.title = title }
}
