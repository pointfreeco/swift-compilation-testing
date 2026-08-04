/// The kind of Swift source file to compile.
public enum CompilationMode: Sendable {
  /// Compile declarations with library semantics and reject top-level executable statements.
  case library

  /// Compile a `main.swift` file that permits top-level executable statements.
  case main

  var fileName: String {
    switch self {
    case .library: "Source.swift"
    case .main: "main.swift"
    }
  }

  var flags: [String] {
    switch self {
    case .library: ["-parse-as-library"]
    case .main: []
    }
  }
}
