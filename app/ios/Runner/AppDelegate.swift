import Flutter
import Security
import UIKit

private let secureStoreService = "com.polyroute.secure_store"

private func keychainQuery(_ key: String) -> [String: Any] {
  return [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: secureStoreService,
    kSecAttrAccount as String: key,
  ]
}

private func keychainRead(_ key: String) -> String? {
  var query = keychainQuery(key)
  query[kSecReturnData as String] = true
  query[kSecMatchLimit as String] = kSecMatchLimitOne
  var item: CFTypeRef?
  let status = SecItemCopyMatching(query as CFDictionary, &item)
  guard status == errSecSuccess, let data = item as? Data else { return nil }
  return String(data: data, encoding: .utf8)
}

private func keychainWrite(_ key: String, _ value: String) -> Bool {
  let data = Data(value.utf8)
  let query = keychainQuery(key)
  let attributes: [String: Any] = [kSecValueData as String: data]
  let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
  if updateStatus == errSecSuccess { return true }
  if updateStatus != errSecItemNotFound { return false }
  var addQuery = query
  addQuery[kSecValueData as String] = data
  addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
  return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
}

private func keychainDelete(_ key: String) {
  SecItemDelete(keychainQuery(key) as CFDictionary)
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "polyroute/secure_key_store",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any],
            let key = args["key"] as? String else {
        result(FlutterError(code: "invalid_argument", message: "key is required", details: nil))
        return
      }
      switch call.method {
      case "read":
        result(keychainRead(key))
      case "write":
        guard let value = args["value"] as? String else {
          result(FlutterError(code: "invalid_argument", message: "value is required", details: nil))
          return
        }
        if keychainWrite(key, value) {
          result(nil)
        } else {
          result(FlutterError(code: "secure_store_failed", message: "keychain write failed", details: nil))
        }
      case "delete":
        keychainDelete(key)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
