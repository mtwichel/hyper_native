/// Gives work on the main actor this long. Other tests draw there and can hold it up, so this takes turns with
/// that work instead of ending while it still waits for its first.
@MainActor func pause(_ milliseconds: Int) async throws {
  let step = 5
  for _ in 0..<max(1, milliseconds / step) { try await Task.sleep(for: .milliseconds(step)) }
}
