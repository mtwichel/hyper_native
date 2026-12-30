extension String {
  /// This text if it may replace `old` in a field with a maximum length, or else what may. Counts as
  /// JavaScript's `length` does. What the server sent may be longer, and can still be made shorter.
  func limited(to limit: Int?, after old: String) -> String {
    guard let limit, utf16.count > limit, utf16.count > old.utf16.count else { return self }
    if old.utf16.count >= limit { return old }
    var cut = self
    while cut.utf16.count > limit { cut.removeLast() }
    return cut
  }
}
