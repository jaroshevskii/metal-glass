import Foundation

/// What the command line asks for. Everything is checked here, before any work starts.
enum Command: Equatable {
  struct Look: Equatable {
    var width, height: Int?
    var paths = 256
    var raw = false, centered = false
  }

  case still(scene: String, file: String, time: Double, Look)
  case frames(scene: String, folder: String, from: Double, to: Double, fps: Int, Look)
  case movie(folder: String, file: String, fps: Int)
  case help

  static let manual = """
    glass still SCENE OUT.png [--at SECONDS] [--width PIXELS] [--height PIXELS] [--paths N] [--raw] [--centered]
    glass frames SCENE FOLDER [--from SECONDS] [--to SECONDS] [--fps N] [--width PIXELS] [--height PIXELS] [--paths N] [--raw] [--centered]
    glass movie FOLDER OUT.mov [--fps N]

    Scenes: \(Scene.all.keys.sorted().joined(separator: ", ")). Only \(moving.joined(separator: " and ")) move.
    Open Image Denoise cleans the pictures if it is installed. --raw leaves the noise in.
    --centered ignores the room that a scene leaves for captions.
    frames keeps the pictures that are already in the folder, so use a new folder for another size or --fps. movie needs all of them, from 00000.png on.
    """

  private static var moving: [String] { Scene.all.filter { $0.value.length > 0 }.keys.sorted() }

  init(_ arguments: [String]) throws {
    guard let name = arguments.first, name != "help", name != "--help" else { self = .help; return }
    let numbers: Set<String>
    switch name {
    case "still": numbers = ["at", "width", "height", "paths"]
    case "frames": numbers = ["from", "to", "fps", "width", "height", "paths"]
    case "movie": numbers = ["fps"]
    default: throw Failure("There is no command called \(name).")
    }

    var places: [String] = [], values: [String: Double] = [:], look = Look(), rest = arguments.dropFirst()
    while let word = rest.popFirst() {
      switch word {
      case "--raw" where name != "movie": look.raw = true
      case "--centered" where name != "movie": look.centered = true
      case let word where word.hasPrefix("--"):
        let option = String(word.dropFirst(2))
        guard numbers.contains(option) else { throw Failure("\(name) has no option \(word).") }
        guard let value = rest.popFirst().flatMap(Double.init), value.isFinite else { throw Failure("\(word) needs a number.") }
        values[option] = value
      default: places.append(word)
      }
    }
    guard places.count == 2 else { throw Failure("\(name) needs two names, for example: \(Self.example[name]!)") }

    func whole(_ option: String, in range: ClosedRange<Int>) throws -> Int? {
      guard let value = values[option] else { return nil }
      guard let number = Int(exactly: value), range.contains(number) else {
        throw Failure("--\(option) must be a whole number from \(range.lowerBound) to \(range.upperBound).")
      }
      return number
    }
    let fps = try whole("fps", in: 1...240) ?? 60
    if name == "movie" { self = .movie(folder: places[0], file: places[1], fps: fps); return }

    guard let scene = Scene.all[places[0]] else { throw Failure("There is no scene called \(places[0]).") }
    look.width = try whole("width", in: 1...16384)
    look.height = try whole("height", in: 1...16384)
    look.paths = try whole("paths", in: 1...65536) ?? look.paths
    if name == "still" {
      let time = values["at"] ?? 0
      guard 0...3600 ~= time else { throw Failure("--at must be between 0 and 3600 seconds.") }
      self = .still(scene: places[0], file: places[1], time: time, look)
    } else {
      guard scene.length > 0 else { throw Failure("\(places[0]) does not move. Use still.") }
      let from = values["from"] ?? 0, to = values["to"] ?? scene.length
      guard 0 <= from, from < to, to <= scene.length else { throw Failure("--from and --to must be between 0 and \(scene.length) seconds.") }
      self = .frames(scene: places[0], folder: places[1], from: from, to: to, fps: fps, look)
    }
  }

  private static let example = [
    "still": "glass still ring ring.png", "frames": "glass frames dates frames", "movie": "glass movie frames dates.mov",
  ]
}
