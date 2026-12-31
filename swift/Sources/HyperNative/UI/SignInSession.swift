#if os(iOS) || os(macOS)
  import AuthenticationServices

  /// The system's browser for signing in. iOS gives what it returns only to the session that opened it.
  @MainActor
  final class SignInSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let scheme: String
    private var session: ASWebAuthenticationSession?

    init(scheme: String) { self.scheme = scheme }

    func run(_ url: URL) async -> SignIn.Result {
      await withCheckedContinuation { done in
        var isDone = false
        func finish(_ result: SignIn.Result) {
          if !isDone { done.resume(returning: result) }
          isDone = true
        }
        let session = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme)) { returned, error in
          let result: SignIn.Result =
            if let returned { .returned(returned) }
            else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { .cancelled }
            else { .failed }
          finish(result)
        }
        session.presentationContextProvider = self
        self.session = session
        if !session.start() { finish(.failed) }
      }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
      Outside.window ?? ASPresentationAnchor()
    }
  }
#endif
