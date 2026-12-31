import Foundation

/// What a control gives to the system's share sheet: a text, an address or both.
struct Shared: Equatable {
  var text: String?
  var url: URL?
  /// For apps that have one, such as mail.
  var subject: String?

  /// Nil if there is nothing to share.
  init?(_ element: Element, from base: URL) {
    text = element["share"]
    url = element["share-url"].flatMap { Schemes().resolve($0, from: base) }
    subject = element["share-subject"]
    if text == nil, url == nil { return nil }
  }

  /// The text, and the address as a link of its own. A text that is just an address is one too.
  /// As an address, it gets a preview, and apps that only take links.
  var items: [Any] {
    var items: [Any] = []
    if let text {
      let link = text.wholeMatch(of: /https?:\/\/\S+/) == nil ? nil : URL(string: text)
      items.append(link ?? text)
    }
    if let url { items.append(url) }
    return items
  }
}
