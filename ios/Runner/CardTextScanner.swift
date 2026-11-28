import AVFoundation
import ImageIO
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import Vision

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
  private let worker = DispatchQueue(label: "dev.infobox.card-scan", qos: .userInitiated)
  private static let imageLimit = 24 * 1024 * 1024
  private static let maxSide = 2400

  init(completion: @escaping (Result<[String]?, Failure>) -> Void) {
    self.completion = completion
  }

  private func finish(_ result: Result<[String]?, Failure>) {
    let pending = completion
    completion = nil
    pending?(result)
  }

  func cancel() {
    picker?.dismiss(animated: false)
    picker = nil
    finish(.success(nil))
  }

  func present(from presenter: UIViewController, camera: Bool) {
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
      presentCamera(from: presenter)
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
          self.presentCamera(from: presenter)
        }
      }
    case .denied, .restricted:
      finish(.failure(.cameraDenied))
    @unknown default:
      finish(.failure(.cameraUnavailable))
    }
  }

  private func presentCamera(from presenter: UIViewController) {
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
    }.sorted { $0.0.midY > $1.0.midY }
    var rows: [[(CGRect, String)]] = []
    for box in boxes {
      if let index = rows.indices.last, let first = rows[index].first,
        abs(first.0.midY - box.0.midY) <= min(first.0.height, box.0.height) * 0.5 {
        rows[index].append(box)
      } else {
        rows.append([box])
      }
    }
    return rows.prefix(80).map { row in
      row.sorted { $0.0.minX < $1.0.minX }.map { $0.1 }.joined(separator: " ")
    }
  }
}
