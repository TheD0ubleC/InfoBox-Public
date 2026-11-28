import AVFoundation
import ImageIO
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import Vision
import VisionKit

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
  private let worker = DispatchQueue(label: "dev.infobox.card-scan", qos: .userInitiated)
  private static let imageLimit = 24 * 1024 * 1024
  private static let maxSide = 2400

  init(completion: @escaping (Result<[String]?, Failure>) -> Void) {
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
      let reader = LiveCardReader { [weak self, weak presenter] outcome in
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
          return Self.uprightLibraryImage(data)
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

  private static func uprightLibraryImage(_ data: Data) -> CGImage? {
    guard data.count <= imageLimit,
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
      let w = props[kCGImagePropertyPixelWidth as String] as? Int,
      let h = props[kCGImagePropertyPixelHeight as String] as? Int,
      w > 0, h > 0, w <= 80_000_000 / h else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maxSide,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  private func recognize(_ image: @escaping () -> CGImage?) {
    worker.async { [weak self] in
      autoreleasepool {
        let outcome: Result<[String]?, Failure>
        if let frame = image() {
          do {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            if let supported = try? request.supportedRecognitionLanguages() {
              let languages = ["en-US", "zh-Hans", "zh-Hant", "ja-JP"].filter {
                supported.contains($0)
              }
              if !languages.isEmpty { request.recognitionLanguages = languages }
            }
            try VNImageRequestHandler(cgImage: frame, orientation: .up).perform([request])
            outcome = .success(Self.joinRows(request.results ?? []))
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

  /// Vision may return spaced groups of a card number as separate observations.
  private static func joinRows(_ observations: [VNRecognizedTextObservation]) -> [String] {
    let boxes = observations.prefix(120).compactMap { item -> (CGRect, String)? in
      guard let best = item.topCandidates(1).first, best.confidence >= 0.25 else { return nil }
      return (item.boundingBox, String(best.string.prefix(120)))
    }
    return lines(from: boxes, yDown: false)
  }

  fileprivate static func lines(from boxes: [(CGRect, String)], yDown: Bool) -> [String] {
    let ordered = boxes.sorted { yDown ? $0.0.midY < $1.0.midY : $0.0.midY > $1.0.midY }
    var rows: [[(CGRect, String)]] = []
    for box in ordered {
      if let index = rows.indices.last, let first = rows[index].first,
        abs(first.0.midY - box.0.midY) <= min(first.0.height, box.0.height) * 0.5 {
        rows[index].append(box)
      } else {
        rows.append([box])
      }
    }
    return rows.prefix(80).map { row in
      let sorted = row.sorted { $0.0.minX < $1.0.minX }
      var line = "", previous: CGRect?
      for (bounds, text) in sorted {
        if let previous = previous {
          let gap = bounds.minX - previous.maxX
          line += gap > max(previous.height, bounds.height) * 2 ? "   " : " "
        }
        line += text
        previous = bounds
      }
      return line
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
    isGuidanceEnabled: false,
    isHighlightingEnabled: true
  )
  private var completion: ((Outcome) -> Void)?
  private weak var navigation: UINavigationController?
  private var lines: [String] = []
  private lazy var review = UIBarButtonItem(
    title: "核对", style: .done, target: self, action: #selector(accept)
  )

  init(completion: @escaping (Outcome) -> Void) {
    self.completion = completion
  }

  func present(from presenter: UIViewController) -> UINavigationController {
    scanner.delegate = self
    scanner.navigationItem.title = "扫描卡片"
    scanner.navigationItem.leftBarButtonItem = UIBarButtonItem(
      title: "取消", style: .plain, target: self, action: #selector(cancel)
    )
    review.isEnabled = false
    scanner.navigationItem.rightBarButtonItem = review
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
    lines = []
    scanner.stopScanning()
  }

  @objc private func cancel() { close(.done(nil)) }
  @objc private func accept() {
    guard !lines.isEmpty else { return }
    close(.done(lines))
  }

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
    guard completion != nil else { return }
    let boxes = items.prefix(120).compactMap { item -> (CGRect, String)? in
      guard case .text(let text) = item else { return nil }
      let b = text.bounds
      let x = [b.topLeft.x, b.topRight.x, b.bottomLeft.x, b.bottomRight.x]
      let y = [b.topLeft.y, b.topRight.y, b.bottomLeft.y, b.bottomRight.y]
      let rect = CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!,
        height: y.max()! - y.min()!)
      return (rect, String(text.transcript.prefix(120)))
    }
    lines = CardTextScanner.lines(from: boxes, yDown: true)
    review.isEnabled = !lines.isEmpty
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
