import AppKit
import Metal
import MetalKit
import simd

struct Failure: Error, CustomStringConvertible {
  var description: String
  init(_ description: String) { self.description = description }
}

/// The light that arrived at every pixel, before it becomes a picture. Three floats for each pixel.
struct Frame {
  var width, height: Int
  var light, albedo, normal: [Float]
  var exposure: Float
}

final class Renderer {
  private struct Camera {
    var eye, right, up, forward, lens: SIMD4<Float>
    var frame, scene: SIMD4<UInt32>
    var values: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
  }

  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let pipeline: MTLComputePipelineState
  private let table: MTLTexture

  init() async throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw Failure("This Mac has no Metal device.") }
    self.device = device
    self.queue = queue
    guard let source = Bundle.module.url(forResource: "Trace", withExtension: "metal") else { throw Failure("Trace.metal is missing.") }
    let library = try await device.makeLibrary(source: String(contentsOf: source, encoding: .utf8), options: nil)
    guard let trace = library.makeFunction(name: "trace") else { throw Failure("Trace.metal has no function called trace.") }
    pipeline = try await device.makeComputePipelineState(function: trace)
    table = try await MTKTextureLoader(device: device).newTexture(
      cgImage: Table.scale(), options: [.SRGB: true, .origin: MTKTextureLoader.Origin.topLeft])
  }

  /// `shutter`: how long the film sees the light, in seconds. Every pass gets its own moment, and that is the motion blur.
  func render(_ scene: Scene, at time: Double, width: Int, height: Int, paths: Int, shutter: Double = 0) throws -> Frame {
    let now = scene.shot(time), paths = now.paths ?? paths, perPass = 4, passes = (paths + perPass - 1) / perPass
    guard paths > 0, (1...16384).contains(width), (1...16384).contains(height) else {
      throw Failure("Cannot draw \(width) x \(height) with \(paths) paths.")
    }
    let targets = try (0..<3).map { _ in try texture(width, height) }
    for pass in 0..<passes {
      var shot = scene.shot(time + shutter * ((Double(pass) + 0.5) / Double(passes) - 0.5))
      if shot.object != now.object { shot = now }  // a picture belongs to one side of a cut
      var camera = camera(
        shot, width: width, height: height, pass: pass, paths: min(perPass, paths - pass * perPass), seed: Int((time * 1000).rounded()))
      guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else {
        throw Failure("Metal gave no command buffer.")
      }
      encoder.setComputePipelineState(pipeline)
      for (i, target) in targets.enumerated() { encoder.setTexture(target, index: i) }
      encoder.setTexture(table, index: 3)
      encoder.setBytes(&camera, length: MemoryLayout<Camera>.stride, index: 0)
      encoder.setBytes(shot.lights, length: MemoryLayout<Light>.stride * shot.lights.count, index: 1)
      encoder.dispatchThreads(
        MTLSize(width: width, height: height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 8, depth: 1))
      encoder.endEncoding()
      commands.commit()
      commands.waitUntilCompleted()
      if let error = commands.error { throw error }
    }
    return Frame(
      width: width, height: height, light: average(targets[0]), albedo: average(targets[1]), normal: average(targets[2]), exposure: now.exposure)
  }

  private func camera(_ shot: Shot, width: Int, height: Int, pass: Int, paths: Int, seed: Int) -> Camera {
    let forward = simd_normalize(shot.target - shot.eye)
    let right = simd_normalize(simd_cross(forward, SIMD3(0, 0, 1)))
    let values = shot.values + Array(repeating: SIMD4<Float>.zero, count: 4 - shot.values.count)
    return Camera(
      eye: SIMD4(shot.eye, 0), right: SIMD4(right, 0), up: SIMD4(simd_cross(right, forward), 0), forward: SIMD4(forward, 0),
      lens: SIMD4(tan(shot.fieldOfView * .pi / 360), shot.aperture, simd_dot(shot.focus - shot.eye, forward), shot.shift),
      frame: SIMD4(UInt32(width), UInt32(height), UInt32(pass), UInt32(paths)),
      scene: SIMD4(shot.object.rawValue, UInt32(shot.lights.count), shot.furnace ? 1 : 0, UInt32(bitPattern: Int32(seed))),
      values: (values[0], values[1], values[2], values[3]))
  }

  private func texture(_ width: Int, _ height: Int) throws -> MTLTexture {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: width, height: height, mipmapped: false)
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: descriptor) else { throw Failure("No memory for a picture of \(width) x \(height).") }
    let empty = [Float](repeating: 0, count: width * height * 4)
    texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: empty, bytesPerRow: width * 16)
    return texture
  }

  /// The sum of all paths divided by their number, which is in the fourth channel.
  private func average(_ texture: MTLTexture) -> [Float] {
    let count = texture.width * texture.height
    var sum = [Float](repeating: 0, count: count * 4), out = [Float](repeating: 0, count: count * 3)
    texture.getBytes(&sum, bytesPerRow: texture.width * 16, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
    for i in 0..<count { for c in 0..<3 { out[i * 3 + c] = sum[i * 4 + c] / max(sum[i * 4 + 3], 1) } }
    return out
  }
}
