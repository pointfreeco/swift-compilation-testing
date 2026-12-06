# Testing your library's diagnostics

Learn how to write tests against your library's compile-time diagnostics.

The modules built for the test target are automatically made available to the snippets compiled
by 
[`assertCompilation`](<doc:assertCompilation(mode:imports:flags:message:record:of:diagnostics:fileID:file:function:line:column:)>).
This lets you test the public surface of your own library, including unavailable APIs,
deprecations, concurrency diagnostics, and macro diagnostics.

To use this library, create a test target that simultaneously links the library you want to test
_and_ CompilationTesting:

```swift
.testTarget(
  name: "MyLibraryTests",
  dependencies: [
    "MyLibrary"
    .product(name: "CompilationTesting", package: "swift-compilation-testing"),
  ]
)
```

Once the test target builds that dependency, CompilationTesting discovers its module search path
automatically, including C modules, system libraries, and macro plugins.

For example, a test can assert against an unavailable API in MyLibrary like so:

```swift
@Test func unavailableOperator() async {
  await assertCompilation {
    """
    import MyLibrary
    let _ = magic()
    """
  } diagnostics: {
    """
    import MyLibrary
    let _ = magic()
                 ˄
                 ╰─ error: 'magic' is unavailable: Use 'noMagic' instead.
    """
  }
}
```

Macro plugins in MyLibrary are also usable in `assertCompilation`:

```swift
await assertCompilation {
  """
  import MyLibrary
  
  @MyMacro
  actor Feature {}
  """
} diagnostics: {
  """
  import MyLibrary
  
  @MyMacro
  ˄
  ╰─ error: '@MyMacro' cannot be applied to actors
  actor Feature {}
  """
}
```
