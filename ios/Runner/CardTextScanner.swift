import AVFoundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

typealias CardFrameEvaluator = ([String], @escaping ([String]?) -> Void) -> Void

/// Camera or user-selected photo in, transient text out. No photo files are created.
final class CardTextScanner: NSObject, UIImagePickerControllerDelegate,
    UINavigationControllerDelegate, PHPickerViewControllerDelegate,
    UIAdaptivePresentationControllerDelegate {
  enum Failure: String, Error {
    case cameraUnavailable = "camera_unavailable"
    case cameraDenied = "camera_denied"
    case imageUnavailable = "scan_image_unavailable"
    case recognitionFailed = "scan_recognition_failed"
  }

  private var completion: ((Result<[String]?, Failure>) -> Void)?
  private weak var picker: UIViewController?
  private var liveReader: AnyObject?
  private let evaluateFrame: CardFrameEvaluator
  private let worker = DispatchQueue(label: "dev.infobox.card-scan", qos: .userInitiated)
  private static let maxSide = 2400

  init(evaluateFrame: @escaping CardFrameEvaluator,
    completion: @escaping (Result<[String]?, Failure>) -> Void) {
    self.evaluateFrame = evaluateFrame
    self.completion = completion
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(backgrounded), name: UIScene.didEnterBackgroundNotification,
      object: nil
    )
  }

  deinit { NotificationCenter.default.removeObserver(self) }

  @objc private func backgrounded(_ notification: Notification) { cancel() }

  private func finish(_ result: Result<[String]?, Failure>) {
    let pending = completion
    completion = nil
    pending?(result)
  }

  func cancel() {
    if #available(iOS 16, *) { (liveReader as? LiveCardReader)?.stop() }
    liveReader = nil
    picker?.dismiss(animated: false)
    picker = nil
    finish(.success(nil))
  }

  func present(from presenter: UIViewController, camera: Bool, preferLive: Bool) {
    if !camera {
      var config = PHPickerConfiguration()
      config.filter = .images
      config.selectionLimit = 1
      config.preferredAssetRepresentationMode = .current
      let photos = PHPickerViewController(configuration: config)
      photos.delegate = self
      picker = photos
      presenter.present(photos, animated: true)
      photos.presentationController?.delegate = self
      return
    }

    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      finish(.failure(.cameraUnavailable))
      return
    }
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      presentCamera(from: presenter, preferLive: preferLive)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self, weak presenter] allowed in
        DispatchQueue.main.async {
          guard let self = self, self.completion != nil else { return }
          guard allowed else { self.finish(.failure(.cameraDenied)); return }
          guard let presenter = presenter,
            presenter.viewIfLoaded?.window != nil,
            UIApplication.shared.applicationState != .background else {
            self.finish(.success(nil))
            return
          }
          self.presentCamera(from: presenter, preferLive: preferLive)
        }
      }
    case .denied, .restricted:
      finish(.failure(.cameraDenied))
    @unknown default:
      finish(.failure(.cameraUnavailable))
    }
  }

  private func presentCamera(from presenter: UIViewController, preferLive: Bool) {
    if preferLive, #available(iOS 16, *),
      DataScannerViewController.isSupported, DataScannerViewController.isAvailable {
      let reader = LiveCardReader(evaluateFrame: evaluateFrame) { [weak self, weak presenter] outcome in
        guard let self = self, self.completion != nil else { return }
        self.liveReader = nil
        switch outcome {
        case .done(let lines): self.finish(.success(lines))
        case .unavailable:
          guard let presenter = presenter, presenter.viewIfLoaded?.window != nil,
            UIApplication.shared.applicationState != .background else {
            self.finish(.success(nil)); return
          }
          self.presentCamera(from: presenter, preferLive: false)
        }
      }
      liveReader = reader
      picker = reader.present(from: presenter)
      return
    }
    let camera = UIImagePickerController()
    camera.sourceType = .camera
    camera.mediaTypes = [UTType.image.identifier]
    camera.modalPresentationStyle = .fullScreen
    camera.delegate = self
    picker = camera
    presenter.present(camera, animated: true)
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true) { [weak self] in self?.finish(.success(nil)) }
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    let photo = info[.originalImage] as? UIImage
    picker.dismiss(animated: true) { [weak self] in
      guard let self = self, self.completion != nil else { return }
      guard let photo = photo,
        let image = Self.uprightCameraImage(photo) else {
        self.finish(.failure(.imageUnavailable))
        return
      }
      self.recognize { image }
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true) { [weak self] in
      guard let self = self, self.completion != nil else { return }
      guard let provider = results.first?.itemProvider else {
        self.finish(.success(nil))
        return
      }
      guard let type = provider.registeredTypeIdentifiers.first(where: {
        UTType($0)?.conforms(to: .image) == true
      }) else {
        self.finish(.failure(.imageUnavailable))
        return
      }
      provider.loadDataRepresentation(forTypeIdentifier: type) { [weak self] data, _ in
        self?.recognize {
          guard let data = data else { return nil }
          return CardOCR.uprightImage(data)
        }
      }
    }
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(.success(nil))
  }

  private static func uprightCameraImage(_ photo: UIImage) -> CGImage? {
    let longest = max(photo.size.width, photo.size.height)
    guard longest > 0, longest.isFinite else { return nil }
    let scale = min(1, CGFloat(maxSide) / longest)
    let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
    guard size.width >= 1, size.height >= 1 else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      photo.draw(in: CGRect(origin: .zero, size: size))
    }.cgImage
  }

  private func recognize(_ image: @escaping () -> CGImage?) {
    worker.async { [weak self] in
      autoreleasepool {
        let outcome: Result<[String]?, Failure>
        if let frame = image() {
          do {
            outcome = .success(try CardOCR.recognize(frame))
          } catch {
            outcome = .failure(.recognitionFailed)
          }
        } else {
          outcome = .failure(.imageUnavailable)
        }
        DispatchQueue.main.async { [weak self] in self?.finish(outcome) }
      }
    }
  }

}

