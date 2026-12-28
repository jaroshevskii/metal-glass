import AppKit

/// The scale on the table: a line for every year and a number for every fifth one.
enum Table {
  static let firstYear = 1892, unitsPerYear = 1.5, size = CGSize(width: 60, height: 15)

  /// Where a year starts on the table.
  static func position(of year: Double) -> Float { Float((year - Double(firstYear)) * unitsPerYear - size.width / 2) }

  static func scale() throws -> CGImage {
    let k = 128.0, width = Int(size.width * k), height = Int(size.height * k)
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw Failure("No memory for the scale on the table.") }
    context.setFillColor(.black)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for i in 0...Int(size.width / unitsPerYear) {
      let year = firstYear + i, long = year.isMultiple(of: 5), x = Double(i) * unitsPerYear * k
      context.setFillColor(gray: long ? 0.95 : 0.5, alpha: 1)
      let top = (size.height / 2 - 3.2) * k, length = (long ? 1.1 : 0.55) * k, line = (long ? 0.07 : 0.05) * k
      context.fill(CGRect(x: x - line / 2, y: top - length, width: line, height: length))
      guard long else { continue }
      let label = NSAttributedString(
        string: "\(year)",
        attributes: [.font: NSFont.systemFont(ofSize: 1.25 * k, weight: .semibold), .foregroundColor: NSColor(white: 0.95, alpha: 1)])
      label.draw(at: CGPoint(x: x - label.size().width / 2, y: top - length - 1.7 * k))
    }
    guard let image = context.makeImage() else { throw Failure("The scale on the table was not drawn.") }
    return image
  }
}
