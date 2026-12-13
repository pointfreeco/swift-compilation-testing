import Foundation

/// A file the compiler emitted for a snippet: SIL, LLVM IR, assembly, an object file, or a linked
/// executable.
///
/// A ``CompilerOutput`` reads an artifact into the value an assertion checks. The artifact's file
/// exists only while the output reads it.
public struct CompilerArtifact: Sendable {
  /// The kind of file the compiler emits.
  public struct Kind: Sendable, Hashable, CustomStringConvertible {
    enum Value: Sendable, Hashable {
      case rawSIL, sil, ir, assembly, object, executable
    }
    let value: Value

    /// Raw SIL, before mandatory and optimization passes (`-emit-silgen`).
    public static let rawSIL = Self(value: .rawSIL)
    /// Canonical SIL (`-emit-sil`), optimized when the flags ask for optimization.
    public static let sil = Self(value: .sil)
    /// LLVM IR (`-emit-ir`).
    public static let ir = Self(value: .ir)
    /// Assembly (`-S`).
    public static let assembly = Self(value: .assembly)
    /// An object file (`-c`).
    public static let object = Self(value: .object)
    /// A linked executable. The snippet needs a `main.swift` or an `@main` entry point.
    public static let executable = Self(value: .executable)

    var arguments: [String] {
      switch value {
      case .rawSIL: ["-emit-silgen"]
      case .sil: ["-emit-sil"]
      case .ir: ["-emit-ir"]
      case .assembly: ["-S"]
      case .object: ["-c"]
      case .executable: ["-emit-executable"]
      }
    }

    var fileName: String {
      switch value {
      case .rawSIL, .sil: "Source.sil"
      case .ir: "Source.ll"
      case .assembly: "Source.s"
      case .object: "Source.o"
      case .executable: "Source"
      }
    }

    public var description: String {
      switch value {
      case .rawSIL: "raw SIL"
      case .sil: "SIL"
      case .ir: "LLVM IR"
      case .assembly: "assembly"
      case .object: "object file"
      case .executable: "executable"
      }
    }
  }

  /// The kind of file this is.
  public let kind: Kind
  /// The location of the emitted file.
  public let url: URL
  /// The toolchain that emitted it.
  public let toolchain: Toolchain
  /// The target it was compiled for, or `nil` for the compiler's default.
  public let target: CompilationTarget?
  /// The compiler's standard error: warnings and remarks.
  public let compilerOutput: String

  /// The file's contents as text. Meaningful for SIL, IR, and assembly.
  public func text() throws -> String {
    try String(contentsOf: url, encoding: .utf8)
  }

  /// Rewrites every mangled Swift symbol in a text with its simplified demangled name, using the
  /// toolchain's `swift-demangle`.
  public func demangle(_ text: String) async throws -> String {
    guard text.contains("$s") || text.contains("$S") else { return text }
    let demangler = try await toolchain.tool("swift-demangle")
    var output = try await runChecked(demangler, ["--simplified"], input: text)
    if text.hasSuffix("\n") == false, output.hasSuffix("\n") { output.removeLast() }
    return output
  }

  /// Runs the toolchain's `llvm-objdump` on the artifact with the given arguments.
  public func objdump(_ arguments: [String]) async throws -> String {
    let objdump = try await toolchain.tool("llvm-objdump", "objdump")
    return try await runChecked(objdump, arguments + [url.path])
  }
}
