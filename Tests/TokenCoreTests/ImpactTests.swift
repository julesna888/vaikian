import XCTest
@testable import TokenCore

final class ImpactTests: XCTestCase {
    func testSumsEachSessionWithWhatItStarted() {
        let ps = """
          100     1   4.0  1000 /Applications/Claude.app/Contents/MacOS/Claude
          200   100   0.0    10 /Applications/Claude.app/Contents/Helpers/disclaimer --pgroup -- /x/Application Support/claude --verbose
          300   200  20.0  2000 /x/Application Support/claude.app/Contents/MacOS/claude --verbose
          301   300  40.0  3000 node /y/bundle.js
          302   301  10.0   500 /venv/_bundled/claude --output-format json
          400     1   8.0  4000 node /usr/local/bin/gemini
          500     1  50.0  9000 /usr/local/bin/claude -p /usage --output-format json
          600     1   1.0   100 /n/claude.exe --chrome-native-host
        """
        let loads = parseProcesses(ps, cores: 10)
        XCTAssertEqual(loads.map(\.id), [300, 400])
        XCTAssertEqual(loads[0].tool, "claude")
        XCTAssertEqual(loads[0].cpu, 7, accuracy: 0.001)
        XCTAssertEqual(loads[0].memory, 5500 * 1024)
        XCTAssertEqual(loads[0].processes, 3)
        XCTAssertEqual(loads[1].tool, "gemini")
    }
}
