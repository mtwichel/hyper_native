import AuthenticationServices
import Flutter
import UIKit
import UserNotifications

/// Opens a page for signing in, shares what has an address or a subject, and makes images smaller. Everything else is in Dart.
public class HyperNativePlugin: NSObject, FlutterPlugin, ASWebAuthenticationPresentationContextProviding {
  private var session: ASWebAuthenticationSession?
  private var reminders: Reminders?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "dev.hypernative/sign_in", binaryMessenger: registrar.messenger())
    let plugin = HyperNativePlugin()
    registrar.addMethodCallDelegate(plugin, channel: channel)
    plugin.reminders = Reminders(messenger: registrar.messenger())
    // For taps on reminders, if the app is the delegate of the notification center.
    registrar.addApplicationDelegate(plugin)
    let system = FlutterMethodChannel(name: "dev.hypernative/system", binaryMessenger: registrar.messenger())
    let locator = Locator()
    system.setMethodCallHandler { call, result in
      if call.method == "share", let arguments = call.arguments as? [String: Any] {
        return result(share(arguments) ? nil : FlutterError(code: "failed", message: nil, details: nil))
      }
      if call.method == "locate" {
        let isPrecise = (call.arguments as? [String: Any])?["isPrecise"] as? Bool == true
        return locator.locate(isPrecise: isPrecise, result: result)
      }
      if call.method == "sound", let asset = (call.arguments as? [String: Any])?["asset"] as? String {
        Bundle.main.path(forResource: registrar.lookupKey(forAsset: asset), ofType: nil).map(playSound)
        return result(nil)
      }
      guard call.method == "shrink", let arguments = call.arguments as? [String: Any],
        let bytes = (arguments["bytes"] as? FlutterStandardTypedData)?.data, let type = arguments["type"] as? String,
        let pixels = arguments["pixels"] as? Int
      else { return result(FlutterMethodNotImplemented) }
      DispatchQueue.global(qos: .userInitiated).async {
        let smaller = shrink(bytes, type: type, pixels: pixels)
        DispatchQueue.main.async {
          result(smaller.map { ["bytes": FlutterStandardTypedData(bytes: $0.data), "type": $0.type] })
        }
      }
    }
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

  /// Flutter asks every plugin, and the one that the notification is from answers.
  public func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler done: @escaping () -> Void
  ) {
    guard Reminders.owns(response.notification) else { return }
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier { reminders?.open(response.notification) }
    done()
  }

  /// Also shows them while the app is open.
  public func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler show: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    guard Reminders.owns(notification) else { return }
    if #available(iOS 14, *) { show([.banner, .list, .sound]) } else { show([.alert, .sound]) }
  }

  public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.windows ?? []
    return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
  }
}
