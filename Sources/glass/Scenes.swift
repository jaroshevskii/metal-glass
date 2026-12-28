import simd

extension Scene {
  static let all: [String: Scene] = [
    "ring": still(3, .ring, Orbit(target: [-8.6, 0, 1], turn: 5.2, height: 19.4, distance: 36.2), focus: [4, -10, 2]),
    "disc": still(4, .disc, Orbit(target: [-8, 0, 0], turn: 0, height: 19.3, distance: 63.6), focus: [0, -13, 1]),
    "ring-tall": still(0.8, .ring, Orbit(target: [-5.2, -3, 1.2], turn: 4, height: 21, distance: 24), focus: [-6, -9, 2.5]),
    "disc-tall": still(0.8, .disc, Orbit(target: [0, 0, 0], turn: -16, height: 42, distance: 44), focus: [0, -11, 1]),
    "dates": dates,
    "building": building,
  ]

  /// Orange from the left, blue from the right.
  static let evening = [
    Light(at: [-30, 34, 26], half: [6, 26], color: [12, 3.6, 1.1], edge: 0.6),
    Light(at: [34, 20, 20], half: [6, 24], color: [1.3, 1.7, 14], edge: 0.6),
    Light(at: [10, 60, 9], aim: [0, 0, 2], half: [26, 1.6], color: [0.8, 1.0, 5.5], edge: 0.3),
  ]

  static func still(_ aspect: Double, _ object: Shot.Object, _ orbit: Orbit, focus: SIMD3<Float>) -> Scene {
    Scene(size: [1500, Int(1500 / aspect)]) { _ in
      Shot(object: object, eye: orbit.eye, target: orbit.target, focus: focus, lights: evening)
    }
  }

  // MARK: Two dates

  /// Two dates for one photo. The length of a block is the time in which the photo may have been taken.
  static let dates = Scene(size: [1080, 1920], length: 17) { time in
    let year = (from: Float(1908), to: Float(1909)), decade = (from: Float(1910), to: Float(1920))
    let day: Float = 0.17

    // The first block starts wide and settles on one year. Later both are squeezed to a day and let go again.
    let known = spring(time, from: 2.6, duration: 0.8, bounce: 0.2)
    let squeezed = spring(time, from: 9.95, duration: 0.5, bounce: 0) - spring(time, from: 13.8, duration: 1.0, bounce: 0.2)
    let stretched = spring(time, from: 6.25, duration: 1.1, bounce: 0.15)
    func block(_ span: (from: Float, to: Float), half: Float, middle: Float, up: Float = 0) -> SIMD4<Float> {
      let full = SIMD2(Table.position(of: Double(span.from)), Table.position(of: Double(span.to)))
      let center = (full.x + full.y) / 2, size = (full.y - full.x) / 2 * half
      return SIMD4(center + middle, max(day, size + (day - size) * squeezed), up, 0)
    }
    let wide = 1 + 7 * (1 - known), start = 0.1 + 0.9 * stretched
    // The second block falls and lands at 5.3. While it stands for a day, it looks for its place.
    let fall = Float(max(0, 5.3 - time)), high = 60 * fall * fall, up = high > 20 ? 30 : high  // out of the picture
    let guess = glide(time, from: 11.3, for: 0.5) * 4.2 - glide(time, from: 11.9, for: 0.5) * 7.6 + glide(time, from: 12.5, for: 0.5) * 3.4

    let camera = Orbit(target: [-5.2, 0, 1.2], turn: -44, height: 17, distance: 20)
      .then(Orbit(target: [-5.2, 0, 1.2], turn: -30, height: 23, distance: 15.5), at: 0, for: 4.8, time)
      .then(Orbit(target: [1.2, 0, 0.8], turn: -36, height: 25, distance: 29), at: 4.7, for: 2.8, time)
      .then(Orbit(target: [1.6, 0, 1.0], turn: -22, height: 27, distance: 27), at: 8.6, for: 3.6, time)
      .then(Orbit(target: [0.6, 0, 0.8], turn: -46, height: 17, distance: 26), at: 13.0, for: 3.8, time)
    return Shot(
      object: .dates, eye: camera.eye, target: camera.target, focus: camera.target - [0, 2, 0], aperture: 0.12, shift: 0.42, exposure: 1.75,
      lights: [
        Light(at: [-26, 34, 26], half: [7, 26], color: [7, 6.8, 6.5], edge: 0.6),
        Light(at: [34, 24, 20], half: [4, 24], color: [6, 6.2, 6.7], edge: 0.6),
        Light(at: [0, 46, 7], aim: [0, 0, 2], half: [30, 2.5], color: [5, 5, 5], edge: 0.2),
      ],
      values: [
        block(year, half: wide, middle: 0), block(decade, half: start, middle: guess - 6.75 * (1 - stretched), up: up), [0.32, 0, 0, 0],
      ])
  }

  // MARK: A building at dusk

  static let building = Scene(size: [1080, 1920], length: 19.3) { time in
    if time >= 12.35 { return split(time) }
    let camera = Orbit(target: [0, 0, 0.5], turn: -34, height: 40, distance: 41)
      .then(Orbit(target: [-5, -8.5, 0.8], turn: 34, height: 17, distance: 16), at: 0, for: 7.4, time)
      .then(Orbit(target: [-4, -9.5, 0.8], turn: 46, height: 21, distance: 14), at: 5.8, for: 8, time)
    // One path for each pixel, then twice as many again and again. These pictures stay as they are.
    let paths: Int? =
      switch time {
      case 8.0..<10.35: 1
      case 10.35..<11.7: 1 << (1 + Int((time - 10.35) / 0.15))
      default: nil
      }
    return Shot(
      object: .building, eye: camera.eye, target: camera.target, focus: camera.target - [0, 3, 0], aperture: 0.08, shift: 0.42, exposure: 1.4,
      lights: [
        Light(at: [34, 74, 32], half: [52, 24], color: [0.05, 0.075, 0.46]),
        Light(at: [34, 20, 20], half: [10, 20], color: [0.5, 0.7, 4.5], edge: 0.2),
        Light(at: [-34, 20, 22], half: [9, 24], color: [0.10, 0.16, 0.95]),
      ],
      values: [[glide(time, from: -1.6, for: 4.4), 1, 0, 0]], paths: paths)
  }

  /// The edge of a thick ring in white light: here the colours come only from the refraction.
  static func split(_ time: Double) -> Shot {
    let camera = Orbit(target: [-8, -8, 1.4], turn: -3, height: 21, distance: 11.5)
      .then(Orbit(target: [-8, -8, 1.4], turn: 8, height: 25, distance: 7.5), at: 11.4, for: 9, time)
    return Shot(
      object: .ring, eye: camera.eye, target: camera.target, focus: [-8.4, -9.2, 1.8], aperture: 0.08, shift: 0.42, exposure: 1.5,
      lights: [
        Light(at: [-30, 34, 26], half: [5, 26], color: [7, 6.8, 6.5], edge: 0.6),
        Light(at: [34, 20, 20], half: [2.5, 24], color: [6, 6.2, 6.7], edge: 0.6),
        Light(at: [-6, 48, 7], aim: [0, 0, 2], half: [20, 0.8], color: [5, 5, 5], edge: 0.2),
      ])
  }
}
