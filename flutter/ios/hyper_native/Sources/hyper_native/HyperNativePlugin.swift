import AuthenticationServices
import Flutter
import UIKit

/// Opens a page for signing in. Everything else is in Dart.
public class HyperNativePlugin: NSObject, FlutterPlugin, ASWebAuthenticationPresentationContextProviding {
  private var session: ASWebAuthenticationSession?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "dev.hypernative/sign_in", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(HyperNativePlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "signIn", let arguments = call.arguments as? [String: Any] else {
      return result(FlutterMethodNotImplemented)
    }
    // The page went away with the app that opened it.
    guard let url = (arguments["url"] as? String).flatMap(URL.init) else { return result(nil) }
    var isDone = false
    func finish(_ answer: Any?) {
      if !isDone { result(answer) }
      isDone = true
    }
    let failed = FlutterError(code: "failed", message: nil, details: nil)
    let scheme = arguments["scheme"] as? String ?? Bundle.main.bundleIdentifier
    // iOS gives what it returns only to the session that opened it.
    let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { returned, error in
      let isCancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
      finish(returned?.absoluteString ?? (isCancelled ? nil : failed))
    }
    session.presentationContextProvider = self
    self.session = session
    if !session.start() { finish(failed) }
  }

  public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.windows ?? []
    return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
  }
}
