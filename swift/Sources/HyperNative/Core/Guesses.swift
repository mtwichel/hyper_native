/// What a control with `select` expects the server to answer.
struct Guess: Equatable {
  static func == (one: Guess, other: Guess) -> Bool { one.number == other.number }

  let number: Int
  let group: String?
  /// What the selected element still has after the server has replaced it: its id, or the address it asks.
  let key: String?
  let isOn: Bool
  /// The one that is sent before it.
  fileprivate let earlier: AsyncStream<Never>?
  fileprivate let finished = AsyncStream<Never>.makeStream()

  /// Waits until the earlier ones have been answered.
  func turn() async {
    if let earlier { for await _ in earlier {} }
  }

  fileprivate func isAbout(_ element: Element) -> Bool {
    if let group { return element["group"] == group }
    return element["group"] == nil && element.selectsItself && element.guessKey == key
  }
  fileprivate func isSelected(_ element: Element) -> Bool { element.guessKey == key && isOn }
  fileprivate func isRival(of other: Guess) -> Bool { isLike(other.group, other.key) }
  fileprivate func isLike(_ group: String?, _ key: String?) -> Bool { self.group == group && (group != nil || self.key == key) }
}

/// Lies on top of what the server sent, so taking a guess back shows what was there.
struct Guesses {
  /// Those with a request running, the latest one last.
  private var waiting: [Guess] = []
  /// Those that a later one of the same group has outdated.
  private var outdated: Set<Int> = []
  private var count = 0

  func isSelected(_ element: Element) -> Bool {
    waiting.last { $0.isAbout(element) }?.isSelected(element) ?? element.isSelected
  }

  mutating func start(_ element: Element) -> Guess {
    count += 1
    let (group, key) = (element["group"], element.guessKey)
    let guess = Guess(
      number: count, group: group, key: key, isOn: group != nil || !isSelected(element),
      earlier: waiting.last { $0.isLike(group, key) }?.finished.stream)
    waiting.append(guess)
    return guess
  }

  /// Whether its answer still counts: not after that of a later one, and a failure not while a later one waits.
  func counts(_ guess: Guess, isSuccess: Bool) -> Bool {
    !outdated.contains(guess.number)
      && (isSuccess || !waiting.contains { $0.number > guess.number && $0.isRival(of: guess) })
  }

  mutating func end(_ guess: Guess) {
    guess.finished.continuation.finish()
    waiting.removeAll { $0 == guess }
    outdated.remove(guess.number)
  }

  /// The server agrees. What it sends along comes on top of that.
  mutating func confirm(_ guess: Guess, in content: inout Element) {
    outdated.formUnion(waiting.filter { $0.number < guess.number && $0.isRival(of: guess) }.map(\.number))
    waiting.removeAll { $0 == guess || outdated.contains($0.number) }
    content.select(guess)
  }
}

extension Element {
  fileprivate var guessKey: String? { id ?? request?.url }

  fileprivate mutating func select(_ guess: Guess) {
    if guess.isAbout(self) { attributes["selected"] = guess.isSelected(self) ? "true" : "false" }
    for index in children.indices { children[index].select(guess) }
  }
}
