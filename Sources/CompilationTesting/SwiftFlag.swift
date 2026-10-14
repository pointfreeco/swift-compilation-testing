import Foundation

/// A flag to pass to the Swift compiler.
///
/// A flag represents zero or more command line arguments, and comes with static constructors
/// for common, testing-relevant compiler options, mirroring the vocabulary of SwiftPM's
/// `SwiftSetting`:
///
/// ```swift
/// await assertCompilation(
///   flags: [.languageMode(.v6), .defaultIsolation(MainActor.self)]
/// ) {
///   """
///   // ...
///   """
/// }
/// ```
///
/// A flag can also be expressed as a string literal, where each literal is a single command
/// line argument, so untyped flags can be passed alongside typed ones:
///
/// ```swift
/// await assertCompilation(
///   flags: [.languageMode(.v6), "-verify-additional-prefix", "expected-"]
/// ) {
///   """
///   // ...
///   """
/// }
/// ```
///
/// And because this is an ordinary struct, flags the library does not ship with, or bundles of
/// flags a project uses repeatedly, can be defined in an extension:
///
/// ```swift
/// extension SwiftFlag {
///   static let strictestConcurrency = Self(arguments: [
///     "-swift-version", "6",
///     "-strict-concurrency=complete",
///     "-enable-upcoming-feature", "ExistentialAny",
///   ])
/// }
/// ```
public struct SwiftFlag: Sendable, ExpressibleByStringLiteral {
  /// The command line arguments this flag expands to.
  public var arguments: [String]

  /// Initializes a flag from command line arguments.
  ///
  /// - Parameter arguments: The command line arguments this flag expands to.
  public init(arguments: [String]) {
    self.arguments = arguments
  }

  /// Initializes a flag from a string literal representing a single command line argument.
  public init(stringLiteral value: String) {
    self.init(arguments: [value])
  }

  /// Compiles in a specific language mode, _e.g._ `-swift-version 6`.
  public static func languageMode(_ mode: LanguageMode) -> Self {
    Self(arguments: ["-swift-version", mode.rawValue])
  }

  /// Compiles with a default actor isolation, _e.g._ `-default-isolation MainActor`.
  public static func defaultIsolation(_ isolation: MainActor.Type?) -> Self {
    Self(arguments: ["-default-isolation", isolation.map { _ in "MainActor" } ?? "nonisolated"])
  }

  /// Enables an upcoming feature, _e.g._ `-enable-upcoming-feature ExistentialAny`.
  public static func enableUpcomingFeature(_ name: String) -> Self {
    Self(arguments: ["-enable-upcoming-feature", name])
  }

  /// Enables a known upcoming feature.
  public static func enableUpcomingFeature(_ feature: UpcomingFeature) -> Self {
    Self.enableUpcomingFeature(feature.rawValue)
  }

  /// Enables an experimental feature, _e.g._ `-enable-experimental-feature Embedded`.
  public static func enableExperimentalFeature(_ name: String) -> Self {
    Self(arguments: ["-enable-experimental-feature", name])
  }

  /// Enables a known experimental feature.
  public static func enableExperimentalFeature(_ feature: ExperimentalFeature) -> Self {
    Self.enableExperimentalFeature(feature.rawValue)
  }

  /// Compiles with a strict concurrency checking level, _e.g._
  /// `-strict-concurrency=complete`.
  public static func strictConcurrency(_ level: StrictConcurrency) -> Self {
    Self(arguments: ["-strict-concurrency=\(level.rawValue)"])
  }

  /// Defines a compilation condition, _e.g._ `-D DEBUG`.
  public static func define(_ name: String) -> Self {
    Self(arguments: ["-D", name])
  }

  /// Adds a directory to the module import search path, _i.e._ `-I <path>`.
  ///
  /// Directories containing the modules of the current test's build are automatically added to
  /// the search path, so that code compiled by `assertCompilation` can import the modules of
  /// the package under test.
  public static func importPath(_ url: URL) -> Self {
    Self(arguments: ["-I", url.path])
  }

  /// Adds a directory to the framework search path, _i.e._ `-F <path>`.
  public static func frameworkPath(_ url: URL) -> Self {
    Self(arguments: ["-F", url.path])
  }

