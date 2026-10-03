# Configuration

Compilation settings can be supplied to one assertion or scoped over a test or suite. Settings
from an outer scope are inherited by inner scopes. Imports and flags accumulate; a mode supplied
by an inner scope replaces the inherited mode.

## Compilation mode

Source is compiled as a library by default. This gives declarations module-scope semantics and
rejects executable statements at the top level:

```swift
await assertCompilation(flags: [.languageMode(.v6)]) {
  """
  var count = 0
  """
} diagnostics: {
  // The mutable global diagnostic appears here.
}
```

Use ``CompilationMode/main`` when testing an executable-style snippet:

```swift
await assertCompilation(mode: .main) {
  """
  var count = 0
  count += 1
  """
}
```

## Imports and compiler flags

Imports are module names and are automatically written as `import` declarations:

```swift
await assertCompilation(
  imports: ["Foundation", "MyLibrary"],
  flags: [.languageMode(.v6), .warningsAsErrors]
) {
  """
  // ...
  """
}
```

Typed ``SwiftFlag`` values cover common SwiftPM settings, and string literals can be used for
flags not represented by the typed API:

```swift
await assertCompilation(flags: [.languageMode(.v6), "-warnings-as-errors"]) {
  // ...
}
```

Use ``SwiftFlag/warningsAsErrors`` and ``SwiftFlag/noWarningsAsErrors`` to control warning
handling. Since flags are passed in order, a more specific ``SwiftFlag/noWarningsAsErrors`` can
override an inherited ``SwiftFlag/warningsAsErrors`` setting.

Flags are passed to `swiftc` after automatically discovered module-search flags. Call-site flags
are appended after scoped flags, allowing the compiler's usual last-flag-wins behavior. The
compiler executable comes from `SWIFT_EXEC` when that environment variable is set; otherwise the
`swiftc` found on `PATH` is used.

## Recording snapshots

Snapshots are recorded in `.missing` mode by default: a missing snapshot is written into the test
source, while existing snapshots are verified. Use ``RecordMode/all`` when intentionally updating
existing diagnostics:

```swift
await assertCompilation(record: .all) {
  """
  let value = 1 + "!"
  """
}
```

The other modes are ``RecordMode/failed``, which records failed assertions, and
``RecordMode/never``, which never writes snapshots. The latter is useful in continuous integration.

## Suite and operation scopes

The ``Trait/compilation(mode:imports:flags:record:)`` trait applies configuration to a test or
suite:

```swift
@Suite(
  .compilation(
    imports: ["MyLibrary"],
    flags: [.languageMode(.v6)],
    record: .never
  )
)
struct FeatureTests {
  // Every assertion inherits the configuration.
}
```

For an arbitrary operation, use ``withCompilationTesting(mode:imports:flags:record:operation:)``:

```swift
withCompilationTesting(
  imports: ["MyLibrary"],
  flags: [.languageMode(.v6)],
  record: .all
) {
  // Assertions performed here inherit the configuration.
}
```

The same scope is useful for XCTest. Wrap `super.invokeTest()` to apply settings to every test in
an XCTest case:

```swift
import XCTest

final class FeatureTests: XCTestCase {
  override func invokeTest() {
    withCompilationTesting(
      imports: ["MyLibrary"],
      flags: [.languageMode(.v6)]
    ) {
      super.invokeTest()
    }
  }
}
```
