import XCTest
@testable import DeepSeekCode

final class OpenClawServiceTests: XCTestCase {

    func testParseAgentJSONPayloads() {
        let json = """
        {"payloads":[{"text":"Done. Opened Safari.","mediaUrl":null}],"meta":{"durationMs":4200,"transport":"gateway"}}
        """
        let parsed = OpenClawAgentResponseParser.parse(json)
        XCTAssertEqual(parsed?.text, "Done. Opened Safari.")
        XCTAssertEqual(parsed?.durationMs, 4200)
        XCTAssertEqual(parsed?.transport, "gateway")
    }

    func testParseAgentJSONWithDiagnosticsPrefix() {
        let output = """
        Gateway agent failed; falling back to embedded
        {"payloads":[{"text":"OK"}],"meta":{"durationMs":100}}
        """
        let parsed = OpenClawAgentResponseParser.parse(output)
        XCTAssertEqual(parsed?.text, "OK")
    }

    func testGatewayDownDetection() {
        let output = "[openclaw] Failed to start CLI: Error: gateway closed (1006 abnormal closure)"
        XCTAssertTrue(OpenClawOutputParser.isGatewayDown(output))
    }
}
