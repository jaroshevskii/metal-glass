import SwiftUI
import simd

/// A soft rectangular lamp.
struct Light {
  var center, u, v, color: SIMD4<Float>

  init(at position: SIMD3<Float>, aim: SIMD3<Float> = .zero, half size: SIMD2<Float>, color: SIMD3<Float>, edge: Float = 0) {
    let normal = simd_normalize(aim - position)
    let across = simd_normalize(simd_cross(SIMD3<Float>(0, 0.001, 1), normal))
    center = SIMD4(position, 0)
    u = SIMD4(across * size.x, 0)
    v = SIMD4(simd_cross(normal, across) * size.y, 0)
    self.color = SIMD4(color, edge)
  }
}

/// Everything the renderer needs to know about one moment.
struct Shot {
  enum Object: UInt32 { case ring, disc, dates, building }

  var object: Object
  var eye: SIMD3<Float>
  var target: SIMD3<Float>
  var focus: SIMD3<Float>
  var fieldOfView: Float = 41
  var aperture: Float = 0.2
  /// Moves the picture up without turning the camera, in halves of its width. Leaves room below.
  var shift: Float = 0
  var exposure: Float = 1.45
  var lights: [Light]
  /// Numbers that only this object understands. The shader says what they mean.
  var values: [SIMD4<Float>] = []
  /// Paths for every pixel. Nil: as many as the command asks for, and then the denoiser.
  var paths: Int?
  /// For a test: everything around the glass shines with 1 and the glass absorbs nothing. Every pixel must then be 1.
  var furnace = false
}

/// A scene is a function of time. The same time always gives the same picture.
struct Scene {
  var size: SIMD2<Int>
  var length: Double = 0
  var shot: @Sendable (Double) -> Shot
}

// MARK: Movement

/// Slow, fast, slow, from 0 to 1.
func glide(_ time: Double, from start: Double, for duration: Double) -> Float {
  let u = min(1, max(0, (time - start) / duration))
  return Float(u * u * u * (u * (u * 6 - 15) + 10))
}

/// The value of a SwiftUI spring that starts at `start`.
func spring(_ time: Double, from start: Double, duration: Double = 0.9, bounce: Double = 0.15) -> Float {
  time <= start ? 0 : Float(Spring(duration: duration, bounce: bounce).value(target: 1.0, time: time - start))
}

/// A camera that moves around a point: angles in degrees, 0 is the front.
struct Orbit {
  var target: SIMD3<Float>
  var turn, height, distance: Float

  var eye: SIMD3<Float> {
    let a = turn * .pi / 180, b = height * .pi / 180
    return target + distance * SIMD3(sin(a) * cos(b), -cos(a) * cos(b), sin(b))
  }

  /// Moves to another place, slow at both ends. Two moves may overlap: the second one takes over softly.
  func then(_ next: Orbit, at start: Double, for duration: Double, _ time: Double) -> Orbit {
    let t = glide(time, from: start, for: duration)
    return Orbit(
      target: target + (next.target - target) * t, turn: turn + (next.turn - turn) * t, height: height + (next.height - height) * t,
      distance: distance + (next.distance - distance) * t)
  }
}
