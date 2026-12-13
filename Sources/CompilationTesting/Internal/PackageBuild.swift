import Foundation

/// A build of the package under test in a scratch directory of its own, for one toolchain,
/// target, and configuration.
///
/// SwiftPM prints each module's compiler command only when it compiles the module, so commands
/// are saved as they're seen, and a module's code can be compiled again into any artifact by
/// replaying its command with different outputs.
struct PackageBuild: Sendable {
  var packageDirectory: URL
  var toolchain: Toolchain
  var target: CompilationTarget?
  var configuration: BuildConfiguration

  /// Finds the package containing a test file: the nearest directory above it with a
  /// `Package.swift`.
  static func packageDirectory(containing filePath: StaticString) throws -> URL {
    // Test runners spell the same file differently (Xcode can report `/tmp/…` where SwiftPM
    // reports `/private/tmp/…`). Builds reached through two spellings of one scratch directory
    // load the same Clang modules from two paths and fail, so use the canonical path.
    let path = "\(filePath)"
    let canonical = realpath(path, nil).map { pointer in
      defer { free(pointer) }
      return String(cString: pointer)
    }
    var directory = URL(fileURLWithPath: canonical ?? path).deletingLastPathComponent()
    while directory.path != "/" {
      if FileManager.default.fileExists(
        atPath: directory.appendingPathComponent("Package.swift").path
      ) {
        return directory
      }
      directory.deleteLastPathComponent()
    }
    throw ToolError(description: "No Package.swift above \(filePath)")
  }

  var scratchDirectory: URL {
    let key = [
      configuration.rawValue,
      stableHash(toolchain.swiftc ?? "default"),
      target?.triple ?? "host",
    ]
    return
      packageDirectory
      .appendingPathComponent(".build/compilation-testing")
      .appendingPathComponent(key.joined(separator: "-"))
  }

  private var commandsDirectory: URL {
    scratchDirectory.appendingPathComponent("commands")
  }

  private var cacheKey: String { scratchDirectory.path }

  // MARK: Building

  private static let builds = AsyncCache<String, String>()

  /// Builds a module (`--target`) or product (`--product`), saving the commands it prints.
  private func build(_ option: String, _ name: String) async throws {
    _ = try await Self.builds.value(for: "\(cacheKey)|\(option)|\(name)") {
      var arguments = [
        "build",
        "--package-path", packageDirectory.path,
        "--scratch-path", scratchDirectory.path,
        "--configuration", configuration.rawValue,
        option, name,
        "--verbose",
      ]
      if let target {
        arguments += ["--triple", target.triple]
      }
      let swift = try await toolchain.tool("swift")
      let result = try await runProcess(swift, arguments)
      guard result.isSuccess
      else {
        throw ToolError(
          description: """
            'swift build \(option) \(name)' terminated with status \(result.status): …

            \(result.standardError.isEmpty ? result.standardOutput : result.standardError)
            """
        )
      }
      try save(compileCommands(in: result.standardOutput + "\n" + result.standardError))
      return ""
    }
  }

  private func save(_ commands: [String: [String]]) throws {
    try FileManager.default.createDirectory(
      at: commandsDirectory,
      withIntermediateDirectories: true
    )
    for (module, arguments) in commands {
      try JSONEncoder().encode(arguments)
        .write(to: commandsDirectory.appendingPathComponent("\(module).json"))
    }
  }

  /// The command SwiftPM compiles a module with, the compiler first.
  func command(forModule module: String) async throws -> [String] {
    try await build("--target", module)
    let url = commandsDirectory.appendingPathComponent("\(module).json")
    guard let data = FileManager.default.contents(atPath: url.path)
    else {
      throw ToolError(
        description: """
          No compiler command was captured for module '\(module)'. If the module was built before \
          this library started saving commands, delete \(scratchDirectory.path) and run again.
          """
      )
    }
    return try JSONDecoder().decode([String].self, from: data)
  }

  private static let binPaths = AsyncCache<String, String>()

