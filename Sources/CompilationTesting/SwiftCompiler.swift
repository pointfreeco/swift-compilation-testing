#if os(macOS) || os(Linux) || os(Windows)
  import Foundation

  /// A description of how to invoke a Swift compiler.
  ///
  /// A compiler is described by the executable to launch, arguments to insert before any flags and
  /// the source path, and an optional environment. Several common invocations come with the
  /// library:
  ///
  ///   * ``default``: `xcrun swiftc` on Apple platforms, `swiftc` from the path elsewhere.
  ///   * ``xcrun``: The active Xcode toolchain's compiler (Apple platforms).
  ///   * ``swiftly(_:sdk:)``: A [swiftly](https://www.swift.org/swiftly)-managed toolchain, _e.g._
  ///     `.swiftly("6.2.0")` (Apple platforms and Linux).
  ///   * ``path(_:sdk:)``: An explicit path to a `swiftc` executable.
  ///
  /// Because this is an ordinary struct, invocations the library does not ship with can be
  /// described directly:
  ///
  /// ```swift
  /// let vendored = SwiftCompiler(
  ///   executable: URL(fileURLWithPath: "/opt/swift-dev/usr/bin/swiftc")
  /// )
  /// ```
  public struct SwiftCompiler: Sendable {
    /// The executable to launch.
    public var executable: URL

    /// Arguments inserted before any flags and the source path, _e.g._ `["swiftc"]` when
    /// `executable` is `xcrun`.
    public var arguments: [String]

    /// The environment for the compiler process, or `nil` to inherit the test process's
    /// environment.
    public var environment: [String: String]?

    /// The SDK to compile against, or `nil` to use the compiler's default.
    ///
    /// A compiler can only read `.swiftinterface` files produced by compilers up to its own
    /// version, so a toolchain older than the default SDK must be paired with an SDK from its own
    /// era, _e.g._:
    ///
    /// ```swift
    /// .swiftly(
    ///   "6.2.0",
    ///   sdk: URL(fileURLWithPath: """
    ///     /Applications/Xcode-26.2.0.app/Contents/Developer/Platforms/MacOSX.platform\
    ///     /Developer/SDKs/MacOSX.sdk
    ///     """)
    /// )
    /// ```
    public var sdk: URL?

    /// Initializes a compiler invocation.
    ///
    /// - Parameters:
    ///   - executable: The executable to launch.
    ///   - arguments: Arguments inserted before any flags and the source path.
    ///   - environment: The environment for the compiler process, or `nil` to inherit the test
    ///     process's environment.
    ///   - sdk: The SDK to compile against, or `nil` to use the compiler's default.
    public init(
      executable: URL,
      arguments: [String] = [],
      environment: [String: String]? = nil,
      sdk: URL? = nil
    ) {
      self.executable = executable
      self.arguments = arguments
      self.environment = environment
      self.sdk = sdk
    }

    /// The default compiler for the current platform: `xcrun swiftc` on Apple platforms, and
    /// `swiftc` found in the process's path elsewhere.
    ///
    /// If the `SWIFT_EXEC` environment variable is set, it is used instead.
    public static var `default`: Self {
      if let swiftExec = ProcessInfo.processInfo.environment["SWIFT_EXEC"] {
        return Self(executable: URL(fileURLWithPath: swiftExec))
      }
      #if os(macOS)
        return .xcrun
      #else
        return Self(
          executable: findExecutable("swiftc")
            ?? URL(fileURLWithPath: "swiftc")
        )
      #endif
    }

    #if os(macOS)
      /// The active Xcode toolchain's compiler, via `xcrun swiftc`.
      public static let xcrun = Self(
        executable: URL(fileURLWithPath: "/usr/bin/xcrun"),
        arguments: ["swiftc"]
      )
    #endif

    #if os(macOS) || os(Linux)
      /// A [swiftly](https://www.swift.org/swiftly)-managed toolchain's compiler.
      ///
      /// - Parameters:
      ///   - version: A version selector understood by swiftly, _e.g._ `"6.2.0"`,
      ///     `"main-snapshot"`, `"latest"`.
      ///   - sdk: The SDK to compile against, or `nil` to use the compiler's default. See
      ///     ``sdk`` for when a toolchain must pin an SDK.
      public static func swiftly(_ version: String, sdk: URL? = nil) -> Self {
        Self(
          executable: findExecutable("swiftly")
            ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".swiftly")
            .appendingPathComponent("bin")
            .appendingPathComponent("swiftly"),
          arguments: ["run", "swiftc", "+\(version)"],
          sdk: sdk
        )
      }
    #endif

    /// A compiler at an explicit path.
    ///
    /// - Parameters:
    ///   - url: The path to a `swiftc` executable.
    ///   - sdk: The SDK to compile against, or `nil` to use the compiler's default. See ``sdk``
    ///     for when a toolchain must pin an SDK.
    public static func path(_ url: URL, sdk: URL? = nil) -> Self {
      Self(executable: url, sdk: sdk)
    }

    /// Derives a 'swift build' invocation from this compiler's 'swiftc' invocation, or `nil` if
    /// one cannot be derived.
    func packageBuildInvocation() -> (executable: URL, arguments: [String])? {
      var toolName = executable.lastPathComponent
      if toolName.hasSuffix(".exe") { toolName.removeLast(4) }
      switch toolName {
      case "swift":
        return (executable, ["build"])
      case "swiftc":
        return (
          executable.deletingLastPathComponent().appendingPathComponent("swift"),
          ["build"]
        )
      case "swiftly":
        let selector = arguments.first(where: { $0.hasPrefix("+") })
        return (executable, ["run", "swift", "build"] + (selector.map { [$0] } ?? []))
      case "xcrun":
        return (executable, ["swift", "build"])
      default:
        return nil
      }
    }
  }
#endif
