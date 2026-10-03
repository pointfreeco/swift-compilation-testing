# Compilation Testing

[![](https://img.shields.io/badge/documentation-gray?logo=swift&logoColor=white)](https://swiftpackageindex.com/pointfreeco/swift-compilation-testing/main/documentation/compilationtesting)
[![CI](https://github.com/pointfreeco/swift-compilation-testing/workflows/CI/badge.svg)](https://github.com/pointfreeco/swift-compilation-testing/actions?query=workflow%3ACI)
[![Slack](https://img.shields.io/badge/slack-chat-informational.svg?label=Slack&logo=slack)](https://www.pointfree.co/slack-invite)

Unit test the Swift compiler's diagnostics on a snippet of Swift code. Assert that the code
compiles cleanly, or that it produces exactly the errors, warnings, and notes you expect.

## Motivation

Some of the most important guarantees a library makes are the ones enforced by the compiler: an
API that is unavailable in certain contexts, a deprecation that steers users toward the correct
usage, a value that is not allowed to escape a scope, or code that must not compile
in the Swift 6 language mode. These guarantees are easy to break silently because one cannot
write tests to prove that code does _not_ compile.

Until now!

This library lets you write tests to prove that certain code should not compile by snapshotting
the diagnostics it emits. Use the `assertCompilation` function with a string of Swift source code,
and the library compiles it, renders any diagnostics inline, and then inserts the output directly
into your test file:

```swift
import CompilationTesting

@Test func conversion() async {
  await assertCompilation {
    """
    let x = 1
    let y = x + "!"
    """
  }
}
```

When this test first runs, the compiler's diagnostics are automatically rendered inline into the
test source, at the call site:

```swift
@Test func conversion() async {
  await assertCompilation {
    """
    let x = 1
    let y = x + "!"
    """
  } diagnostics: {
    """
    let y = x + "!"
              ˄
              ╰─ error: binary operator '+' cannot be applied to operands of type 'Int' and 'String'
              ╰─ note: overloads for '+' exist with these partially matching parameter lists: (Int, Int), (String, String)
    """
  }
}
```

If the code compiles cleanly, no `diagnostics` closure is written, and the assertion simply
passes.

Modules defined in your package can be imported into your assert code snippets and their symbols
can be used:

```swift
@Test func `unavailable == and !=`() async {
  await assertCompilation {
    """
    import StructuredQueries
    @Table struct Reminder {
      let id: Int
    }
    let _ = Reminder.where { $0.id == 1 }
    """
  } diagnostics: {
    """
    import StructuredQueries
    @Table struct Reminder {
      let id: Int
    }
    let _ = Reminder.where { $0.id == 1 }
                                   ˄
                                   ╰─ error: '==' is unavailable: Use 'eq' (or 'is') instead.
    """
  }
}
```

## Documentation

The documentation for the latest unstable and stable releases is available here:

  * [`main`](https://swiftpackageindex.com/pointfreeco/swift-compilation-testing/main/documentation/compilationtesting/)
  * [0.x.x](https://swiftpackageindex.com/pointfreeco/swift-compilation-testing/~/documentation/compilationtesting/)

## Installation

You can add CompilationTesting to an SPM package by adding it as a dependency:

```swift
.package(url: "https://github.com/pointfreeco/swift-compilation-testing", from: "0.1.0"),
```

And adding the product to any test target that needs it:

```swift
.product(name: "CompilationTesting", package: "swift-compilation-testing"),
```

## License

This library is released under the MIT license. See [LICENSE](LICENSE) for details.
