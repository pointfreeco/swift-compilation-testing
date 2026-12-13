import Foundation

/// The platform a snippet is compiled for: an architecture, an operating system, and its minimum
/// deployment version.
///
/// Code generation depends on all three: an `if #available` check folds away when the deployment
/// target already guarantees it, and each architecture has its own instructions. Targets can be
/// spelled as target triples, or with static constructors:
///
/// ```swift
/// await assertCompilation(
///   .assembly(function: "check()"),
///   targets: [.macOS("13.0"), .macOS("26.0"), "x86_64-apple-macos13.0"]
/// ) {
///   // …
/// }
/// ```
///
/// > Important: Modules of the package under test are built for the host only, so snippets that
/// > import them can only be compiled for the host's architecture and OS.
public struct CompilationTarget: Sendable, Hashable, CustomStringConvertible,
  ExpressibleByStringLiteral
{
  /// The target triple passed to `-target`, _e.g._ `arm64-apple-macos13.0`.
  public var triple: String

  /// The SDK passed to `-sdk`, or `nil` to use the compiler's default.
  public var sdk: SDK?

  public init(triple: String, sdk: SDK? = nil) {
    self.triple = triple
    self.sdk = sdk
  }

  /// A target from a triple, with the SDK inferred from its OS on Apple platforms.
  public init(stringLiteral triple: String) {
    self.init(triple: triple, sdk: SDK(inferredFrom: triple))
  }

  public var description: String { triple }

  /// A macOS target.
  public static func macOS(_ version: String, architecture: Architecture = .arm64) -> Self {
    Self(triple: "\(architecture.rawValue)-apple-macos\(version)", sdk: .macOS)
  }

  /// An iOS target, on devices or in the simulator.
  public static func iOS(
    _ version: String,
    architecture: Architecture = .arm64,
    simulator: Bool = false
  ) -> Self {
    simulator
      ? Self(triple: "\(architecture.rawValue)-apple-ios\(version)-simulator", sdk: .iOSSimulator)
      : Self(triple: "\(architecture.rawValue)-apple-ios\(version)", sdk: .iOS)
  }

  /// A Linux target. Compiling for Linux from another OS needs a Swift SDK for it, given with
  /// `sdk`.
  public static func linux(architecture: Architecture = .arm64, sdk: SDK? = nil) -> Self {
    let arch = architecture == .arm64 ? "aarch64" : architecture.rawValue
    return Self(triple: "\(arch)-unknown-linux-gnu", sdk: sdk)
  }

  /// A CPU architecture, as spelled in target triples.
  public struct Architecture: Sendable, Hashable, RawRepresentable, ExpressibleByStringLiteral {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
    public static var arm64: Self { "arm64" }
    public static var arm64e: Self { "arm64e" }
    public static var x86_64: Self { "x86_64" }
  }

  /// An SDK to compile against: an Apple platform's, found with `xcrun`, or one at a path.
  public struct SDK: Sendable, Hashable {
    var xcrunName: String?
    var path: String?

    /// An SDK at a path.
    public static func path(_ url: URL) -> Self { Self(path: url.path) }

    public static var macOS: Self { Self(xcrunName: "macosx") }
    public static var iOS: Self { Self(xcrunName: "iphoneos") }
    public static var iOSSimulator: Self { Self(xcrunName: "iphonesimulator") }
    public static var tvOS: Self { Self(xcrunName: "appletvos") }
    public static var watchOS: Self { Self(xcrunName: "watchos") }
    public static var visionOS: Self { Self(xcrunName: "xros") }

    init(xcrunName: String? = nil, path: String? = nil) {
      self.xcrunName = xcrunName
      self.path = path
    }

    init?(inferredFrom triple: String) {
      let isSimulator = triple.hasSuffix("-simulator")
      let platforms: [(String, Self, Self?)] = [
        ("-apple-macos", .macOS, nil),
        ("-apple-ios", .iOS, .iOSSimulator),
        ("-apple-tvos", .tvOS, Self(xcrunName: "appletvsimulator")),
        ("-apple-watchos", .watchOS, Self(xcrunName: "watchsimulator")),
        ("-apple-xros", .visionOS, Self(xcrunName: "xrsimulator")),
      ]
      guard let platform = platforms.first(where: { triple.contains($0.0) })
      else { return nil }
      self = isSimulator ? platform.2 ?? platform.1 : platform.1
    }

    private static let pathCache = AsyncCache<String, String>()

    func resolvedPath() async throws -> String {
      if let path { return path }
      guard let xcrunName else { throw ToolError(description: "SDK has no name or path") }
      return try await Self.pathCache.value(for: xcrunName) {
        try await runChecked(.name("xcrun"), ["--sdk", xcrunName, "--show-sdk-path"])
          .trimmingCharacters(in: .whitespacesAndNewlines)
      }
    }
  }

  func flags() async throws -> [String] {
    var flags = ["-target", triple]
    if let sdk {
      flags += ["-sdk", try await sdk.resolvedPath()]
    }
    return flags
  }
}
