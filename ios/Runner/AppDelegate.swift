import Flutter
import UIKit
import LocalAuthentication
import Security
import UserNotifications
import PhotosUI
import UniformTypeIdentifiers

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
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "InfoBoxPlatform") else { return }
    let channel = FlutterMethodChannel(name: "dev.infobox/platform", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    let motion = FlutterEventChannel(name: "dev.infobox/card-motion", binaryMessenger: registrar.messenger())
    motion.setStreamHandler(cardMotion)
    liveCardFrames = FlutterMethodChannel(
      name: "dev.infobox/live-card-scan", binaryMessenger: registrar.messenger()
    )
  }

  private let cardMotion = CardMotionStream()
  private var clipboardChange: Int?
  private var imagePicker: MemoryImagePicker?
  private var cardScanner: CardTextScanner?
  private var liveCardFrames: FlutterMethodChannel?
  private var authenticationContext: LAContext?
  private let keyService = "dev.infobox.vault.v1"
  private func fail(_ result: @escaping FlutterResult, _ code: String) {
    DispatchQueue.main.async { result(FlutterError(code: code, message: "操作未完成", details: nil)) }
  }

  private func activePresenter() -> UIViewController? {
    guard let scene = UIApplication.shared.connectedScenes.first(where: {
      $0.activationState == .foregroundActive
    }) as? UIWindowScene,
      var presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
    else { return nil }
    while let next = presenter.presentedViewController { presenter = next }
    return presenter
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "authenticationInfo":
      let context = LAContext()
      var error: NSError?
      let available = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
      let biometric = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
      let kind = context.biometryType == .faceID ? "face" : "touch"
      context.invalidate()
      result(["available": available, "biometric": biometric, "kind": kind])
    case "cancelAuthentication":
      authenticationContext?.invalidate()
      authenticationContext = nil
      result(nil)
    case "pickImage":
      guard imagePicker == nil, cardScanner == nil, let presenter = activePresenter() else {
        fail(result, "picker_unavailable"); return
      }
      let picker = MemoryImagePicker { [weak self] data, failed in
        DispatchQueue.main.async {
          self?.imagePicker = nil
          if failed { result(FlutterError(code: "image_import_failed", message: "请选择小于 12 MiB 的 JPEG、PNG 或 WebP 图片", details: nil)) }
          else { result(data.map { FlutterStandardTypedData(bytes: $0) }) }
        }
      }
      imagePicker = picker
      picker.present(from: presenter, photos: args["source"] as? String == "photos")
    case "scanCard":
      guard imagePicker == nil, cardScanner == nil, let presenter = activePresenter(),
        let source = args["source"] as? String, ["live", "camera", "photos"].contains(source)
      else { fail(result, "scanner_unavailable"); return }
      let scanner = CardTextScanner(evaluateFrame: { [weak self] lines, reply in
        guard let channel = self?.liveCardFrames else { reply(nil); return }
        channel.invokeMethod("frame", arguments: lines) { response in
          reply(response as? [String])
        }
      }) { [weak self] outcome in
        self?.cardScanner = nil
        switch outcome {
        case .success(let lines): result(lines)
        case .failure(let error):
          result(FlutterError(code: error.rawValue, message: "未能扫描卡片", details: nil))
        }
      }
      cardScanner = scanner
      scanner.present(from: presenter, camera: source != "photos", preferLive: source == "live")
    case "cancelCardScan":
      cardScanner?.cancel()
      result(nil)
    case "unlockKey", "authenticate":
      guard authenticationContext == nil else { fail(result, "authentication_busy"); return }
      let context = LAContext()
      context.localizedCancelTitle = "取消"
      context.localizedFallbackTitle = "使用 iPhone 密码"
      var error: NSError?
      guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
        fail(result, "device_passcode_required"); return
      }
      authenticationContext = context
      context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: call.method == "unlockKey" ? "解锁 InfoBox 保险库" : "查看敏感资料") { ok, _ in
        DispatchQueue.main.async {
          if self.authenticationContext === context { self.authenticationContext = nil }
        }
        guard ok else { context.invalidate(); self.fail(result, "authentication_cancelled"); return }
        if call.method == "authenticate" {
          context.invalidate(); DispatchQueue.main.async { result(true) }; return
        }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
          kSecAttrService as String: self.keyService, kSecAttrAccount as String: "device-key",
          kSecUseAuthenticationContext as String: context, kSecReturnData as String: true,
          kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 {
          context.invalidate(); DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: data)) }; return
        }
        guard status == errSecItemNotFound else { context.invalidate(); self.fail(result, "keychain_unavailable"); return }
        var data = Data(count: 32)
        let randomStatus = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        guard randomStatus == errSecSuccess,
          let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, nil) else {
          context.invalidate(); self.fail(result, "key_creation_failed"); return
        }
        let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
          kSecAttrService as String: self.keyService, kSecAttrAccount as String: "device-key",
          kSecAttrAccessControl as String: access, kSecValueData as String: data,
          kSecAttrSynchronizable as String: false]
        let added = SecItemAdd(add as CFDictionary, nil)
        context.invalidate()
        guard added == errSecSuccess else { self.fail(result, "key_creation_failed"); return }
        DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: data)) }
      }
    case "writeProtected":
      guard let path = args["path"] as? String, let bytes = args["bytes"] as? FlutterStandardTypedData else { fail(result, "invalid_write"); return }
      do {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).standardizedFileURL
        guard url.path.hasPrefix(support.path + "/"), ["vault.0.enc", "vault.1.enc", "editor.enc"].contains(url.lastPathComponent) else { fail(result, "invalid_path"); return }
        var parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: parent.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try parent.setResourceValues(values)
        try bytes.data.write(to: url, options: [.atomic, .completeFileProtection])
        result(nil)
      } catch { fail(result, "protected_write_failed") }
    case "copy":
      guard let text = args["text"] as? String else { fail(result, "invalid_clipboard"); return }
      UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: text]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(30)])
      clipboardChange = UIPasteboard.general.changeCount
      result(nil)
    case "clearClipboard":
      if let change = clipboardChange, change == UIPasteboard.general.changeCount { UIPasteboard.general.items = [] }
      clipboardChange = nil; result(nil)
    case "requestNotifications":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
        DispatchQueue.main.async { result(ok) }
      }
    case "notificationStatus":
      let center = UNUserNotificationCenter.current()
      center.getNotificationSettings { settings in
        center.getPendingNotificationRequests { pending in
          let label: String
          switch settings.authorizationStatus {
          case .authorized: label = "已允许"
          case .provisional, .ephemeral: label = "临时授权"
          case .denied: label = "通知权限被拒绝"
          case .notDetermined: label = "尚未请求权限"
          @unknown default: label = "未知权限状态"
          }
          DispatchQueue.main.async { result(["permission": label, "pending": pending.count]) }
        }
      }
    case "schedule":
      let center = UNUserNotificationCenter.current()
      let rows = args["requests"] as? [[String: Any]] ?? []
      guard rows.count <= 64 else { fail(result, "too_many_notifications"); return }
      center.removeAllPendingNotificationRequests()
      center.removeAllDeliveredNotifications()
      center.getNotificationSettings { settings in
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { DispatchQueue.main.async { result(nil) }; return }
        let group = DispatchGroup()
        let errors = NSLock(); var failed = false
        for row in rows {
          guard let id = row["id"] as? String, let year = row["year"] as? Int, let month = row["month"] as? Int, let day = row["day"] as? Int, let hour = row["hour"] as? Int, let minute = row["minute"] as? Int else { continue }
          let content = UNMutableNotificationContent()
          content.title = "InfoBox 保号提醒"
          content.body = "有号码即将到达保号截止日期，请解锁 InfoBox 查看。"
          content.sound = .default
          let components = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .current, year: year, month: month, day: day, hour: hour, minute: minute)
          let request = UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
          group.enter()
          center.add(request) { error in if error != nil { errors.lock(); failed = true; errors.unlock() }; group.leave() }
        }
        group.notify(queue: .main) { if failed { self.fail(result, "notification_schedule_failed") } else { result(nil) } }
      }
    default: result(FlutterMethodNotImplemented)
    }
  }
}

