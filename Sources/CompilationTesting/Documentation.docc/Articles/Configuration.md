# Configuration

Learn how you can configure the environment code snippets are compiled in.

It is possible to configure the complication environment for your code snippets, and it can be done
for each 
[`assertCompilation`](<doc:assertCompilation(mode:imports:flags:message:record:of:diagnostics:fileID:file:function:line:column:)>)
or for an entire `@Test` or `@Suite`.

To configure a particular `assertCompilation`, simply pass additional arguments to the function:

```swift
await assertCompilation(mode: …, imports: …, flags: …, record: …) {
  // ...
}
```

To configure an entire `@Test` or `@Suite`, use the   [`.compilation`](<doc:Testing/Trait/compilation(mode:imports:flags:target:toolchain:record:)>) test trait:

```swift
@Suite(
 .compilation(mode: …, imports: …, flags: …, record: …)
)
struct MySuite {
  @Test(
    .compilation(mode: …, imports: …, flags: …, record: …)
  )
  func test() async {
    // ...
  }
}
```

## Compilation mode

Source is compiled as a library by default. This gives declarations module-scope semantics and
rejects executable statements at the top level:

```swift
await assertCompilation(flags: [.languageMode(.v6)]) {
  """
  var count = 0
  """
} diagnostics: {
  """
  var count = 0
      ˄
      ╰─ error: var 'count' is not concurrency-safe because it is nonisolated global shared mutable state [#MutableGlobalVariable]
  """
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
