import XCTest
@testable import DeepSeekCode

@MainActor
final class SkillRuntimeTests: XCTestCase {

    func testExplicitSkillMentionActivates() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let skillDir = tmp.appendingPathComponent("demo-skill")
        try FileManager.default.createDirectory(at: skillDir, withIntermediateDirectories: true)
        let manifest = """
        {"id":"demo","name":"demo-skill","description":"Demo","entry":"SKILL.md","triggers":{"commands":["/demo"],"promptPatterns":["run demo"]},"priority":5}
        """
        try manifest.write(to: skillDir.appendingPathComponent("skill.json"), atomically: true, encoding: .utf8)
        try "# Demo Skill\nDo the demo.".write(to: skillDir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)

        SkillRuntime.shared.refresh(roots: [tmp])
        let resolution = SkillRuntime.shared.resolveTurn(prompt: "/skill:demo-skill please run", workspace: nil)
        XCTAssertTrue(resolution.activeSkillIds.contains("demo"))
        XCTAssertFalse(resolution.instructions.isEmpty)
    }

    func testPatternTriggerActivates() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let skillDir = tmp.appendingPathComponent("review")
        try FileManager.default.createDirectory(at: skillDir, withIntermediateDirectories: true)
        try """
        {"name":"review","entry":"SKILL.md","triggers":{"promptPatterns":["code review"]}}
        """.write(to: skillDir.appendingPathComponent("skill.json"), atomically: true, encoding: .utf8)
        try "# Review\nReview code.".write(to: skillDir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)

        SkillRuntime.shared.refresh(roots: [tmp])
        let resolution = SkillRuntime.shared.resolveTurn(prompt: "Please do a code review of auth.swift", workspace: nil)
        XCTAssertEqual(resolution.activeSkillIds.first, "review")
    }

    func testInstructionBudgetCaps() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        for i in 0..<4 {
            let dir = tmp.appendingPathComponent("skill-\(i)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try "{\"name\":\"skill-\(i)\",\"entry\":\"SKILL.md\",\"priority\":\(i)}"
                .write(to: dir.appendingPathComponent("skill.json"), atomically: true, encoding: .utf8)
            try String(repeating: "x", count: 15_000)
                .write(to: dir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        }

        SkillRuntime.shared.refresh(roots: [tmp])
        let resolution = SkillRuntime.shared.resolveTurn(prompt: "/skill:skill-3", workspace: nil)
        XCTAssertLessThanOrEqual(resolution.injectedBytes, 24_500)
        XCTAssertLessThanOrEqual(resolution.activeSkillIds.count, 3)
    }
}
