import Foundation
import Subprocess

#if canImport(System)
  import System
#else
  import SystemPackage
#endif

struct ProcessResult {
  var isSuccess: Bool
  var status: String
  var standardOutput: String
  var standardError: String
}

func runProcess(
  _ executable: Subprocess.Executable,
  _ arguments: [String],
  input: String? = nil,
  workingDirectory: URL? = nil
) async throws -> ProcessResult {
  let workingDirectory = workingDirectory.map { FilePath($0.path) }
  if let input {
    let result = try await Subprocess.run(
      executable,
      arguments: Arguments(arguments),
      workingDirectory: workingDirectory,
      input: .string(input),
      output: .string(limit: .max),
      error: .string(limit: .max)
    )
    return ProcessResult(
      isSuccess: result.terminationStatus.isSuccess,
      status: "\(result.terminationStatus)",
      standardOutput: result.standardOutput,
      standardError: result.standardError
    )
  } else {
    let result = try await Subprocess.run(
      executable,
      arguments: Arguments(arguments),
      workingDirectory: workingDirectory,
      output: .string(limit: .max),
      error: .string(limit: .max)
    )
    return ProcessResult(
      isSuccess: result.terminationStatus.isSuccess,
      status: "\(result.terminationStatus)",
      standardOutput: result.standardOutput,
      standardError: result.standardError
    )
  }
}

struct ToolError: Error, CustomStringConvertible {
  var description: String
}

/// Runs a tool and returns its standard output, throwing its standard error if it fails.
func runChecked(
  _ executable: Subprocess.Executable,
  _ arguments: [String],
  input: String? = nil,
  workingDirectory: URL? = nil
) async throws -> String {
  let result = try await runProcess(
    executable,
    arguments,
    input: input,
    workingDirectory: workingDirectory
  )
  guard result.isSuccess
  else {
    throw ToolError(
      description: """
        '\(executable)' terminated with status \(result.status): …

        \(result.standardError)
        """
    )
  }
  return result.standardOutput
}

/// A cache of asynchronously computed values, each computed once per key.
final class AsyncCache<Key: Hashable & Sendable, Value: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var tasks: [Key: Task<Value, any Error>] = [:]

  func value(
    for key: Key,
    _ compute: @escaping @Sendable () async throws -> Value
  ) async throws -> Value {
    try await task(for: key, compute).value
  }

  private func task(
    for key: Key,
    _ compute: @escaping @Sendable () async throws -> Value
  ) -> Task<Value, any Error> {
    lock.lock()
    defer { lock.unlock() }
    let task = tasks[key] ?? Task { try await compute() }
    tasks[key] = task
    return task
  }
}
