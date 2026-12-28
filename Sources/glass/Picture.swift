import AVFoundation
import AppKit

extension Frame {
  /// Exposure, a soft shoulder for bright places, sRGB and a little noise against bands in the dark.
  func picture() throws -> CGImage {
    var bytes = [UInt8](repeating: 255, count: width * height * 4), seed: UInt64 = 1
    func dither() -> Float {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Float(seed >> 40) / 16_777_216 - 0.5
    }
    for i in 0..<(width * height) {
      var c = SIMD3(light[i * 3], light[i * 3 + 1], light[i * 3 + 2]) * exposure
      let brightest = c.max()  // the shoulder works on the brightest channel, so colours keep their hue
      if brightest > 0.6 { c *= (0.6 + 0.4 * (1 - exp(-(brightest - 0.6) / 0.4))) / brightest }
      for j in 0..<3 {
        let s = c[j] <= 0.0031308 ? c[j] * 12.92 : 1.055 * pow(c[j], 1 / 2.4) - 0.055
        bytes[i * 4 + j] = UInt8(max(0, min(255, s * 255 + 0.5 + dither())))
      }
    }
    guard let data = CGDataProvider(data: Data(bytes) as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil, shouldInterpolate: false,
        intent: .defaultIntent)
    else { throw Failure("The picture was not made.") }
    return image
  }

  func write(to url: URL) throws {
    guard let png = NSBitmapImageRep(cgImage: try picture()).representation(using: .png, properties: [:]) else {
      throw Failure("The PNG was not made.")
    }
    try png.write(to: url, options: .atomic)
  }
}

enum Movie {
  /// Puts the pictures 00000.png, 00001.png and so on into one ProRes film.
  static func join(_ folder: URL, to url: URL, framesPerSecond: Int32) async throws {
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    guard let first = files.first, let size = NSImageRep(contentsOf: first) else { throw Failure("There are no pictures in \(folder.path).") }
    for (i, file) in files.enumerated() where Int(file.deletingPathExtension().lastPathComponent) != i { throw Failure("Picture \(i) is missing.") }
    if FileManager.default.fileExists(atPath: url.path) { throw Failure("\(url.path) is already there.") }
    do { try await write(files, width: size.pixelsWide, height: size.pixelsHigh, to: url, framesPerSecond: framesPerSecond) } catch {
      try? FileManager.default.removeItem(at: url)  // half a film is of no use, and the reason is thrown below
      throw error
    }
  }

  private static func write(_ files: [URL], width: Int, height: Int, to url: URL, framesPerSecond: Int32) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.proRes422HQ, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: [
          AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
          AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
      ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
      ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? Failure("The film did not start.") }
    writer.startSession(atSourceTime: .zero)
    for (i, file) in files.enumerated() {
      while !input.isReadyForMoreMediaData {
        guard writer.status == .writing else { throw writer.error ?? Failure("The film stopped at picture \(i).") }
        try await Task.sleep(for: .milliseconds(2))
      }
      try autoreleasepool {
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer,
          let image = NSBitmapImageRep(data: try Data(contentsOf: file))?.cgImage
        else { throw Failure("Picture \(i) cannot be read.") }
        guard image.width == width, image.height == height else {
          throw Failure("Picture \(i) is \(image.width) x \(image.height), the first one is \(width) x \(height).")
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard
          let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw Failure("Picture \(i) cannot be drawn.") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(i), timescale: framesPerSecond)) else {
          throw writer.error ?? Failure("Picture \(i) was not added.")
        }
      }
    }
    input.markAsFinished()
    await writer.finishWriting()
    if writer.status != .completed { throw writer.error ?? Failure("The film was not finished.") }
  }
}