  /// Loads a macro implementation from a compiler plugin executable, _i.e._
  /// `-load-plugin-executable <path>#<module>`.
  ///
  /// Plugin executables in the current test's build directory are automatically loaded, so
  /// that code compiled by `assertCompilation` can use macros from the package under test and
  /// its dependencies.
  ///
  /// - Parameters:
  ///   - url: The path to a macro plugin executable, as built by SwiftPM for a `.macro`
  ///     target.
  ///   - module: The name of the macro implementation module the executable provides.
  public static func loadPluginExecutable(_ url: URL, module: String) -> Self {
    Self(arguments: ["-load-plugin-executable", "\(url.path)#\(module)"])
  }

  /// Escalates all warnings to errors, _i.e._ `-warnings-as-errors`.
  public static let warningsAsErrors = Self(arguments: ["-warnings-as-errors"])

  public static let noWarningsAsErrors = Self(arguments: ["-no-warnings-as-errors"])

  /// Enables strict memory safety checking, _i.e._ `-strict-memory-safety`.
  public static let strictMemorySafety = Self(arguments: ["-strict-memory-safety"])

  /// A flag of arbitrary command line arguments.
  ///
  /// - Parameter arguments: The command line arguments this flag expands to.
  public static func custom(_ arguments: String...) -> Self {
    Self(arguments: arguments)
  }

  /// A Swift compiler feature that can be enabled with an upcoming-feature flag.
  ///
  public struct UpcomingFeature {
    public var rawValue: String

    public init(_ rawValue: String) {
      self.rawValue = rawValue
    }

    public static var conciseMagicFile: Self { Self("ConciseMagicFile") }
    public static var forwardTrailingClosures: Self { Self("ForwardTrailingClosures") }
    public static var strictConcurrency: Self { Self("StrictConcurrency") }
    public static var bareSlashRegexLiterals: Self { Self("BareSlashRegexLiterals") }
    public static var deprecateApplicationMain: Self { Self("DeprecateApplicationMain") }
    public static var importObjcForwardDeclarations: Self { Self("ImportObjcForwardDeclarations") }
    public static var disableOutwardActorInference: Self { Self("DisableOutwardActorInference") }
    public static var isolatedDefaultValues: Self { Self("IsolatedDefaultValues") }
    public static var globalConcurrency: Self { Self("GlobalConcurrency") }
    public static var inferSendableFromCaptures: Self { Self("InferSendableFromCaptures") }
    public static var implicitOpenExistentials: Self { Self("ImplicitOpenExistentials") }
    public static var regionBasedIsolation: Self { Self("RegionBasedIsolation") }
    public static var dynamicActorIsolation: Self { Self("DynamicActorIsolation") }
    public static var nonfrozenEnumExhaustivity: Self { Self("NonfrozenEnumExhaustivity") }
    public static var globalActorIsolatedTypesUsability: Self { Self("GlobalActorIsolatedTypesUsability") }
    public static var existentialAny: Self { Self("ExistentialAny") }
    public static var internalImportsByDefault: Self { Self("InternalImportsByDefault") }
    public static var memberImportVisibility: Self { Self("MemberImportVisibility") }
    public static var inferIsolatedConformances: Self { Self("InferIsolatedConformances") }
    public static var nonisolatedNonsendingByDefault: Self { Self("NonisolatedNonsendingByDefault") }
    public static var immutableWeakCaptures: Self { Self("ImmutableWeakCaptures") }

  }

  /// A Swift compiler feature that can be enabled with an experimental-feature flag.
  public struct ExperimentalFeature {
    public var rawValue: String

    public init(_ rawValue: String) {
      self.rawValue = rawValue
    }

