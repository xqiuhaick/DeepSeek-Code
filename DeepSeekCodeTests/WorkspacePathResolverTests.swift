import XCTest
@testable import DeepSeekCode

final class WorkspacePathResolverTests: XCTestCase {

  private let workspace = "/tmp/deepseek-test-workspace"

  func testResolvesRelativePathInsideWorkspace() {
    let result = WorkspacePathResolver.resolve("src/App.swift", workspace: workspace, permission: .workspaceWrite)
    guard case .success(let path) = result else {
      return XCTFail("expected success")
    }
    XCTAssertTrue(path.hasSuffix("/src/App.swift"))
    XCTAssertTrue(path.contains("deepseek-test-workspace"))
  }

  func testBlocksPathEscapeViaSiblingPrefix() {
    let ws = "/Users/me/proj"
    let result = WorkspacePathResolver.resolve("../proj-secret/loot.txt", workspace: ws, permission: .workspaceWrite)
    guard case .failure(let toolResult) = result else {
      return XCTFail("expected blocked path")
    }
    XCTAssertFalse(toolResult.success)
    XCTAssertEqual(toolResult.summary, "Path blocked")
  }

  func testRequiresWorkspaceWhenNotFullAccess() {
    let result = WorkspacePathResolver.resolve("foo.txt", workspace: nil, permission: .workspaceWrite)
    guard case .failure(let toolResult) = result else {
      return XCTFail("expected failure without workspace")
    }
    XCTAssertEqual(toolResult.summary, "No workspace")
  }

  func testAbsolutePathAllowedUnderFullAccess() {
    let result = WorkspacePathResolver.resolve("/etc/hosts", workspace: workspace, permission: .fullAccess)
    guard case .success(let path) = result else {
      return XCTFail("expected success under full access")
    }
    XCTAssertEqual(path, "/etc/hosts")
  }

  func testAbsolutePathStrippedToRelativeWithoutFullAccess() {
    let result = WorkspacePathResolver.resolve("/src/main.swift", workspace: workspace, permission: .workspaceWrite)
    guard case .success(let path) = result else {
      return XCTFail("expected success")
    }
    XCTAssertTrue(path.hasSuffix("/src/main.swift"))
  }

  func testEmptyPathResolvesToWorkspaceRoot() {
    let result = WorkspacePathResolver.resolve("", workspace: workspace, permission: .workspaceWrite)
    guard case .success(let path) = result else {
      return XCTFail("expected success")
    }
    XCTAssertTrue(path.hasSuffix("deepseek-test-workspace"))
  }
}
