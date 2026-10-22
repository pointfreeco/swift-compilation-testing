import CompilationTesting
import Testing

extension BaseSuite {
  @Suite(.compilation(flags: [.languageMode(.v6)]))
  struct CompilationTraitTests {
    @Test func `suite trait`() async {
      await assertCompilation {
        """
        class Counter {
          static var shared = Counter()
        }
        """
      } diagnostics: {
        """
        class Counter {
          static var shared = Counter()
                     ˄
                     ╰─ error: static property 'shared' is not concurrency-safe because it is nonisolated global shared mutable state [#MutableGlobalVariable]
                     ╰─ note: convert 'shared' to a 'let' constant to make 'Sendable' shared state immutable
                     ╰─ fix-it: let
                     ╰─ note: add '@MainActor' to make static property 'shared' part of global actor 'MainActor'
                     ╰─ fix-it: @MainActor
                     ╰─ note: disable concurrency-safety checks if accesses are protected by an external synchronization mechanism
                     ╰─ fix-it: nonisolated(unsafe)
        }
        """
      }
    }

    @Test(.compilation(flags: [.languageMode(.v5), .noWarningsAsErrors]))
    func `test trait flags overrides suite trait flags`() async {
      // Compiles with no diagnostics
      await assertCompilation {
        """
        class Counter {
          static var shared = Counter()
        }
        """
      } diagnostics: {
        ""
      }
    }

    @Test(.compilation(mode: .main))
    func `test trait compilation mode overrides suite compilation mode`() async {
      await assertCompilation {
        """
        var count = 0
        count += 1
        """
      } diagnostics: {
        ""
      }
    }

    @Test(.compilation(imports: ["Foundation"]))
    func `test trait adds imports`() async {
      await assertCompilation {
        """
        func use(_: URL?) {}
        """
      } diagnostics: {
        ""
      }
    }

    @Test func `callsite flags are merged with test trait flags`() async {
      await assertCompilation(flags: [.warningsAsErrors]) {
        """
        class Counter {
          static var shared = Counter()
        }
        func greet() {
          let name = "Blob"
        }
        """
      } diagnostics: {
        """
        class Counter {
          static var shared = Counter()
                     ˄
                     ╰─ error: static property 'shared' is not concurrency-safe because it is nonisolated global shared mutable state [#MutableGlobalVariable]
                     ╰─ note: convert 'shared' to a 'let' constant to make 'Sendable' shared state immutable
                     ╰─ fix-it: let
                     ╰─ note: add '@MainActor' to make static property 'shared' part of global actor 'MainActor'
                     ╰─ fix-it: @MainActor
                     ╰─ note: disable concurrency-safety checks if accesses are protected by an external synchronization mechanism
                     ╰─ fix-it: nonisolated(unsafe)
        }
        func greet() {
          let name = "Blob"
              ˄
              ╰─ error: initialization of immutable value 'name' was never used; consider replacing with assignment to '_' or removing it [#NoUsage]
              ╰─ fix-it: _
        }
        """
      }
    }

    @Test(.compilation(imports: ["Foundation"]))
    func `automatic imports accumulate`() async {
      await withCompilationTesting(imports: ["Synchronization"]) {
        await assertCompilation(imports: ["Observation"]) {
          """
          @Observable class Model {
            let date = Mutex(Date())
          }
          """
        } diagnostics: {
          ""
        }
      }
    }
  }
}
