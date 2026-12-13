import Testing

/// The platform tests run on: an operating system, an architecture, or both.
///
/// Some outputs only make sense on some hosts: a package's modules are built for the host, so
/// their machine code depends on its architecture, and binary outputs need tools that only some
/// hosts' toolchains ship. Mark a whole test or suite with the ``Testing/Trait/host(_:)`` trait:
///
/// ```swift
/// @Test(.host(.macOS(.arm64)))
/// func `sum vectorizes`() async throws {
///   // …
/// }
/// ```
///
/// Or mark one output with ``CompilerOutput/onHost(_:)``, so a test can hold assertions for
/// every host and skip only those that don't apply to the current one:
///
/// ```swift
/// await assertCompilation(
///   .assembly(function: "fold(_:into:)").onHost(.macOS(.arm64)),
///   of: .module("MyLibrary")
/// ) {
///   // …
/// }
/// ```
public struct HostPlatform: Sendable, Hashable, CustomStringConvertible {
  /// The operating system, or `nil` for any.
  public var os: OperatingSystem?
  /// The architecture, or `nil` for any.
  public var architecture: CompilationTarget.Architecture?

  public init(os: OperatingSystem? = nil, architecture: CompilationTarget.Architecture? = nil) {
    self.os = os
    self.architecture = architecture
  }

  /// An operating system tests can run on.
  public struct OperatingSystem: Sendable, Hashable, RawRepresentable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static var macOS: Self { Self(rawValue: "macOS") }
    public static var linux: Self { Self(rawValue: "Linux") }
    public static var windows: Self { Self(rawValue: "Windows") }
  }

  /// macOS, on any architecture.
  public static var macOS: Self { Self(os: .macOS) }
  /// Linux, on any architecture.
  public static var linux: Self { Self(os: .linux) }
  /// Windows, on any architecture.
  public static var windows: Self { Self(os: .windows) }
  /// Any OS on 64-bit ARM.
  public static var arm64: Self { Self(architecture: .arm64) }
  /// Any OS on x86-64.
  public static var x86_64: Self { Self(architecture: .x86_64) }

  /// macOS on one architecture.
  public static func macOS(_ architecture: CompilationTarget.Architecture) -> Self {
    Self(os: .macOS, architecture: architecture)
  }

  /// Linux on one architecture.
  public static func linux(_ architecture: CompilationTarget.Architecture) -> Self {
    Self(os: .linux, architecture: architecture)
  }

  /// The platform this process runs on.
  public static var current: Self {
    #if os(macOS)
      let os = OperatingSystem.macOS
    #elseif os(Linux)
      let os = OperatingSystem.linux
    #elseif os(Windows)
      let os = OperatingSystem.windows
    #else
      let os = OperatingSystem(rawValue: "unknown")
    #endif
    #if arch(arm64)
      let architecture = CompilationTarget.Architecture.arm64
    #elseif arch(x86_64)
      let architecture = CompilationTarget.Architecture.x86_64
    #else
      let architecture = CompilationTarget.Architecture(rawValue: "unknown")
    #endif
    return Self(os: os, architecture: architecture)
  }

  /// Whether the current host is this platform.
  public var isCurrent: Bool {
    let current = Self.current
    return (os.map { $0 == current.os } ?? true)
      && (architecture.map { $0 == current.architecture } ?? true)
  }

  public var description: String {
    switch (os, architecture) {
    case (let os?, let architecture?): "\(os.rawValue) (\(architecture.rawValue))"
    case (let os?, nil): os.rawValue
    case (nil, let architecture?): architecture.rawValue
    case (nil, nil): "any host"
    }
  }

  static func describe(_ platforms: [Self]) -> String {
    platforms.map(\.description).joined(separator: " or ")
  }
}

extension Trait where Self == ConditionTrait {
  /// Enables a test only on some hosts.
  ///
  /// - Parameter platforms: The hosts the test runs on. It's enabled if any matches.
  public static func host(_ platforms: HostPlatform...) -> Self {
    .enabled(
      if: platforms.contains(where: \.isCurrent),
      "Runs only on \(HostPlatform.describe(platforms))"
    )
  }
}

extension CompilerOutput {
  /// Limits this output to some hosts.
  ///
  /// On other hosts, `assertCompilation` skips the assertion and leaves its snapshot as it is,
  /// and `compilerOutput` cancels the test, since it has no value to return.
  ///
  /// - Parameter platforms: The hosts the output applies to. It applies if any matches.
  public func onHost(_ platforms: HostPlatform...) -> Self {
    var copy = self
    copy.hosts += platforms
    return copy
  }

  var isSupportedOnHost: Bool {
    hosts.isEmpty || hosts.contains(where: \.isCurrent)
  }
}
