import os

/// Tells whoever runs a debug build about markup that can't work, once for each message.
@MainActor func warn(_ message: @autoclosure () -> String) {
  #if DEBUG
    let message = message()
    guard warned.insert(message).inserted else { return }
    Logger(subsystem: "HyperNative", category: "markup").warning("\(message, privacy: .public)")
  #endif
}

#if DEBUG
  @MainActor private var warned: Set<String> = []
#endif
