import Foundation

/// Intel Open Image Denoise, if it is installed (`brew install open-image-denoise`).
/// It is loaded while the program runs, so the program also builds and works without it.
/// One picture at a time: the caller waits for one before it starts the next.
final class Denoiser: @unchecked Sendable {
  private typealias Pointer = UnsafeMutableRawPointer
  private typealias NewDevice = @convention(c) (Int32) -> Pointer?
  private typealias One = @convention(c) (Pointer) -> Void
  private typealias NewFilter = @convention(c) (Pointer, UnsafePointer<CChar>) -> Pointer?
  private typealias SetImage = @convention(c) (Pointer, UnsafePointer<CChar>, Pointer, Int32, Int, Int, Int, Int, Int) -> Void
  private typealias SetBool = @convention(c) (Pointer, UnsafePointer<CChar>, Bool) -> Void
  private typealias GetError = @convention(c) (Pointer, UnsafeMutablePointer<UnsafePointer<CChar>?>) -> Int32

  private let device: Pointer
  private let releaseDevice, commitFilter, executeFilter, releaseFilter: One
  private let newFilter: NewFilter
  private let setImage: SetImage
  private let setBool: SetBool
  private let getError: GetError

  /// Nil if the library is missing or is an old version without one of these functions.
  init?() {
    let places = ["/opt/homebrew/lib/libOpenImageDenoise.dylib", "/usr/local/lib/libOpenImageDenoise.dylib"]
    guard let library = places.lazy.compactMap({ dlopen($0, RTLD_NOW) }).first else { return nil }
    func find<T>(_ name: String, _: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: T.self) } }
    guard let newDevice = find("oidnNewDevice", NewDevice.self), let commitDevice = find("oidnCommitDevice", One.self),
      let releaseDevice = find("oidnReleaseDevice", One.self), let newFilter = find("oidnNewFilter", NewFilter.self),
      let setImage = find("oidnSetSharedFilterImage", SetImage.self), let setBool = find("oidnSetFilterBool", SetBool.self),
      let commitFilter = find("oidnCommitFilter", One.self), let executeFilter = find("oidnExecuteFilter", One.self),
      let releaseFilter = find("oidnReleaseFilter", One.self), let getError = find("oidnGetDeviceError", GetError.self),
      let device = newDevice(0)
    else { return nil }
    commitDevice(device)
    self.device = device
    self.releaseDevice = releaseDevice
    self.newFilter = newFilter
    self.setImage = setImage
    self.setBool = setBool
    self.commitFilter = commitFilter
    self.executeFilter = executeFilter
    self.releaseFilter = releaseFilter
    self.getError = getError
  }

  deinit { releaseDevice(device) }

  func clean(_ frame: inout Frame) throws {
    guard let filter = newFilter(device, "RT") else { throw Failure("Open Image Denoise gave no filter.") }
    defer { releaseFilter(filter) }
    let float3: Int32 = 3, width = frame.width, height = frame.height
    var output = [Float](repeating: 0, count: frame.light.count)
    frame.light.withUnsafeMutableBytes { light in
      frame.albedo.withUnsafeMutableBytes { albedo in
        frame.normal.withUnsafeMutableBytes { normal in
          output.withUnsafeMutableBytes { out in
            for (name, buffer) in [("color", light), ("albedo", albedo), ("normal", normal), ("output", out)] {
              setImage(filter, name, buffer.baseAddress!, float3, width, height, 0, 0, 0)
            }
            setBool(filter, "hdr", true)
            commitFilter(filter)
            executeFilter(filter)
          }
        }
      }
    }
    var message: UnsafePointer<CChar>?
    guard getError(device, &message) == 0 else {
      throw Failure("Open Image Denoise: " + (message.map { String(cString: $0) } ?? "unknown error"))
    }
    frame.light = output
  }
}
