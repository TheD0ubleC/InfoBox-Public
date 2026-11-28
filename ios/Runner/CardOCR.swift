import CoreGraphics
#if os(macOS)
import CoreML
#endif
import Foundation
import ImageIO
import Vision

// Shared by the iPhone image picker and the macOS regression test.
enum CardOCR {
  static func uprightImage(_ data: Data) -> CGImage? {
    guard data.count <= 24 * 1024 * 1024,
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
      let w = props[kCGImagePropertyPixelWidth as String] as? Int,
      let h = props[kCGImagePropertyPixelHeight as String] as? Int,
      w > 0, h > 0, w <= 80_000_000 / h else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 2400,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  static func recognize(_ image: CGImage) throws -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    if let supported = try? request.supportedRecognitionLanguages() {
      let languages = ["en-US", "zh-Hans", "zh-Hant", "ja-JP"].filter {
        supported.contains($0)
      }
      if !languages.isEmpty { request.recognitionLanguages = languages }
    }
    #if os(macOS)
    // The CI VM runs Vision on the CPU.
    if #available(macOS 14, *), let stages = try? request.supportedComputeStageDevices {
      for (stage, devices) in stages {
        if let cpu = devices.first(where: { device in
          if case .cpu = device { return true }
          return false
        }) {
          request.setComputeDevice(cpu, for: stage)
        }
      }
    }
    #endif
    try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
    // Vision can return separate observations for groups of a card number.
    let boxes = (request.results ?? []).prefix(120).compactMap { item -> (CGRect, String)? in
      guard let best = item.topCandidates(1).first, best.confidence >= 0.25 else { return nil }
      return (item.boundingBox, String(best.string.prefix(120)))
    }
    return lines(from: boxes, yDown: false)
  }

  static func lines(from boxes: [(CGRect, String)], yDown: Bool) -> [String] {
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