@available(iOS 16.0, *)
private final class LiveCardReader: NSObject, DataScannerViewControllerDelegate {
  enum Outcome {
    case done([String]?)
    case unavailable
  }

  private let scanner = DataScannerViewController(
    recognizedDataTypes: [.text()],
    qualityLevel: .accurate,
    recognizesMultipleItems: true,
    isHighFrameRateTrackingEnabled: true,
    isGuidanceEnabled: true,
    isHighlightingEnabled: false
  )
  private let evaluateFrame: CardFrameEvaluator
  private var completion: ((Outcome) -> Void)?
  private weak var navigation: UINavigationController?
  private var evaluating = false
  private var lastEvaluation = -Double.infinity

  init(evaluateFrame: @escaping CardFrameEvaluator, completion: @escaping (Outcome) -> Void) {
    self.evaluateFrame = evaluateFrame
    self.completion = completion
  }

  func present(from presenter: UIViewController) -> UINavigationController {
    scanner.delegate = self
    scanner.navigationItem.title = "扫描卡片"
    scanner.navigationItem.leftBarButtonItem = UIBarButtonItem(
      title: "取消", style: .plain, target: self, action: #selector(cancel)
    )
    scanner.navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "拍照", style: .plain, target: self, action: #selector(takePhoto)
    )
    let overlay = scanner.overlayContainerView
    let guide = CardScanGuide(frame: overlay.bounds)
    guide.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    guide.onLayout = { [weak scanner, weak guide] rect in
      guard let scanner = scanner, let guide = guide else { return }
      let region = guide.convert(rect, to: scanner.view)
      if scanner.regionOfInterest != region {
        scanner.regionOfInterest = region
      }
    }
    overlay.addSubview(guide)
    let navigation = UINavigationController(rootViewController: scanner)
    navigation.modalPresentationStyle = .fullScreen
    self.navigation = navigation
    presenter.present(navigation, animated: true) { [weak self] in
      guard let self = self, self.completion != nil else { return }
      do {
        try self.scanner.startScanning()
      } catch {
        self.close(.unavailable)
      }
    }
    return navigation
  }

  func stop() {
    completion = nil
    scanner.stopScanning()
  }

  @objc private func cancel() { close(.done(nil)) }
  @objc private func takePhoto() { close(.unavailable) }

  private func close(_ outcome: Outcome) {
    guard let callback = completion else { return }
    stop()
    if let navigation = navigation {
      navigation.dismiss(animated: true) { callback(outcome) }
    } else {
      callback(outcome)
    }
  }

  func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
    allItems: [RecognizedItem]) { update(allItems) }

  func dataScanner(_ scanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem],
    allItems: [RecognizedItem]) { update(allItems) }

  func dataScanner(_ scanner: DataScannerViewController, didRemove removedItems: [RecognizedItem],
    allItems: [RecognizedItem]) { update(allItems) }

  func dataScanner(_ scanner: DataScannerViewController,
    becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
    close(.unavailable)
  }

  private func update(_ items: [RecognizedItem]) {
    let now = ProcessInfo.processInfo.systemUptime
    guard completion != nil, !evaluating, now - lastEvaluation >= 0.16 else { return }
    let boxes = items.prefix(120).compactMap { item -> (CGRect, String)? in
      guard case .text(let text) = item else { return nil }
      let b = text.bounds
      let x = [b.topLeft.x, b.topRight.x, b.bottomLeft.x, b.bottomRight.x]
      let y = [b.topLeft.y, b.topRight.y, b.bottomLeft.y, b.bottomRight.y]
      let rect = CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!,
        height: y.max()! - y.min()!)
      return (rect, String(text.transcript.prefix(120)))
    }
    evaluating = true
    lastEvaluation = now
    evaluateFrame(CardOCR.lines(from: boxes, yDown: true)) { [weak self] result in
      guard let self = self, self.completion != nil else { return }
      self.evaluating = false
      if let result = result, !result.isEmpty { self.close(.done(result)) }
    }
  }
}

@available(iOS 16.0, *)
private final class CardScanGuide: UIView {
  private let frameLayer = CALayer()
  var onLayout: ((CGRect) -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    frameLayer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
    frameLayer.borderWidth = 1
    frameLayer.cornerRadius = 14
    layer.addSublayer(frameLayer)
  }

  required init?(coder: NSCoder) { return nil }

  override func layoutSubviews() {
    super.layoutSubviews()
    let width = min(bounds.width * 0.90, bounds.height * 0.84 * 1.586)
    guard width > 0 else { return }
    let height = width / 1.586
    let rect = CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2,
      width: width, height: height)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    frameLayer.frame = rect
    CATransaction.commit()
    onLayout?(rect)
  }
}
