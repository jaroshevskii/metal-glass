import AVFoundation
import Testing
import simd

@testable import glass

@Suite struct DatesScene {
  let scene = Scene.dates

  @Test func aDecadeIsTenTimesAsLongAsAYear() {
    let values = scene.shot(8.4).values
    #expect(abs(values[1].y / values[0].y - 10) < 0.05)
    #expect(abs(values[0].x - values[0].y - Table.position(of: 1908)) < 0.01, "the first block starts where 1908 starts")
    #expect(abs(values[1].x - values[1].y - Table.position(of: 1910)) < 0.05, "the second block starts where 1910 starts")
  }

  @Test func bothDatesShrinkToOneDayAndComeBack() {
    let day = scene.shot(11).values, after = scene.shot(16.5).values
    #expect(abs(day[0].y - day[1].y) < 0.01, "a spring comes very close to its target, never exactly there")
    #expect(day[0].y < scene.shot(8.4).values[0].y / 3)
    #expect(abs(after[1].y / after[0].y - 10) < 0.05)
  }
}

/// One after another: every one of these keeps the GPU busy.
@Suite(.serialized) struct Drawing {}

extension Drawing {
  @Suite struct Pictures {
    let renderer: Renderer
    init() async throws { renderer = try await Renderer() }

    func light(_ scene: Scene, at time: Double, paths: Int = 16) throws -> [Float] {
      try renderer.render(scene, at: time, width: 90, height: 160, paths: paths).light
    }

    func mean(_ light: [Float]) -> SIMD3<Float> {
      stride(from: 0, to: light.count, by: 3).reduce(SIMD3<Float>.zero) { $0 + SIMD3(light[$1], light[$1 + 1], light[$1 + 2]) }
        / Float(light.count / 3)
    }

    /// How far red and blue are apart, compared with all light.
    func colourfulness(_ light: [Float]) -> Float {
      stride(from: 0, to: light.count, by: 3).reduce(0) { $0 + abs(light[$1] - light[$1 + 2]) } / light.reduce(0, +)
    }

    @Test func theSameTimeGivesTheSamePicture() throws {
      #expect(try light(.dates, at: 4) == light(.dates, at: 4))
    }

    @Test func theWindowsTurnOn() throws {
      let dark = try light(.building, at: 0).reduce(0, +), lit = try light(.building, at: 3).reduce(0, +)
      #expect(lit > dark * 1.5)
    }

    @Test func morePathsGiveLessNoise() throws {
      let best = try light(.dates, at: 8, paths: 1024)
      func error(_ paths: Int) throws -> Float { zip(try light(.dates, at: 8, paths: paths), best).reduce(0) { $0 + abs($1.0 - $1.1) } }
      #expect(try error(128) < error(8) / 2)
    }

    @Test func everyPixelIsANumber() throws {
      for (name, scene) in Scene.all {
        let light = try renderer.render(scene, at: 1, width: 90, height: 60, paths: 16).light
        #expect(light.allSatisfy { $0.isFinite && $0 >= 0 }, "\(name)")
      }
    }

    /// The classic check of a path tracer. In a furnace that shines with 1 everywhere, clear glass cannot be seen.
    @Test(arguments: ["ring", "disc", "dates", "building"]) func glassDisappearsInAFurnace(name: String) throws {
      var scene = Scene.all[name]!
      let shot = scene.shot
      scene.shot = {
        var furnace = shot($0)
        furnace.furnace = true
        return furnace
      }
      let mean = mean(try light(scene, at: 4, paths: 64))
      #expect(abs(mean - 1).max() < 0.03, "\(name): \(mean)")
    }

    static let checked: [(String, Double, SIMD3<Float>)] = [
      ("ring", 0, [0.01250, 0.00602, 0.01257]), ("dates", 8.4, [0.03164, 0.02319, 0.01761]),
      ("building", 2.3, [0.01989, 0.00988, 0.02378]),
    ]

    /// Values from the checked version. A small mistake in the light, for example in Fresnel or in the roulette, moves them.
    @Test(arguments: checked) func theLightStaysAsItWas(name: String, time: Double, expected: SIMD3<Float>) throws {
      let ratio = mean(try light(Scene.all[name]!, at: time, paths: 512)) / expected
      #expect(abs(ratio - 1).max() < 0.03, "\(name): \(ratio)")
    }

    @Test func whiteLightSplitsIntoColours() throws {
      #expect(colourfulness(try light(.building, at: 18, paths: 512)) > 0.1)
    }

    @Test func aBlueAndAnAmberBlockAbsorbLight() throws {
      #expect(colourfulness(try light(.dates, at: 8.4, paths: 64)) > 0.25)
    }

