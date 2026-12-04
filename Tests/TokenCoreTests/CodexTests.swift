import XCTest
@testable import TokenCore

final class CodexTests: XCTestCase {
    func testCodexCallsAndLimits() throws {
        let count = #"{"timestamp":"2026-12-01T10:00:01.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":130},"last_token_usage":{"input_tokens":100,"cached_input_tokens":40,"output_tokens":30}},"rate_limits":{"primary":{"used_percent":11.0,"window_minutes":300,"resets_at":2000000000},"secondary":{"used_percent":40.0,"window_minutes":10080,"resets_at":1000}}}}"#
        let text = [
            #"{"timestamp":"2026-12-01T09:59:00.000Z","type":"turn_context","payload":{"model":"gpt-x"}}"#,
            #"{"timestamp":"2026-12-01T10:00:00.000Z","type":"event_msg","payload":{"type":"user_message","message":"ciao"}}"#,
            count, count,
        ].joined(separator: "\n")
        var model = ""
        let parsed = parseCodex(Data(text.utf8), session: "s", model: &model)
        let calls = dedup(parsed.calls)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].input, 60)
        XCTAssertEqual(calls[0].cacheRead, 40)
        XCTAssertEqual(calls[0].model, "gpt-x")
        XCTAssertEqual(parsed.prompts.map(\.text), ["ciao"])
        let limits = try XCTUnwrap(parsed.reading?.limits(now: Date(timeIntervalSince1970: 1_800_000_000)))
        XCTAssertEqual(limits.session?.percent, 11)
        XCTAssertEqual(limits.week?.percent, 0) // reset già passato
    }
}
