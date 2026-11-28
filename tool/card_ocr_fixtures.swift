import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// These are OCR fixtures, not card artwork shipped with the app.
private struct Sample: Encodable {
  struct Observation: Encodable {
    let bounds: CGRect
    let text: String
  }
  let name: String
  let number: String?
  let expiry: String?
  let holder: String?
  let checksum: Bool?
  let lines: [String]
  let observations: [Observation]
}

private enum Style {
  case printed, back, embossed, glare, rotated, spaced, invalid, masked, decoratedFront, decoratedBack
}

private enum FixtureError: Error { case renderFailed, encodingFailed, loadingFailed }

@main
struct CardOCRFixtures {
  static func main() throws {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let cases: [(String, Style, Int, Int)] = [
      ("printed-front", .printed, 16, 1),
      ("magnetic-stripe-back", .back, 16, 2),
      ("embossed-front", .embossed, 16, 3),
      ("glossy-angled-front", .glare, 16, 4),
      ("sideways-jpeg", .rotated, 15, 5),
      ("spaced-19-digit-front", .spaced, 19, 6),
      ("invalid-checksum", .invalid, 16, 7),
      ("masked-back", .masked, 16, 8),
      ("decorated-front-with-holder-and-phone", .decoratedFront, 16, 2),
      ("decorated-back-with-unlabelled-holder", .decoratedBack, 16, 4),
    ]
    let results = try cases.map { name, style, length, seed in
      let number = testNumber(length: length, seed: seed, valid: style != .invalid)
      let expiry = style == .masked ? nil : "09/32"
      let hasHolder = style == .printed || style == .decoratedFront || style == .decoratedBack
      let holder = hasHolder ? "ALEX EXAMPLE" : nil
      let card = try render(style: style, number: number, expiry: expiry, holder: holder)
      let sideways = style == .rotated
      let image = sideways ? try quarterTurn(card) : card
      let data = try encode(image, sideways: sideways)
      let url = folder.appendingPathComponent(name + (sideways ? ".jpg" : ".png"))
      try data.write(to: url)
      guard let upright = CardOCR.uprightImage(data) else { throw FixtureError.loadingFailed }
      var observations: [Sample.Observation] = []
      let lines = try CardOCR.recognize(upright) { boxes in
        observations = boxes.map { Sample.Observation(bounds: $0.0, text: $0.1) }
      }
      return Sample(
        name: name, number: style == .masked ? nil : number, expiry: expiry,
        holder: holder, checksum: style == .masked ? nil : style != .invalid,
        lines: lines, observations: observations
      )
    }
    try JSONEncoder().encode(results).write(to: folder.appendingPathComponent("results.json"))
  }

  private static func testNumber(length: Int, seed: Int, valid: Bool) -> String {
    // A zero IIN keeps every generated value synthetic. No literal PAN is stored.
    let digits = [0, 0, 0, 0, 0, 0] + (6..<(length - 1)).map { (seed + 3 * $0) % 10 }
    let sum = digits.reversed().enumerated().reduce(0) { total, pair in
      let product = pair.element * (pair.offset.isMultiple(of: 2) ? 2 : 1)
      return total + (product > 9 ? product - 9 : product)
    }
    let check = (10 - sum % 10 + (valid ? 0 : 1)) % 10
    return (digits + [check]).map(String.init).joined()
  }

