enum SwapStyle: String {
  case outer, inner, append, prepend, before, after, delete, none
}

enum Target {
  case id(String)
  case uid(Int)

  /// Reads `#id`, or `this` for the element that carries it.
  init?(_ text: String, on element: Element) {
    if text == "this" {
      self = .uid(element.uid)
    } else if text.hasPrefix("#") {
      self = .id(String(text.dropFirst()))
    } else {
      return nil
    }
  }

  func matches(_ element: Element) -> Bool {
    switch self {
    case .id(let id): element.id == id
    case .uid(let uid): element.uid == uid
    }
  }
}

extension Element {
  /// Places content at the first match. Returns whether there was one.
  ///
  /// The root itself can be filled but not replaced or removed.
  @discardableResult
  mutating func swap(_ target: Target, _ style: SwapStyle, with content: [Element]) -> Bool {
    if target.matches(self) {
      switch style {
      case .inner:
        children = content
        text = ""
      case .append: children += content
      case .prepend: children = content + children
      case .none: break
      case .outer, .before, .after, .delete: return false
      }
      return true
    }
    for index in children.indices {
      if target.matches(children[index]) {
        switch style {
        case .outer: children.replaceSubrange(index...index, with: content)
        case .before: children.insert(contentsOf: content, at: index)
        case .after: children.insert(contentsOf: content, at: index + 1)
        case .delete: children.remove(at: index)
        case .inner, .append, .prepend, .none:
          return children[index].swap(target, style, with: content)
        }
        return true
      }
      if children[index].swap(target, style, with: content) { return true }
    }
    return false
  }

  /// Applies an `<update>` found in a response.
  @discardableResult
  mutating func apply(update: Element) -> Bool {
    guard let target = update["target"].flatMap({ Target($0, on: update) }) else { return false }
    let style = update["swap"].flatMap(SwapStyle.init)
    if update.children.isEmpty, style == nil {
      return setAttributes(of: target, from: update)
    }
    return swap(target, style ?? .outer, with: update.children)
  }

  private mutating func setAttributes(of target: Target, from update: Element) -> Bool {
    if target.matches(self) {
      for (name, value) in update.attributes where name != "target" {
        attributes[name] = value.isEmpty ? nil : value
      }
      return true
    }
    for index in children.indices where children[index].setAttributes(of: target, from: update) {
      return true
    }
    return false
  }
}
