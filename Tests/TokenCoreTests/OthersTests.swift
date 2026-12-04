import XCTest
@testable import TokenCore

final class OthersTests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }
    private func check(_ p: Parsed, input: Int, output: Int, read: Int, prompt: String, line: UInt = #line) {
        XCTAssertEqual(p.calls.count, 1, line: line)
        XCTAssertEqual(p.calls.first?.call.input, input, line: line)
        XCTAssertEqual(p.calls.first?.call.output, output, line: line)
        XCTAssertEqual(p.calls.first?.call.cacheRead, read, line: line)
        XCTAssertEqual(p.prompts.map(\.text), [prompt], line: line)
    }

    func testGemini() {
        check(parseGemini(data(#"{"sessionId":"s","messages":[{"type":"user","timestamp":"2026-12-01T10:00:00Z","content":"ciao"},{"id":"1","type":"gemini","timestamp":"2026-12-01T10:00:01Z","model":"g","tokens":{"input":100,"output":10,"cached":40,"thoughts":5}}]}"#), file: "f"),
              input: 60, output: 15, read: 40, prompt: "ciao")
    }

    func testQwen() {
        let text = #"{"type":"user","timestamp":"2026-12-01T10:00:00.000Z","sessionId":"s","message":{"parts":[{"text":"ciao"}]}}"# + "\n"
            + #"{"type":"assistant","uuid":"u","timestamp":"2026-12-01T10:00:01.000Z","sessionId":"s","usageMetadata":{"promptTokenCount":100,"candidatesTokenCount":10,"thoughtsTokenCount":5,"cachedContentTokenCount":40}}"#
        check(parseQwen(data(text), file: "f"), input: 60, output: 15, read: 40, prompt: "ciao")
    }

    func testAmp() {
        check(parseAmp(data(#"{"id":"t","created":1764583200000,"messages":[{"role":"user","content":[{"type":"text","text":"ciao"}]},{"role":"assistant","usage":{"inputTokens":60,"outputTokens":15,"cacheReadInputTokens":40,"timestamp":"2026-12-01T10:00:01Z"}}]}"#), file: "f"),
              input: 60, output: 15, read: 40, prompt: "ciao")
    }

    func testCopilot() {
        let usage = #""inputTokens":100,"outputTokens":15,"cacheReadTokens":40"#
        let text = #"{"type":"user.message","timestamp":"2026-12-01T10:00:00Z","data":{"content":"ciao"}}"# + "\n"
            + #"{"type":"session.usage_record","timestamp":"2026-12-01T10:00:01Z","data":{"usage":{\#(usage)}}}"# + "\n"
            + #"{"type":"session.shutdown","timestamp":"2026-12-01T10:00:02Z","data":{"modelMetrics":{"m":{"usage":{\#(usage)}}}}}"#
        check(parseCopilot(data(text), file: "f"), input: 60, output: 15, read: 40, prompt: "ciao")
    }

    func testOpenCode() {
        let p = parseOpenCodeMessage(data(#"{"id":"m","sessionID":"s","role":"assistant","time":{"created":1764583200000},"tokens":{"input":60,"output":10,"reasoning":5,"cache":{"read":40,"write":0}}}"#), file: "f")
        XCTAssertEqual(p.calls.first?.call.output, 15)
        XCTAssertEqual(p.calls.first?.call.source, "opencode")
    }

    func testAntigravity() {
        let l = parseAntigravityUsage(data(#"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"buckets":[{"bucket_id":"a-5h","remaining_fraction":0.75},{"bucket_id":"b-5h","remaining_fraction":0.4},{"bucket_id":"a-weekly","window":"weekly","remaining_fraction":0.9}]}]}}}"#))
        XCTAssertEqual(l?.session?.percent, 60)
        XCTAssertEqual(l?.week?.percent, 10)
    }
}