  private static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat,
    _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
  }

  private static func context(width: Int, height: Int) throws -> CGContext {
    guard let context = CGContext(data: nil, width: width, height: height,
      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw FixtureError.renderFailed }
    return context
  }

  private static func text(_ value: String, at point: CGPoint, size: CGFloat,
    ink: CGColor, in canvas: CGContext) {
    let font = CTFontCreateWithName("Menlo-Bold" as CFString, size, nil)
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
    ]
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: value, attributes: attributes)
    )
    canvas.textPosition = point
    CTLineDraw(line, canvas)
  }

  private static func render(style: Style, number: String, expiry: String?,
    holder: String?) throws -> CGImage {
    let canvas = try context(width: 1200, height: 820)
    canvas.setFillColor(color(0.15, 0.14, 0.13))
    canvas.fill(CGRect(x: 0, y: 0, width: 1200, height: 820))
    canvas.translateBy(x: 600, y: 410)
    if style == .glare { canvas.rotate(by: 0.085) }
    canvas.translateBy(x: -500, y: -315)
    let card = CGRect(x: 0, y: 0, width: 1000, height: 630)
    canvas.addPath(CGPath(roundedRect: card, cornerWidth: 38, cornerHeight: 38, transform: nil))
    canvas.clip()
    let back = style == .back || style == .masked || style == .decoratedBack
    let decorated = style == .decoratedFront || style == .decoratedBack
    let darkInk = color(0.09, 0.10, 0.12)
    let ink = back ? darkInk : color(0.98, 0.97, 0.92)
    canvas.setFillColor(back ? color(0.87, 0.88, 0.85) : color(0.10, 0.18, 0.30))
    canvas.fill(card)
    if back {
      canvas.setFillColor(darkInk)
      canvas.fill(CGRect(x: 0, y: 435, width: 1000, height: 106))
      canvas.setFillColor(color(0.97, 0.97, 0.94))
      canvas.fill(CGRect(x: 62, y: 329, width: 852, height: 65))
      text("SECURITY CODE  " + String(repeating: "8", count: 3),
        at: CGPoint(x: 82, y: 350), size: 27, ink: ink, in: canvas)
    } else {
      if style == .glare, let glare = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [color(1, 1, 1, 0), color(1, 1, 1, 0.24), color(1, 1, 1, 0)] as CFArray,
        locations: [0, 0.49, 1]
      ) {
        canvas.drawLinearGradient(glare, start: CGPoint(x: 80, y: 20),
          end: CGPoint(x: 630, y: 570), options: [])
      }
      text("INFOBOX TEST", at: CGPoint(x: 68, y: 514), size: 37, ink: ink, in: canvas)
    }
    let groups = stride(from: 0, to: number.count, by: 4).map { start in
      String(number.dropFirst(start).prefix(4))
    }
    let pan = style == .masked
      ? "\u{2022}\u{2022}\u{2022}\u{2022} \u{2022}\u{2022}\u{2022}\u{2022} " + String(number.suffix(4))
      : groups.joined(separator: " ")
    let baseline: CGFloat = back ? 225 : 311
    if style == .embossed {
      text(pan, at: CGPoint(x: 72, y: baseline - 4), size: 52, ink: darkInk, in: canvas)
    }
    text(pan, at: CGPoint(x: 68, y: baseline), size: 52, ink: ink, in: canvas)
    if let expiry = expiry {
      let sameRow = back
      text(sameRow ? expiry : "EXP " + expiry,
        at: CGPoint(x: sameRow ? 756 : 68, y: sameRow ? baseline : 203),
        size: sameRow ? 40 : 36, ink: ink, in: canvas)
    }
    if let holder = holder {
      if decorated {
        if !back {
          text("WORLD DEBIT", at: CGPoint(x: 68, y: 146), size: 28, ink: ink, in: canvas)
        }
        text(holder, at: CGPoint(x: 68, y: 90), size: 38, ink: ink, in: canvas)
        let phone = testNumber(length: 13, seed: 9, valid: true)
        text("CUSTOMER SERVICE " + phone, at: CGPoint(x: 68, y: 35), size: 27, ink: ink, in: canvas)
      } else {
        text("CARDHOLDER", at: CGPoint(x: 68, y: 114), size: 24, ink: ink, in: canvas)
        text(holder, at: CGPoint(x: 68, y: 67), size: 38, ink: ink, in: canvas)
      }
    }
    guard let image = canvas.makeImage() else { throw FixtureError.renderFailed }
    return image
  }

  private static func quarterTurn(_ image: CGImage) throws -> CGImage {
    let canvas = try context(width: image.height, height: image.width)
    canvas.translateBy(x: CGFloat(image.height), y: 0)
    canvas.rotate(by: .pi / 2)
    canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let rotated = canvas.makeImage() else { throw FixtureError.renderFailed }
    return rotated
  }

  private static func encode(_ image: CGImage, sideways: Bool) throws -> Data {
    let data = NSMutableData()
    let type = (sideways ? UTType.jpeg : UTType.png).identifier as CFString
    guard let destination = CGImageDestinationCreateWithData(data, type, 1, nil)
      else { throw FixtureError.encodingFailed }
    let options: [CFString: Any] = sideways ? [
      kCGImagePropertyOrientation: 6,
      kCGImageDestinationLossyCompressionQuality: 0.87,
    ] : [:]
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw FixtureError.encodingFailed }
    return data as Data
  }
}
