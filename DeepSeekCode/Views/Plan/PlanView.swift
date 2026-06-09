import SwiftUI

/// Plan mode shares the agent chat experience with the live plan panel shown by
/// default. Kept as a thin wrapper so the routing in ContentView stays explicit.
struct PlanView: View {
    var thread: ChatThread

    var body: some View {
        ChatView(thread: thread)
    }
}