    @Test func movementIsBlurred() throws {
      let sharp = try renderer.render(.dates, at: 5, width: 90, height: 160, paths: 16).light
      let blurred = try renderer.render(.dates, at: 5, width: 90, height: 160, paths: 16, shutter: 0.1).light
      #expect(sharp != blurred)
    }

    @Test func aCutIsNeverBlurred() throws {
      let cut = 12.35
      for time in [cut, cut - 0.001] {
        let sharp = try renderer.render(.building, at: time, width: 90, height: 160, paths: 16).light
        let blurred = try renderer.render(.building, at: time, width: 90, height: 160, paths: 16, shutter: 0.02).light
        let difference = zip(sharp, blurred).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } / sharp.reduce(0, +)
        #expect(difference < 0.3, "\(time): \(difference)")
      }
    }

    @Test(.enabled(if: Denoiser() != nil)) func theDenoiserRemovesNoiseAndKeepsTheBrightness() throws {
      let best = try renderer.render(.dates, at: 8, width: 270, height: 480, paths: 1024).light
      var frame = try renderer.render(.dates, at: 8, width: 270, height: 480, paths: 16)
      func error() -> Float { zip(frame.light, best).reduce(0) { $0 + abs($1.0 - $1.1) } }
      let light = frame.light.reduce(0, +), noise = error()
      try #require(Denoiser()).clean(&frame)
      #expect(error() < noise * 0.7)
      #expect(abs(frame.light.reduce(0, +) / light - 1) < 0.05)
    }
  }

}

@Suite struct Commands {
  @Test func aCommandIsRead() throws {
    var look = Command.Look()
    look.width = 540
    look.paths = 64
    look.raw = true
    #expect(
      try Command(["still", "ring", "a.png", "--width", "540", "--paths", "64", "--raw"]) == .still(scene: "ring", file: "a.png", time: 0, look))
    #expect(try Command(["movie", "in", "out.mov", "--fps", "30"]) == .movie(folder: "in", file: "out.mov", fps: 30))
    #expect(try Command([]) == .help)
  }

  @Test(arguments: [
    "draw ring a.png", "still nothing a.png", "still ring", "still ring --width 60", "still ring a.png --widht 60", "still ring a.png --width",
    "still ring a.png --width 0", "still ring a.png --width 20000", "still ring a.png --width nan", "still ring a.png --paths 0",
    "still ring a.png --paths -1", "still ring a.png --at 1e30", "frames ring out", "frames dates out --fps 0", "frames dates out --from 3 --to 2",
    "movie in out.mov --fps -5",
    "movie in out.mov --raw",
  ]) func aMistakeIsNamed(line: String) {
    #expect(throws: Failure.self) { try Command(line.split(separator: " ").map(String.init)) }
  }
}

extension Drawing {
  @Suite struct Films {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    func frames(_ options: String) async throws {
      try await Studio().run(Command(["frames", "dates", folder.path] + options.split(separator: " ").map(String.init)))
    }

    @Test func aStoppedRenderGoesOnAndBecomesAFilm() async throws {
      defer { try? FileManager.default.removeItem(at: folder) }
      try await frames("--to 0.5 --fps 10 --width 54 --paths 1 --raw")
      let kept = folder.appending(path: "00000.png"), mark = Date(timeIntervalSince1970: 1)
      try FileManager.default.setAttributes([.modificationDate: mark], ofItemAtPath: kept.path)
      try await frames("--to 1 --fps 10 --width 54 --paths 1 --raw")
      #expect(try FileManager.default.attributesOfItem(atPath: kept.path)[.modificationDate] as? Date == mark)

      let film = folder.appending(path: "film.mov")
      try await Movie.join(folder, to: film, framesPerSecond: 10)
      #expect(try await AVURLAsset(url: film).load(.duration).seconds == 1)
    }

    @Test func picturesOfTwoSizesAreNotAFilm() async throws {
      defer { try? FileManager.default.removeItem(at: folder) }
      try await frames("--to 0.2 --fps 10 --width 54 --paths 1 --raw")
      await #expect(throws: Failure.self) { try await frames("--to 0.4 --fps 10 --width 54 --height 400 --paths 1 --raw") }
      let taller = folder.appending(path: "00002.png").path
      try await Studio().run(Command(["still", "dates", taller, "--width", "54", "--height", "400", "--paths", "1", "--raw"]))
      let film = folder.appending(path: "film.mov")
      await #expect(throws: Failure.self) { try await Movie.join(folder, to: film, framesPerSecond: 10) }
      #expect(!FileManager.default.fileExists(atPath: film.path), "half a film must not stay")
    }
  }
}
