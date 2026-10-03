# ``CompilationTesting``

Unit test the Swift compiler's diagnostics on a snippet of Swift source code. Assert that source
compiles cleanly, or that it produces exactly the errors, warnings, and notes you expect.

Compilation tests are useful for guarantees that ordinary runtime tests cannot express:

- An API is unavailable in a particular context.
- A deprecation points users toward the correct replacement.
- A `Sendable` conformance must not be inferred.
- A value cannot escape a scope or cross a concurrency boundary.
- Code must stop compiling in a particular Swift language mode.
- A macro expands into a diagnostic or intentionally invalid code.

These guarantees are easy to break silently because a normal test suite only contains code that
compiles. CompilationTesting lets you write the non-compiling examples down as tests.

## Start here

- <doc:GettingStarted>
- <doc:TestingLibraryDiagnostics>
- <doc:Configuration>
- <doc:DiagnosticsSnapshots>
- <doc:RerecordingSnapshots>

## Installation

Add CompilationTesting to the test target that contains your compilation assertions:

```swift
.package(
  url: "https://github.com/pointfreeco/swift-compilation-testing",
  from: "0.1.0"
)
```

```swift
.product(
  name: "CompilationTesting",
  package: "swift-compilation-testing"
)
```

Also link every library target whose APIs you want to test to that same test target. Compilation
Testing can discover modules only after SwiftPM builds them as test-target dependencies.
