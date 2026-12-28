import AppKit

/// Does what a command asks for.
struct Studio {
  func run(_ command: Command) async throws {
    let started = Date()
    func seconds(_ digits: Int) -> String { String(format: "%.\(digits)f s", Date().timeIntervalSince(started)) }

    switch command {
    case .help: print(Command.manual)
    case .movie(let folder, let file, let fps):
      try await Movie.join(URL(filePath: folder), to: URL(filePath: file), framesPerSecond: Int32(fps))
    case .still(let name, let file, let time, let look):
      let scene = scene(name, look), denoiser = look.raw ? nil : Denoiser(), size = size(scene, look)
      let renderer = try await Renderer()
      var frame = try renderer.render(scene, at: time, width: size.x, height: size.y, paths: look.paths)
      if scene.shot(time).paths == nil { try denoiser?.clean(&frame) }
      try frame.write(to: URL(filePath: file))
      print("\(name): \(size.x) x \(size.y), \(seconds(1))")
    case .frames(let name, let folder, let from, let to, let fps, let look):
      let drawn = try await frames(scene(name, look), look, into: URL(filePath: folder), from: from, to: to, fps: fps)
      print("\(name): \(drawn) pictures, \(seconds(0))")
    }
  }

  /// A picture that is already there stays, so a stopped render goes on where it was.
  private func frames(_ scene: Scene, _ look: Command.Look, into folder: URL, from: Double, to: Double, fps: Int) async throws -> Int {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let size = size(scene, look)
    if let old = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "png" }),
      let picture = NSImageRep(contentsOf: old), picture.pixelsWide != size.x || picture.pixelsHigh != size.y
    {
      throw Failure(
        "\(folder.lastPathComponent) has pictures of \(picture.pixelsWide) x \(picture.pixelsHigh). Use a new folder for \(size.x) x \(size.y).")
    }
    let denoiser = look.raw ? nil : Denoiser(), renderer = try await Renderer()
    var drawn = 0
    // The GPU draws the next picture while the CPU cleans and writes the one before.
    var writing: Task<Void, any Error>?
    for number in Int((from * Double(fps)).rounded())..<Int((to * Double(fps)).rounded(.up)) {
      let file = folder.appending(path: String(format: "%05d.png", number)), time = Double(number) / Double(fps)
      if FileManager.default.fileExists(atPath: file.path) { continue }
      let frame = try renderer.render(scene, at: time, width: size.x, height: size.y, paths: look.paths, shutter: 0.5 / Double(fps))
      let cleaner = scene.shot(time).paths == nil ? denoiser : nil
      try await writing?.value
      writing = Task.detached {
        var frame = frame
        try cleaner?.clean(&frame)
        try frame.write(to: file)
      }
      drawn += 1
    }
    try await writing?.value
    return drawn
  }

  private func scene(_ name: String, _ look: Command.Look) -> Scene {
    var scene = Scene.all[name]!  // Command has checked the name
    guard look.centered else { return scene }
    let shot = scene.shot
    scene.shot = {
      var centered = shot($0)
      centered.shift = 0
      return centered
    }
    return scene
  }

  private func size(_ scene: Scene, _ look: Command.Look) -> SIMD2<Int> {
    let own = SIMD2<Double>(scene.size)
    let scale = look.width.map { Double($0) / own.x } ?? look.height.map { Double($0) / own.y } ?? 1
    return SIMD2(look.width ?? max(1, Int((own.x * scale).rounded())), look.height ?? max(1, Int((own.y * scale).rounded())))
  }
}
