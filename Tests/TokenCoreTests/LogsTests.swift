import XCTest
@testable import TokenCore

final class LogsTests: XCTestCase {
    func assistant(_ id: String, _ input: Int, _ output: Int, write: Int = 0, read: Int = 0) -> String {
        #"{"type":"assistant","requestId":"\#(id)","timestamp":"2026-01-01T10:00:00.000Z","message":{"model":"m","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_creation_input_tokens":\#(write),"cache_read_input_tokens":\#(read)}}}"#
    }
    func user(_ extra: String, _ content: String) -> String {
        #"{"type":"user","timestamp":"2026-01-01T09:00:00.000Z",\#(extra)"message":{"content":\#(content)}}"#
    }

    func testDuplicatesCountOnceWithHighestValue() {
        let p = parseLog([assistant("r1", 10, 2), assistant("r1", 10, 20), "{rotto", "",
                          #"{"type":"assistant","message":{}}"#].joined(separator: "\n"),
                         session: "s", isAgent: false)
        XCTAssertEqual(dedup(p.calls).count, 1)
        XCTAssertEqual(dedup(p.calls)[0].weight, 110)
    }

    func testCacheWeights() {
        let p = parseLog(assistant("r2", 0, 0, write: 100, read: 1000), session: "s", isAgent: false)
        XCTAssertEqual(p.calls[0].weight, 225)
    }

    func testOnlyHumanMessagesArePrompts() {
        let text = [
            user(#""origin":{"kind":"human"},"#, #""ciao""#),
            user(#""isMeta":true,"#, #""meta""#),
            user(#""isSidechain":true,"#, #""agente""#),
            user(#""isCompactSummary":true,"#, #""riassunto""#),
            user("", #"[{"type":"tool_result","content":"x"}]"#),
            user("", #""<tag>x</tag>""#),
            user(#""origin":{"kind":"task-notification"},"#, #""avviso""#),
        ].joined(separator: "\n")
        XCTAssertEqual(parseLog(text, session: "s", isAgent: false).prompts.map(\.text), ["ciao"])
        let img = user(#""origin":{"kind":"human"},"#, #"[{"type":"image"}]"#)
        XCTAssertEqual(parseLog(img, session: "s", isAgent: false).prompts.map(\.text), ["(immagine)"])
    }

    func testStoreReadsAgentFilesAndDedupsAcrossFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let agents = root.appendingPathComponent("p/sess/subagents")
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try assistant("r1", 1, 1).write(to: root.appendingPathComponent("p/sess.jsonl"), atomically: true, encoding: .utf8)
        try [assistant("r1", 1, 1), assistant("r9", 1, 1)].joined(separator: "\n")
            .write(to: agents.appendingPathComponent("agent-a.jsonl"), atomically: true, encoding: .utf8)
        let loaded = LogStore(root: root).load(since: .distantPast)
        XCTAssertEqual(loaded.calls.count, 2)
        XCTAssertEqual(Set(loaded.calls.map(\.session)), ["sess"])
        XCTAssertTrue(loaded.calls.first { $0.call.id == "r9" }!.call.isAgent)
    }

    /// Righe aggiunte dopo la prima lettura: contate una volta sola.
    func testStoreReadsOnlyNewLines() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("s.jsonl")
        func line(_ id: String) -> String {
            #"{"type":"assistant","requestId":"\#(id)","timestamp":"2026-12-01T10:00:00.000Z","message":{"model":"m","usage":{"output_tokens":1}}}"#
        }
        try Data((line("a") + "\n" + line("b").prefix(20)).utf8).write(to: url)
        let store = LogStore(root: root)
        XCTAssertEqual(store.load(since: .distantPast).calls.map(\.call.id), ["a"])
        try Data((line("a") + "\n" + line("b") + "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: url.path)
        XCTAssertEqual(store.load(since: .distantPast).calls.map(\.call.id).sorted(), ["a", "b"])
    }
}
