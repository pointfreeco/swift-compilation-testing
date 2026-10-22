import CompilationTesting
import Testing

extension BaseSuite {
  @Suite(
    .compilation(
      imports: ["DynamicLibrary"],
      record: .missing
    )
  )
  struct DynamicLibraryTests {
    @Test func `import a dynamic library product`() async {
      await assertCompilation {
        """
        func test() {
          var counter = Counter()
          counter.increment()
          print(counter.count)
        }
        """
      } diagnostics: {
        ""
      }
    }

    @Test func `diagnostics from a dynamic library product`() async {
      await assertCompilation {
        """
        func test() {
          var counter = Counter()
          increment(&counter)
        }
        """
      } diagnostics: {
        """
        import DynamicLibrary

        func test() {
          var counter = Counter()
          increment(&counter)
          ˄
          ╰─ warning: 'increment' is deprecated: replaced by 'Counter.increment()' [#DeprecatedDeclaration]
          ╰─ note: use 'Counter.increment()' instead
          ╰─ fix-it: Counter.increment
        }
        """
      }
    }
  }
}
