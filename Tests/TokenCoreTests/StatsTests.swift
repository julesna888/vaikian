import XCTest
@testable import TokenCore

final class StatsTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000_000)
    func call(_ minutesAgo: Double, _ input: Int, read: Int = 0, agent: Bool = false, model: String = "sonnet") -> Call {
        Call(id: UUID().uuidString, time: now.addingTimeInterval(-minutesAgo * 60), model: model, isAgent: agent,
             input: input, output: 0, cacheWrite: 0, cacheRead: read)
    }
    func request(_ weight: Double, _ calls: [Call]) -> Request {
        Request(text: "t", time: now, weight: weight, calls: calls)
    }

    func testPace() {
        XCTAssertNil(pace([], now: now))
        XCTAssertNil(pace([call(5, 100)], now: now))
        XCTAssertEqual(pace([call(100, 100), call(5, 200)], now: now), 2.0)
        XCTAssertEqual(pace([call(100, 100)], now: now), 0)
        XCTAssertNil(pace([call(15 * 24 * 60, 100), call(5, 200)], now: now))
    }

    func testHourlyOldestFirst() {
        XCTAssertEqual(hourly([call(5, 1), call(65, 2), call(600, 9)], now: now, hours: 3), [0, 2, 1])
    }

    func testRequestsAssignedPerSessionAndSorted() {
        let prompts = [Prompt(time: now.addingTimeInterval(-600), session: "a", text: "primo"),
                       Prompt(time: now.addingTimeInterval(-300), session: "a", text: "secondo"),
                       Prompt(time: now.addingTimeInterval(-60), session: "b", text: "altro")]
        let calls = [(session: "a", call: call(8, 10)), (session: "a", call: call(4, 20)),
                     (session: "a", call: call(0.5, 30)), (session: "b", call: call(0.5, 5)),
                     (session: "c", call: call(1, 999))]
        let result = requests(calls: calls, prompts: prompts)
        XCTAssertEqual(result.map(\.text), ["secondo", "primo", "altro"])
        XCTAssertEqual(result.map(\.weight), [50, 10, 5])
    }

    func testCleanPrompt() {
        XCTAssertEqual(cleanPrompt(#"@"/Users/x/Downloads/WhatsApp Chat.zip" controlla questo"#), "controlla questo")
        XCTAssertEqual(cleanPrompt(#"@"/a/b.png""#), "")
        XCTAssertEqual(cleanPrompt("[Image #1] guarda"), "guarda")
        XCTAssertEqual(cleanPrompt("a\n\n  b\tc"), "a b c")
        XCTAssertEqual(cleanPrompt("uno due tre quattro cinque sei sette", limit: 20), "uno due tre quattro…")
        XCTAssertEqual(cleanPrompt("supercalifragilistichespiralidoso", limit: 10), "supercalif…")
    }

    func testTips() {
        let small = request(10, [call(1, 10), call(1, 0), call(1, 0)])
        let even = Array(repeating: small, count: 6)
        XCTAssertEqual(tips(even), [Tip("tip.ok")])
        XCTAssertEqual(tips([]), [Tip("tip.ok")])
        func with(_ c: Call) -> [Request] { even + [request(1, [c, c, c])] }
        let long = tips(with(call(1, 0, read: 150_001)))
        XCTAssertEqual(long.map(\.key), ["tip.long"])
        XCTAssertEqual(long.first?.arg, "t") // senza titolo si usa la richiesta
        XCTAssertEqual(tips(with(call(1, 100, agent: true))), [Tip("tip.agents")])
        XCTAssertEqual(tips(even + [request(1, [call(1, 1, model: "claude-opus")])]),
                       [Tip("tip.lighter")])
        XCTAssertEqual(tips([small, request(90, small.calls)]), [Tip("tip.split")])
    }

    /// Le due lingue devono avere le stesse frasi.
    func testLanguageFilesMatch() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func keys(_ code: String) throws -> Set<String> {
            let data = try Data(contentsOf: root.appendingPathComponent("lang/\(code).json"))
            return Set((try JSONSerialization.jsonObject(with: data) as! [String: String]).keys)
        }
        XCTAssertEqual(try keys("it"), try keys("en"))
    }
}
