import XCTest
@testable import DeepSeekCode

final class PhoneConnectionServiceTests: XCTestCase {

    func testGatewayDownDetection() {
        let output = """
        [openclaw] Failed to start CLI: Error: gateway closed (1006 abnormal closure)
        Gateway target: ws://127.0.0.1:18789
        """
        XCTAssertTrue(OpenClawOutputParser.isGatewayDown(output))
    }

    func testNodesStatusSummaryFindsConnectedNode() {
        let output = """
        Nodes
        android-pixel  paired · connected
        """
        XCTAssertEqual(
            OpenClawOutputParser.nodesStatusSummary(output),
            "android-pixel  paired · connected"
        )
    }

    func testPendingDeviceSummary() {
        let output = """
        Pending
        req_123  android-phone  pending approval
        """
        XCTAssertEqual(
            OpenClawOutputParser.pendingDeviceSummary(output),
            "req_123  android-phone  pending approval"
        )
    }

    func testParseAdbDevices() {
        let output = """
        List of devices attached
        emulator-5554\tdevice
        deadbeef\tunauthorized

        """
        XCTAssertEqual(OpenClawOutputParser.parseAdbDevices(output), ["emulator-5554\tdevice"])
    }

    func testDashboardURLParsing() {
        let output = """
        Dashboard URL: http://127.0.0.1:18789/#token=abc
        """
        XCTAssertEqual(
            OpenClawOutputParser.dashboardURL(output),
            "http://127.0.0.1:18789/#token=abc"
        )
    }

    func testFirstUsefulLineSkipsUsage() {
        let output = """
        Usage: openclaw devices [options] [command]
        [openclaw] Failed to start CLI: gateway closed
        """
        XCTAssertEqual(
            OpenClawOutputParser.firstUsefulLine(output),
            "[openclaw] Failed to start CLI: gateway closed"
        )
    }
}
