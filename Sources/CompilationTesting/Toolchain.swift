import Foundation
import Subprocess

#if canImport(System)
  import System
#else
  import SystemPackage
#endif

/// A Swift toolchain whose compiler compiles assertion snippets.
///
/// By default, assertions use the `swiftc` found by the test process (or the one named by the
/// `SWIFT_EXEC` environment variable). A different toolchain can be used for a test or suite
/// with the ``Testing/Trait/compilation(mode:imports:flags:target:toolchain:record:)`` trait,
/// or compared side by side with others in a single snapshot:
///
/// ```swift
/// await assertCompilation(
///   .instructions(in: "zeros(_:)"),
///   flags: [.optimize(.speed)],
///   toolchains: [.default, try #require(Toolchain.installed("org.swift.65202612091a"))]
/// ) {
///   """
///   public func zeros(_ v: SIMD16<UInt8>) -> SIMDMask<SIMD16<Int8>> { v .== 0 }
///   """
/// }
/// ```
public struct Toolchain: Sendable, Hashable, CustomStringConvertible {
  /// A short name for the toolchain, used to label its output in snapshots.
  public var name: String

  /// The path to the toolchain's `swiftc`, or `nil` to find `swiftc` on the `PATH`.
  public var swiftc: String?

  /// Creates a toolchain from the path to its `swiftc`.
  ///
  /// - Parameters:
  ///   - name: A short name used to label the toolchain's output in snapshots.
  ///   - swiftc: The path to the toolchain's `swiftc` executable.
  public init(name: String, swiftc: URL) {
    self.name = name
    self.swiftc = swiftc.path
  }

  private init(name: String, swiftcPath: String?) {
    self.name = name
    self.swiftc = swiftcPath
  }

  /// The toolchain the test process runs with: `SWIFT_EXEC` if set, otherwise `swiftc` on the
  /// `PATH`.
  public static var `default`: Self {
    Self(name: "default", swiftcPath: ProcessInfo.processInfo.environment["SWIFT_EXEC"])
  }

  /// Returns a copy of this toolchain with a different label.
  public func named(_ name: String) -> Self {
    var copy = self
    copy.name = name
    return copy
  }

  public var description: String { name }

  /// Every toolchain installed in the standard locations.
  ///
  /// On Apple platforms these are the `.xctoolchain` bundles in `~/Library/Developer/Toolchains`
  /// and `/Library/Developer/Toolchains`; on Linux, the toolchains swiftly installs. Each is
  /// named after its directory.
  public static var allInstalled: [Self] {
    installedToolchains().map { Self(name: $0.name, swiftcPath: $0.swiftc) }
  }

  /// An installed toolchain, found by its bundle identifier, alias, or directory name.
  ///
  /// - Parameters:
  ///   - identifier: A toolchain's bundle identifier (_e.g._ `org.swift.65202612091a`), one of
  ///     its aliases, or its directory name, with or without the `.xctoolchain` extension.
  ///   - name: A label for the toolchain's output in snapshots. Defaults to `identifier`.
  /// - Returns: The toolchain, or `nil` if none is installed with that identifier.
  public static func installed(_ identifier: String, name: String? = nil) -> Self? {
    installedToolchains()
      .first { $0.identifiers.contains(identifier) }
      .map { Self(name: name ?? identifier, swiftcPath: $0.swiftc) }
  }

  /// Installed toolchains whose compiler versions fall in a range, newest first.
  ///
  /// - Parameters:
  ///   - minimum: The oldest version to include, or `nil` for no lower bound.
  ///   - maximum: The version to stop below, or `nil` for no upper bound.
  public static func installed(
    atLeast minimum: CompilerVersion? = nil,
    below maximum: CompilerVersion? = nil
  ) async -> [Self] {
    var matches: [(Self, CompilerVersion)] = []
    for toolchain in allInstalled {
      guard let version = try? await toolchain.version(),
        version.isIn(atLeast: minimum, below: maximum)
      else { continue }
      matches.append((toolchain, version))
    }
    return matches.sorted { $0.1 > $1.1 }.map(\.0)
  }

  /// The version of the toolchain's compiler.
  public func version() async throws -> CompilerVersion {
    let info = try await info()
    guard let version = CompilerVersion(parsing: info.compilerVersion)
    else {
      throw ToolError(description: "Unrecognized compiler version: \(info.compilerVersion)")
    }
    return version
  }

  var executable: Subprocess.Executable {
    swiftc.map { .path(FilePath($0)) } ?? .name("swiftc")
  }

  struct Info: Sendable {
    var compilerVersion: String
    var hostTriple: String
    var binDirectory: URL?
  }

  private static let infoCache = AsyncCache<String, Info>()

  func info() async throws -> Info {
    try await Self.infoCache.value(for: swiftc ?? "") { [executable] in
      let output = try await runChecked(executable, ["-print-target-info"])
      struct TargetInfo: Decodable {
        struct Target: Decodable { var triple: String }
        struct Paths: Decodable { var runtimeResourcePath: String? }
        var compilerVersion: String
        var target: Target
        var paths: Paths
      }
      let info = try JSONDecoder().decode(TargetInfo.self, from: Data(output.utf8))
      // `<toolchain>/usr/lib/swift` → `<toolchain>/usr/bin`
      let binDirectory = info.paths.runtimeResourcePath.map {
        URL(fileURLWithPath: $0)
          .deletingLastPathComponent()
          .deletingLastPathComponent()
          .appendingPathComponent("bin")
      }
      return Info(
        compilerVersion: info.compilerVersion,
        hostTriple: info.target.triple,
        binDirectory: binDirectory
      )
    }
  }

