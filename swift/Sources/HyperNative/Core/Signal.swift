import Foundation

/// What the user feels or hears when an answer arrives.
struct Signal: Equatable {
  enum Haptic: String { case success, warning, error }

  let haptic: Haptic?
  /// The name of a sound that the app has registered.
  let sound: String?

  /// Nil if the answer asks for neither.
  init?(_ response: HTTPURLResponse) {
    haptic = response.value(forHTTPHeaderField: "Hyper-Haptic").flatMap(Haptic.init)
    sound = response.value(forHTTPHeaderField: "Hyper-Sound")
    if haptic == nil, sound == nil { return nil }
  }
}
