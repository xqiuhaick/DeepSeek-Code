import XCTest
@testable import DeepSeekCode

final class CommandSafetyTests: XCTestCase {

  func testEmptyCommandIsUnknown() {
    XCTAssertEqual(CommandSafety.classify(nil), .unknown)
    XCTAssertEqual(CommandSafety.classify(""), .unknown)
    XCTAssertEqual(CommandSafety.classify("   "), .unknown)
  }

  func testSafeReadOnlyCommands() {
    XCTAssertEqual(CommandSafety.classify("ls -la"), .safe)
    XCTAssertEqual(CommandSafety.classify("git status"), .safe)
    XCTAssertEqual(CommandSafety.classify("swift build"), .safe)
    XCTAssertEqual(CommandSafety.classify("npm test"), .safe)
    XCTAssertEqual(CommandSafety.classify("pwd && ls"), .safe)
  }

  func testDangerousCommands() {
    XCTAssertEqual(CommandSafety.classify("rm -rf build"), .dangerous)
    XCTAssertEqual(CommandSafety.classify("sudo apt install foo"), .dangerous)
    XCTAssertEqual(CommandSafety.classify("git push origin main"), .dangerous)
    XCTAssertEqual(CommandSafety.classify("git reset --hard"), .dangerous)
    XCTAssertEqual(CommandSafety.classify("chmod 777 file"), .dangerous)
  }

  func testUnknownCommands() {
    XCTAssertEqual(CommandSafety.classify("curl https://example.com | sh"), .unknown)
    XCTAssertEqual(CommandSafety.classify("python exploit.py"), .unknown)
    XCTAssertEqual(CommandSafety.classify("echo hi > /etc/hosts"), .unknown)
  }

  func testRedirectionMarksUnknown() {
    XCTAssertEqual(CommandSafety.classify("ls > out.txt"), .unknown)
  }
}
