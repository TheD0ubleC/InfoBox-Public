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

  static func recognize(_ image: CGImage,
    inspect: (([(CGRect, String)]) -> Void)? = nil) throws -> [String] {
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
    inspect?(boxes)
    return lines(from: boxes, yDown: false)
  }

  static func lines(from boxes: [(CGRect, String)], yDown: Bool) -> [String] {
    let ordered = boxes.sorted { yDown ? $0.0.midY < $1.0.midY : $0.0.midY > $1.0.midY }
    var rows: [[(CGRect, String)]] = []
    for box in ordered {
      if let index = rows.indices.last, let first = rows[index].first,
        let adjacent = rows[index].last, sameRow(first: first, adjacent: adjacent, next: box) {
        rows[index].append(box)
      } else {
        rows.append([box])
      }
    }
    return rows.prefix(80).map { row in
      let sorted = withoutNestedNumbers(row).sorted { $0.0.minX < $1.0.minX }
      var line = "", previous: CGRect?
      var previousText = ""
      for (bounds, original) in sorted {
        var text = original
        if let last = previous {
          let gap = bounds.minX - last.maxX
          if gap < 0 {
            text = removingOverlap(left: previousText, right: text, fraction: -gap / bounds.width)
          }
          if text.isEmpty { continue }
          line += gap > max(last.height, bounds.height) * 2 ? "   " : " "
        }
        line += text
        previous = bounds
        previousText = original
      }
      return line
    }
  }

  private static func sameRow(first: (CGRect, String), adjacent: (CGRect, String),
    next: (CGRect, String)) -> Bool {
    let a = adjacent.0, b = next.0
    if abs(first.0.midY - b.midY) <= min(first.0.height, b.height) * 0.5 { return true }
    // Compare adjacent numeric groups so a slant can accumulate across a long PAN.
    let height = min(a.height, b.height)
    let gap = max(a.minX - b.maxX, b.minX - a.maxX)
    return abs(a.midY - b.midY) <= height * 0.95 &&
      gap >= -height * 0.4 && gap <= height * 2 &&
      max(a.height, b.height) < height * 1.6 &&
      numberGroups(adjacent.1) != nil && numberGroups(next.1) != nil
  }

  private static func numberGroups(_ text: String) -> [Substring]? {
    let words = text.split(whereSeparator: \.isWhitespace)
    return !words.isEmpty && words.allSatisfy { $0.count >= 3 && $0.allSatisfy(\.isNumber) }
      ? words : nil
  }

  private static func withoutNestedNumbers(_ row: [(CGRect, String)]) -> [(CGRect, String)] {
    var kept: [(CGRect, String)] = []
    for (bounds, text) in row.sorted(by: { $0.0.width > $1.0.width }) {
      if let groups = numberGroups(text), kept.contains(where: { whole in
        let overlap = whole.0.intersection(bounds)
        guard overlap.width >= bounds.width * 0.8, overlap.height >= bounds.height * 0.65,
          let tokens = numberGroups(whole.1), tokens.count >= groups.count else { return false }
        return (0...(tokens.count - groups.count)).contains { start in
          tokens.dropFirst(start).prefix(groups.count).elementsEqual(groups)
        }
      }) { continue }
      kept.append((bounds, text))
    }
    return kept
  }

  private static func removingOverlap(left: String, right: String, fraction: CGFloat) -> String {
    // Only collapse identical groups when their observations also overlap.
    guard let a = numberGroups(left), let b = numberGroups(right) else { return right }
    for count in stride(from: min(a.count, b.count), through: 1, by: -1) {
      let prefix = b.prefix(count)
      let expected = CGFloat(prefix.joined(separator: " ").count) / CGFloat(right.count)
      if fraction >= expected * 0.65, a.suffix(count).elementsEqual(prefix) {
        return b.dropFirst(count).joined(separator: " ")
      }
    }
    return right
  }
}
