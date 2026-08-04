#if os(macOS) || os(Linux) || os(Windows)
  import Foundation

  struct CompilerError: Error, CustomStringConvertible {
    var description: String
  }

  func run(
    executable: URL,
    arguments: [String],
    environment: [String: String]? = nil
  ) throws -> (status: Int32, standardOutput: String, standardError: String) {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    if let environment {
      process.environment = environment
    }
    let standardOutput = Pipe()
    let standardError = Pipe()
    process.standardOutput = standardOutput
    process.standardError = standardError
    try process.run()
    // NB: Read concurrently so that a filled pipe buffer cannot deadlock the process.
    let errorData = LockIsolated(Data())
    let thread = Thread {
      let data = standardError.fileHandleForReading.readDataToEndOfFile()
      errorData.withLock { $0 = data }
    }
    thread.start()
    let outputData = standardOutput.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    while !thread.isFinished {
      Thread.sleep(forTimeInterval: 0.001)
    }
    return (
      process.terminationStatus,
      String(decoding: outputData, as: UTF8.self),
      String(decoding: errorData.withLock { $0 }, as: UTF8.self)
    )
  }

  func findExecutable(_ name: String) -> URL? {
    #if os(Windows)
      let name = name.hasSuffix(".exe") ? name : "\(name).exe"
      let pathVariable = "Path"
      let pathSeparator: Character = ";"
    #else
      let pathVariable = "PATH"
      let pathSeparator: Character = ":"
    #endif
    for searchPath in (ProcessInfo.processInfo.environment[pathVariable] ?? "")
      .split(separator: pathSeparator)
    {
      let candidate = URL(fileURLWithPath: String(searchPath)).appendingPathComponent(name)
      if FileManager.default.isExecutableFile(atPath: candidate.path) {
        return candidate
      }
    }
    return nil
  }
#endif
