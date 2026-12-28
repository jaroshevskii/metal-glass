import Foundation

do {
  let command = try Command(Array(CommandLine.arguments.dropFirst()))
  try await Studio().run(command)
} catch {
  let reason = (error as? Failure)?.description ?? error.localizedDescription
  FileHandle.standardError.write(Data("glass: \(reason)\nglass help shows all commands.\n".utf8))
  exit(1)
}
