import XCTest
@testable import TokenCore

final class LimitsTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-01T18:00:00Z")!

    func testRealText() {
        let l = parseUsage("""
        You are currently using your subscription

        Current session: 20% used · resets Dec 1 at 11:49pm (Europe/Rome)
        Current week (all models): 3% used · resets Dec 3 at 6pm (Europe/Rome)
        Current week (Fable): 41% used · resets Dec 3 at 5:59pm (Europe/Rome)
        """, now: now)
        XCTAssertEqual(l.session?.percent, 20)
        XCTAssertEqual(l.week?.percent, 3)
        XCTAssertEqual(l.session?.resetDate, ISO8601DateFormatter().date(from: "2026-12-01T22:49:00Z"))
        XCTAssertEqual(l.week?.resetDate, ISO8601DateFormatter().date(from: "2026-12-03T17:00:00Z"))
    }

    func testNewYearAndMissingRows() {
        let new = parseUsage("Current session: 12% used · 2h 19m of 5h · resets Dec 1 at 11:49pm (Europe/Rome)", now: now)
        XCTAssertEqual(new.session?.percent, 12)
        let l = parseUsage("Current week (all models): 3% used · resets Jan 2 at 6pm (Europe/Rome)", now: now)
        // senza finestra aperta Claude non manda la riga delle 5 ore: è a zero, non sconosciuta
        XCTAssertEqual(l.session?.percent, 0)
        XCTAssertEqual(l.session?.reset, "—")
        XCTAssertNil(l.session?.resetDate)
        XCTAssertNil(parseUsage("Current session: formato nuovo\nCurrent week (all models): 3% used · resets Jan 2 at 6pm (Europe/Rome)", now: now).session)
        XCTAssertEqual(l.week?.resetDate, ISO8601DateFormatter().date(from: "2027-01-02T17:00:00Z"))
        let none = parseUsage("boh", now: now)
        XCTAssertNil(none.session)
        XCTAssertNil(none.week)
    }

    func testEta() {
        func at(_ m: Double) -> Date { now.addingTimeInterval(m * 60) }
        let up = [(at(0), 20), (at(10), 30)]
        XCTAssertEqual(eta(up, resetDate: nil), at(80))
        XCTAssertNil(eta(up, resetDate: at(60)))
        XCTAssertNil(eta([(at(0), 20)], resetDate: nil))
        XCTAssertNil(eta([(at(0), 20), (at(4), 30)], resetDate: nil))
        XCTAssertNil(eta([(at(0), 20), (at(10), 20)], resetDate: nil))
        XCTAssertNil(eta([(at(0), 50), (at(10), 5)], resetDate: nil))
    }

    func testForecast() {
        func at(_ m: Double) -> Date { now.addingTimeInterval(m * 60) }
        XCTAssertEqual(forecast([(at(0), 20)], resetDate: nil), .measuring)
        XCTAssertEqual(forecast([(at(0), 20), (at(4), 25)], resetDate: nil), .measuring)
        XCTAssertEqual(forecast([(at(0), 20), (at(10), 30)], resetDate: nil), .endsAt(at(80)))
        XCTAssertEqual(forecast([(at(0), 20), (at(10), 30)], resetDate: at(60)), .safe)
        XCTAssertEqual(forecast([(at(0), 20), (at(10), 20)], resetDate: nil), .safe)
        XCTAssertEqual(forecast([(at(0), 50), (at(10), 5)], resetDate: nil), .measuring)
    }

    func testCommandFailureAndTimeout() {
        XCTAssertNil(runCommand("/usr/bin/false", [], environment: [:], timeout: 5))
        XCTAssertNil(runCommand("/non/esiste", [], environment: [:], timeout: 5))
        let start = Date()
        XCTAssertNil(runCommand("/bin/sleep", ["10"], environment: [:], timeout: 1))
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }
}