    public static var macrosOnImports: Self { Self("MacrosOnImports") }
    public static var deferredCodeGen: Self { Self("DeferredCodeGen") }
    public static var moveOnlyClasses: Self { Self("MoveOnlyClasses") }
    public static var noImplicitCopy: Self { Self("NoImplicitCopy") }
    public static var oldOwnershipOperatorSpellings: Self { Self("OldOwnershipOperatorSpellings") }
    public static var moveOnlyEnumDeinits: Self { Self("MoveOnlyEnumDeinits") }
    public static var moveOnlyTuples: Self { Self("MoveOnlyTuples") }
    public static var moveOnlyPartialReinitialization: Self { Self("MoveOnlyPartialReinitialization") }
    public static var consumeSelfInDeinit: Self { Self("ConsumeSelfInDeinit") }
    public static var accessLevelOnImport: Self { Self("AccessLevelOnImport") }
    public static var noExplicitNonIsolated: Self { Self("NoExplicitNonIsolated") }
    public static var layoutStringValueWitnesses: Self { Self("LayoutStringValueWitnesses") }
    public static var layoutStringValueWitnessesInstantiation: Self { Self("LayoutStringValueWitnessesInstantiation") }
    public static var opaqueTypeErasure: Self { Self("OpaqueTypeErasure") }
    public static var referenceBindings: Self { Self("ReferenceBindings") }
    public static var builtinModule: Self { Self("BuiltinModule") }
    public static var playgroundExtendedCallbacks: Self { Self("PlaygroundExtendedCallbacks") }
    public static var rawLayout: Self { Self("RawLayout") }
    public static var embedded: Self { Self("Embedded") }
    public static var volatile: Self { Self("Volatile") }
    public static var suppressedAssociatedTypes: Self { Self("SuppressedAssociatedTypes") }
    public static var structLetDestructuring: Self { Self("StructLetDestructuring") }
    public static var lifetimeDependence: Self { Self("LifetimeDependence") }
    public static var staticExclusiveOnly: Self { Self("StaticExclusiveOnly") }
    public static var manualOwnership: Self { Self("ManualOwnership") }
    public static var closureIsolation: Self { Self("ClosureIsolation") }
    public static var objcImplementationWithResilientStorage: Self { Self("ObjCImplementationWithResilientStorage") }
    public static var sensitive: Self { Self("Sensitive") }
    public static var debugDescriptionMacro: Self { Self("DebugDescriptionMacro") }
    public static var `extern`: Self { Self("Extern") }
    public static var safeInteropWrappers: Self { Self("SafeInteropWrappers") }
    public static var safeInteropWrappersNullAsEmptySpan: Self { Self("SafeInteropWrappersNullAsEmptySpan") }
    public static var assumeResilientCxxTypes: Self { Self("AssumeResilientCxxTypes") }
    public static var importNonPublicCxxMembers: Self { Self("ImportNonPublicCxxMembers") }
    public static var importCxxMembersLazily: Self { Self("ImportCxxMembersLazily") }
    public static var coroutineAccessors: Self { Self("CoroutineAccessors") }
    public static var addressableParameters: Self { Self("AddressableParameters") }
    public static var addressableTypes: Self { Self("AddressableTypes") }
    public static var customAvailability: Self { Self("CustomAvailability") }
    public static var concurrencySyntaxSugar: Self { Self("ConcurrencySyntaxSugar") }
    public static var compileTimeValues: Self { Self("CompileTimeValues") }
    public static var literalExpressions: Self { Self("LiteralExpressions") }
    public static var closureBodyMacro: Self { Self("ClosureBodyMacro") }
    public static var allowRuntimeSymbolDeclarations: Self { Self("AllowRuntimeSymbolDeclarations") }
    public static var lifetimes: Self { Self("Lifetimes") }
    public static var preInverseGenericsExcept: Self { Self("PreInverseGenericsExcept") }
    public static var importMacroAliases: Self { Self("ImportMacroAliases") }
    public static var swiftRuntimeAvailability: Self { Self("SwiftRuntimeAvailability") }
    public static var standaloneSwiftAvailability: Self { Self("StandaloneSwiftAvailability") }
    public static var embeddedDynamicExclusivity: Self { Self("EmbeddedDynamicExclusivity") }
    public static var typedAllocation: Self { Self("TypedAllocation") }
    public static var checkImplementationOnly: Self { Self("CheckImplementationOnly") }
    public static var enforceSPIOperatorGroup: Self { Self("EnforceSPIOperatorGroup") }
    public static var reparenting: Self { Self("Reparenting") }
    public static var underscoreOwned: Self { Self("UnderscoreOwned") }
    public static var strictAccessControl: Self { Self("StrictAccessControl") }
  }

  /// A Swift language mode, as passed to `-swift-version`.
  public struct LanguageMode {
    public var rawValue: String
    public init(_ rawValue: String) {
      self.rawValue = rawValue
    }
    public static var v4: Self { Self("4") }
    public static var v4_2: Self { Self("4.2") }
    public static var v5: Self { Self("5") }
    public static var v6: Self { Self("6") }
  }

  /// A strict concurrency checking level, as passed to `-strict-concurrency`.
  public struct StrictConcurrency {
    public var rawValue: String
    public init(_ rawValue: String) {
      self.rawValue = rawValue
    }
    public static var minimal: Self { Self("minimal") }
    public static var targeted: Self { Self("targeted") }
    public static var complete: Self { Self("complete") }
  }
}