  /// Builds an executable product and returns its path.
  func product(_ name: String) async throws -> URL {
    try await build("--product", name)
    let binPath = try await Self.binPaths.value(for: cacheKey) {
      var arguments = [
        "build",
        "--package-path", packageDirectory.path,
        "--scratch-path", scratchDirectory.path,
        "--configuration", configuration.rawValue,
        "--show-bin-path",
      ]
      if let target {
        arguments += ["--triple", target.triple]
      }
      return try await runChecked(try await toolchain.tool("swift"), arguments)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return URL(fileURLWithPath: binPath).appendingPathComponent(name)
  }

  private static let moduleNames = AsyncCache<String, Set<String>>()

  /// The names of the package's own modules that code can import.
  func importableModules() async throws -> Set<String> {
    try await Self.moduleNames.value(for: packageDirectory.path) {
      let output = try await runChecked(
        try await toolchain.tool("swift"),
        [
          "package",
          "--package-path", packageDirectory.path,
          "--scratch-path", scratchDirectory.path,
          "dump-package",
        ]
      )
      struct Manifest: Decodable {
        struct Target: Decodable {
          var name: String
          var type: String
        }
        var targets: [Target]
      }
      let manifest = try JSONDecoder().decode(Manifest.self, from: Data(output.utf8))
      return Set(manifest.targets.filter { $0.type == "regular" }.map(\.name))
    }
  }

  // MARK: Compiling

  private static let artifacts = AsyncCache<String, URL>()
  private static let artifactsDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("swift-compilation-testing")
    .appendingPathComponent("modules-\(UUID().uuidString)")

  /// Compiles a module into an artifact with its own command, once per process.
  func artifact(
    _ kind: CompilerArtifact.Kind,
    forModule module: String
  ) async throws -> URL {
    let command = try await command(forModule: module)
    let url = try await Self.artifacts.value(
      for: "\(cacheKey)|\(module)|\(kind.fileName)|\(stableHash(command.joined(separator: " ")))"
    ) {
      let directory = Self.artifactsDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let output = directory.appendingPathComponent(kind.fileName)
      let isText = [.rawSIL, .sil, .ir, .assembly].contains(kind)
      let arguments =
        replayable(command.dropFirst(), keepingDebugInfo: !isText)
        + kind.arguments + ["-o", output.path]
      let result = try await runProcess(
        .path(.init(command[0])),
        arguments,
        workingDirectory: packageDirectory
      )
      guard result.isSuccess
      else {
        throw ToolError(
          description: """
            Compiling module '\(module)' terminated with status \(result.status): …

            \(result.standardError)
            """
        )
      }
      return output
    }
    return url
  }

  /// Arguments for compiling a snippet that imports some of the package's modules as built
  /// here: the search paths, SDK, target, and plugins from their commands.
  func clientArguments(importing modules: [String]) async throws -> [String] {
    var arguments: [String] = []
    var seen: Set<String> = []
    for module in modules {
      let command = try await command(forModule: module)
      for pair in searchArguments(in: command.dropFirst())
      where seen.insert(pair.joined(separator: " ")).inserted {
        arguments += pair
      }
    }
    return arguments
  }
}

// MARK: - Commands

/// The compiler commands in `swift build --verbose` output, by module.
func compileCommands(in log: String) -> [String: [String]] {
  var commands: [String: [String]] = [:]
  for line in log.split(separator: "\n") {
    var text = Substring(line.trimmingCharacters(in: .whitespaces))
    // Swift Build: `builtin-Swift-Compilation -- /path/to/swiftc …`.
    if let range = text.range(of: "builtin-Swift-Compilation -- ") {
      text = text[range.upperBound...]
    }
    guard text.prefix(while: { $0 != " " }).hasSuffix("swiftc") else { continue }
    let arguments = shellWords(text)
    guard arguments.contains("-c"),
      let index = arguments.firstIndex(of: "-module-name"),
      arguments.indices.contains(index + 1)
    else { continue }
    commands[arguments[index + 1]] = arguments
  }
  return commands
}

/// Splits a command line printed by a shell-quoting build log into its arguments.
func shellWords(_ text: Substring) -> [String] {
  var words: [String] = []
  var word = ""
  var hasWord = false
  var quote: Character?
  var isEscaped = false
  for character in text {
    if isEscaped {
      word.append(character)
      isEscaped = false
    } else if character == "\\", quote != "'" {
      isEscaped = true
      hasWord = true
    } else if let current = quote {
      if character == current { quote = nil } else { word.append(character) }
    } else if character == "\"" || character == "'" {
      quote = character
      hasWord = true
    } else if character == " " {
      if hasWord || !word.isEmpty { words.append(word) }
      word = ""
      hasWord = false
    } else {
      word.append(character)
    }
  }
  if hasWord || !word.isEmpty { words.append(word) }
  return words
}

private let droppedFlagsWithValues: Set<String> = [
  "-o", "-output-file-map", "-num-threads", "-index-store-path",
  "-emit-module-path", "-emit-module-doc-path", "-emit-module-source-info-path",
  "-emit-module-interface-path", "-emit-private-module-interface-path",
  "-emit-package-module-interface-path", "-emit-objc-header-path", "-emit-tbd-path",
  "-emit-abi-descriptor-path", "-emit-api-descriptor-path", "-emit-symbol-graph-dir",
  "-emit-dependencies-path", "-emit-loaded-module-trace-path", "-serialize-diagnostics-path",
  "-dependency-scan-serialize-diagnostics-path", "-const-gather-protocols-list",
]

private let droppedFlags: Set<String> = [
  "-c", "-emit-module", "-emit-module-interface", "-emit-objc-header", "-emit-tbd",
  "-emit-symbol-graph", "-emit-dependencies", "-emit-loaded-module-trace", "-emit-const-values",
  "-serialize-diagnostics", "-save-temps", "-color-diagnostics", "-parseable-output",
  "-incremental", "-enable-batch-mode", "-enable-incremental-file-hashing",
  "-experimental-emit-module-separately", "-emit-module-separately-wmo",
  "-no-emit-module-separately-wmo", "-emit-executable", "-emit-library", "-index-file",
]

private let debugInfoFlags: Set<String> = ["-g", "-gline-tables-only", "-gdwarf-types"]

/// A module's command without its outputs, so it can be given others. Without `-num-threads`,
/// whole-module optimization emits one file. Debug info is dropped for text outputs, where it
/// only adds noise.
private func replayable(_ arguments: ArraySlice<String>, keepingDebugInfo: Bool) -> [String] {
  var result: [String] = []
  var iterator = arguments.makeIterator()
  while let argument = iterator.next() {
    if droppedFlagsWithValues.contains(argument) {
      _ = iterator.next()
    } else if droppedFlags.contains(argument)
      || (!keepingDebugInfo
        && (debugInfoFlags.contains(argument) || argument.hasPrefix("-debug-info-format=")))
    {
      continue
    } else {
      result.append(argument)
    }
  }
  return result
}

private let searchFlagsWithValues: Set<String> = [
  "-I", "-F", "-Isystem", "-Fsystem", "-Xcc", "-sdk", "-target", "-module-cache-path",
  "-plugin-path", "-external-plugin-path", "-load-plugin-executable", "-load-plugin-library",
]

/// The arguments of a module's command that let other code import it.
private func searchArguments(in arguments: ArraySlice<String>) -> [[String]] {
  var pairs: [[String]] = []
  var iterator = arguments.makeIterator()
  while let argument = iterator.next() {
    if searchFlagsWithValues.contains(argument) {
      if let value = iterator.next() { pairs.append([argument, value]) }
    } else if argument.hasPrefix("-I") || argument.hasPrefix("-F") {
      pairs.append([argument])
    }
  }
  return pairs
}

/// A hash that's the same in every process (unlike `Hasher`): FNV-1a, in hexadecimal.
func stableHash(_ text: String) -> String {
  var hash: UInt64 = 0xcbf2_9ce4_8422_2325
  for byte in text.utf8 {
    hash ^= UInt64(byte)
    hash = hash &* 0x100_0000_01b3
  }
  return String(hash, radix: 16)
}

/// The modules a snippet imports.
func importedModules(in source: String) -> [String] {
  let kinds: Set<Substring> = [
    "struct", "class", "enum", "protocol", "typealias", "func", "let", "var", "actor",
  ]
  var modules: [String] = []
  for line in source.split(separator: "\n") {
    let words = line.split(whereSeparator: \.isWhitespace)
    guard let index = words.firstIndex(of: "import"),
      words[..<index].allSatisfy({
        $0.hasPrefix("@") || $0.hasSuffix("public") || $0 == "internal" || $0 == "package"
          || $0 == "private" || $0 == "fileprivate"
      })
    else { continue }
    var rest = words[(index + 1)...]
    if let first = rest.first, kinds.contains(first) { rest = rest.dropFirst() }
    guard let path = rest.first else { continue }
    let module = String(path.prefix { $0 != "." })
    if !modules.contains(module) { modules.append(module) }
  }
  return modules
}
