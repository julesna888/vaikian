import XCTest
@testable import TokenCore

final class ChatsTests: XCTestCase {
    func testFindsTitleAndFolderNotQuotedText() {
        var chat = Chat()
        updateChat(&chat, from: Data(#"""
        {"type":"user","cwd":"/Users/x/progetti/negozio","message":{"content":"scrivi \"customTitle\":\"falso\""}}
        {"type":"custom-title","customTitle":"Vecchio"}
        {"type":"custom-title","customTitle":"Sito del \"negozio\""}
        """#.utf8))
        XCTAssertEqual(chat, Chat(title: "Sito del \"negozio\"", folder: "negozio"))
    }

    func testLongChatTipSaysWhichChat() {
        let call = Call(id: "a", time: Date(), model: "m", isAgent: false, input: 1, output: 1, cacheWrite: 0, cacheRead: 200_000)
        let request = Request(text: "continua pure", time: call.time, weight: 1, calls: [call], session: "s1")
        let tip = tips([request], chats: ["s1": Chat(title: "Sito negozio", folder: "negozio")])[0]
        XCTAssertEqual(tip.arg, "Sito negozio")
        XCTAssertEqual(tip.folder, "negozio")
        XCTAssertEqual(tip.last, "continua pure")
    }
}
