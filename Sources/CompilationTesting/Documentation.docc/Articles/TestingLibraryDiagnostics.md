# Testing your library's diagnostics

The modules built for the test target are automatically made available to compilation snippets.
This lets you test the public surface of your own library, including unavailable APIs,
deprecations, concurrency diagnostics, and macro diagnostics.

The library target you want to test must be linked to the test target first. Add the library's
target or product to the test target's `dependencies` in `Package.swift`; merely having the
library elsewhere in the package is not enough:

```swift
.testTarget(
  name: "MyLibraryTests",
  dependencies: [
    "CompilationTesting",
    "MyLibrary"
  ]
)
```

Once the test target builds that dependency, CompilationTesting discovers its module search path
automatically. If the dependency is not linked to the test target, `import MyLibrary` in a snippet
cannot be resolved.

For example, a test can assert that an unavailable operator produces the intended migration
message:

```swift
@Test func unavailableOperator() async {
  await assertCompilation {
    """
    import MyLibrary
    let _ = MyTable.where { $0.id == 1 }
    """
  } diagnostics: {
    """
    import MyLibrary
    let _ = MyTable.where { $0.id == 1 }
                             ˄
                             ╰─ error: '==' is unavailable: Use 'eq' instead.
    """
  }
}
```

Modules can be added automatically when many snippets use the same imports:

```swift
await assertCompilation(imports: ["MyLibrary"]) {
  """
  useDeprecatedAPI()
  """
}
```

Configured imports are prepended verbatim to the source passed to `swiftc`, and therefore appear
in diagnostic snapshots. Imports from nested scopes accumulate, including repeated imports.

Macro implementation executables built with the test target are also discovered automatically, so
snippets can exercise diagnostics emitted by your macros:

```swift
await assertCompilation(imports: ["MyMacros"]) {
  """
  @MyMacro
  struct Feature {}
  """
}
```