  /// One of the toolchain's other tools, _e.g._ `swift-demangle`, preferring the toolchain's own
  /// copy over one on the `PATH`.
  func tool(_ names: String...) async throws -> Subprocess.Executable {
    let binDirectory = try await info().binDirectory
    for name in names {
      if let path = binDirectory?.appendingPathComponent(name).path,
        FileManager.default.isExecutableFile(atPath: path)
      {
        return .path(FilePath(path))
      }
    }
    return .name(names[0])
  }
}

/// A Swift compiler version, _e.g._ `6.4.4` or `6.5-dev`.
///
/// Versions compare by their numeric components, so a development compiler counts as the
/// release it leads to: `"6.5-dev"` satisfies `"6.5"...`.
public struct CompilerVersion: Sendable, Hashable, Comparable, CustomStringConvertible,
  ExpressibleByStringLiteral
{
  public var major: Int
  public var minor: Int
  public var patch: Int
  /// Whether the compiler is a development build (`-dev`), as in snapshot toolchains.
  public var isDevelopment: Bool

  public init(_ major: Int, _ minor: Int = 0, _ patch: Int = 0, isDevelopment: Bool = false) {
    self.major = major
    self.minor = minor
    self.patch = patch
    self.isDevelopment = isDevelopment
  }

  /// Parses a version such as `6.4.4` or `6.5-dev`, or the version in a compiler's
  /// `--version` banner, _e.g._ `Apple Swift version 6.4.4 (swiftlang-6.4.4.3.6 …)`.
  public init?(parsing string: String) {
    var text = Substring(string)
    if let range = text.range(of: "version ") {
      text = text[range.upperBound...]
    }
    let token = text.prefix { !$0.isWhitespace }
    let isDevelopment = token.hasSuffix("-dev")
    let numbers = token.prefix { $0.isNumber || $0 == "." }.split(separator: ".").compactMap {
      Int($0)
    }
    guard !numbers.isEmpty else { return nil }
    self.init(
      numbers[0],
      numbers.count > 1 ? numbers[1] : 0,
      numbers.count > 2 ? numbers[2] : 0,
      isDevelopment: isDevelopment
    )
  }

  public init(stringLiteral value: String) {
    guard let version = Self(parsing: value)
    else { preconditionFailure("Invalid compiler version: \(value)") }
    self = version
  }

  func isIn(atLeast minimum: Self?, below maximum: Self?) -> Bool {
    (minimum.map { self >= $0 } ?? true) && (maximum.map { self < $0 } ?? true)
  }

  public static func < (lhs: Self, rhs: Self) -> Bool {
    (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
  }

  public static func == (lhs: Self, rhs: Self) -> Bool {
    (lhs.major, lhs.minor, lhs.patch) == (rhs.major, rhs.minor, rhs.patch)
  }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(major)
    hasher.combine(minor)
    hasher.combine(patch)
  }

  public var description: String {
    isDevelopment ? "\(major).\(minor)-dev" : "\(major).\(minor).\(patch)"
  }
}

private struct InstalledToolchain {
  var name: String
  var swiftc: String
  var identifiers: Set<String>
}

private func installedToolchains() -> [InstalledToolchain] {
  let fileManager = FileManager.default
  let home = fileManager.homeDirectoryForCurrentUser
  var toolchains: [InstalledToolchain] = []
  var seen: Set<String> = []
  #if os(macOS)
    let roots = [
      home.appendingPathComponent("Library/Developer/Toolchains"),
      URL(fileURLWithPath: "/Library/Developer/Toolchains"),
    ]
    for root in roots {
      let items = (try? fileManager.contentsOfDirectory(atPath: root.path)) ?? []
      for item in items.sorted() where item.hasSuffix(".xctoolchain") {
        let url = root.appendingPathComponent(item)
        let resolved = url.resolvingSymlinksInPath().path
        let swiftc = URL(fileURLWithPath: resolved).appendingPathComponent("usr/bin/swiftc").path
        guard fileManager.isExecutableFile(atPath: swiftc)
        else { continue }
        let name = String(item.dropLast(".xctoolchain".count))
        var identifiers: Set<String> = [item, name]
        if let data = fileManager.contents(atPath: resolved + "/Info.plist"),
          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
            as? [String: Any]
        {
          if let id = plist["CFBundleIdentifier"] as? String { identifiers.insert(id) }
          if let aliases = plist["Aliases"] as? [String] { identifiers.formUnion(aliases) }
        }
        // A link such as `swift-latest` names the toolchain it points to.
        if let index = toolchains.firstIndex(where: { $0.swiftc == swiftc }) {
          toolchains[index].identifiers.formUnion(identifiers)
          continue
        }
        guard seen.insert(swiftc).inserted else { continue }
        toolchains.append(InstalledToolchain(name: name, swiftc: swiftc, identifiers: identifiers))
      }
    }
  #else
    let root = home.appendingPathComponent(".local/share/swiftly/toolchains")
    let items = (try? fileManager.contentsOfDirectory(atPath: root.path)) ?? []
    for item in items.sorted() {
      let swiftc = root.appendingPathComponent(item).appendingPathComponent("usr/bin/swiftc").path
      guard fileManager.isExecutableFile(atPath: swiftc), seen.insert(swiftc).inserted
      else { continue }
      toolchains.append(InstalledToolchain(name: item, swiftc: swiftc, identifiers: [item]))
    }
  #endif
  return toolchains
}