// Import directly into memory. Never create a plaintext image in the app cache.
private final class MemoryImagePicker: NSObject, PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private var completion: ((Data?, Bool) -> Void)?
  init(completion: @escaping (Data?, Bool) -> Void) { self.completion = completion }
  private func finish(_ data: Data?, failed: Bool = false) {
    let callback = completion; completion = nil; callback?(data, failed)
  }
  func present(from controller: UIViewController, photos: Bool) {
    if photos {
      var config = PHPickerConfiguration(); config.filter = .images; config.selectionLimit = 1
      config.preferredAssetRepresentationMode = .current
      let picker = PHPickerViewController(configuration: config); picker.delegate = self
      controller.present(picker, animated: true); picker.presentationController?.delegate = self
    } else {
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.jpeg, .png, .webP], asCopy: false)
      picker.delegate = self
      controller.present(picker, animated: true); picker.presentationController?.delegate = self
    }
  }
  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let provider = results.first?.itemProvider else { finish(nil); return }
    let types = [UTType.jpeg.identifier, UTType.png.identifier, UTType.webP.identifier]
    guard let type = types.first(where: { provider.hasItemConformingToTypeIdentifier($0) }) else { finish(nil, failed: true); return }
    provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
      guard let data = data, data.count <= 12 * 1024 * 1024 else { self.finish(nil, failed: true); return }
      self.finish(data)
    }
  }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else { finish(nil); return }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
      guard size <= 12 * 1024 * 1024 else { finish(nil, failed: true); return }
      let data = try Data(contentsOf: url)
      guard data.count <= 12 * 1024 * 1024 else { finish(nil, failed: true); return }
      finish(data)
    } catch { finish(nil, failed: true) }
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish(nil) }
}
