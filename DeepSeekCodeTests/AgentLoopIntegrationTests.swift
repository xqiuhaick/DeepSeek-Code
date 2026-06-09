import XCTest
@testable import DeepSeekCode

/// Optional live API smoke test. Skipped unless DEEPSEEK_API_KEY is set in the environment.
/// Run: DEEPSEEK_API_KEY=sk-... xcodebuild test -scheme DeepSeekCode -only-testing:DeepSeekCodeTests/AgentLoopIntegrationTests
final class AgentLoopIntegrationTests: XCTestCase {

  func testStreamingCompletionWithToolsModel() async throws {
    let apiKey = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"] ?? ""
    guard !apiKey.isEmpty else {
      throw XCTSkip("Set DEEPSEEK_API_KEY to run the live agent API smoke test.")
    }

    let client = DeepSeekClient()
    let messages = [
      APIMessage(role: "system", content: "You are a helpful assistant. Reply in one short sentence."),
      APIMessage(role: "user", content: "Say hello."),
    ]

    var sawText = false
    let stream = client.stream(
      messages: messages,
      model: .flash,
      apiKey: apiKey,
      baseURL: "https://api.deepseek.com",
      temperature: 0.3,
      maxTokens: 64,
      tools: nil
    )

    for try await event in stream {
      if case .text(let fragment) = event, !fragment.isEmpty {
        sawText = true
      }
    }

    XCTAssertTrue(sawText, "Expected at least one text delta from the API stream.")
  }
}
