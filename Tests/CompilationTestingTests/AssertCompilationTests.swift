import CompilationTesting
import Testing

extension BaseSuite {
  @Suite struct AssertCompilationTests {
    @Test func `compilation failure`() async {
      await assertCompilation(flags: [.languageMode(.v6)]) {
        """
        var count = 0
        """
      } diagnostics: {
        """
        var count = 0
            ˄
            ╰─ error: var 'count' is not concurrency-safe because it is nonisolated global shared mutable state [#MutableGlobalVariable]
            ╰─ note: convert 'count' to a 'let' constant to make 'Sendable' shared state immutable
            ╰─ fix-it: let
            ╰─ note: add '@MainActor' to make var 'count' part of global actor 'MainActor'
            ╰─ fix-it: @MainActor
            ╰─ note: disable concurrency-safety checks if accesses are protected by an external synchronization mechanism
            ╰─ fix-it: nonisolated(unsafe)
        """
      }
      
      await assertCompilation {
        """
        #error("This is a compilation error")
        """
      } diagnostics: {
        """
        #error("This is a compilation error")
               ˄
               ╰─ error: This is a compilation error
        """
      }
    }
    @Test func `compilation warning`() async {
      await assertCompilation {
        """
        #warning("This is a compilation warning")
        """
      } diagnostics: {
        """
        #warning("This is a compilation warning")
                 ˄
                 ╰─ warning: This is a compilation warning
        """
      }
    }

    @Test func `compilation fix-it`() async {
      await assertCompilation(mode: .main) {
        """
        @available(*, unavailable, renamed: "newAPI")
        func oldAPI() {}

        oldAPI()
        """
      } diagnostics: {
        """
        @available(*, unavailable, renamed: "newAPI")
        func oldAPI() {}
             ˄
             ╰─ note: 'oldAPI()' has been explicitly marked unavailable here

        oldAPI()
        ˄
        ╰─ error: 'oldAPI()' has been renamed to 'newAPI'
        ╰─ fix-it: newAPI
        """
      }
    }

    @Test func `no compilation diagnostics`() async {
      await assertCompilation {
        """
        let x = 1
        let y = x + 1
        """
      }
    }

    @Test func `source is parsed as a library`() async {
      await assertCompilation(flags: [.languageMode(.v6)]) {
        """
        var count = 0
        """
      } diagnostics: {
        """
        var count = 0
            ˄
            ╰─ error: var 'count' is not concurrency-safe because it is nonisolated global shared mutable state [#MutableGlobalVariable]
            ╰─ note: convert 'count' to a 'let' constant to make 'Sendable' shared state immutable
            ╰─ fix-it: let
            ╰─ note: add '@MainActor' to make var 'count' part of global actor 'MainActor'
            ╰─ fix-it: @MainActor
            ╰─ note: disable concurrency-safety checks if accesses are protected by an external synchronization mechanism
            ╰─ fix-it: nonisolated(unsafe)
        """
      }
    }

    @Test func `source can be parsed as main`() async {
      await assertCompilation(mode: .main, flags: [.languageMode(.v6)]) {
        """
        var count = 0
        count += 1
        """
      }
    }

    @Test func `compilation flags: Swift 5 mode`() async {
      await assertCompilation(flags: [.languageMode(.v5)]) {
        """
        class Counter {}
        enum Sharing { static var counter = Counter() }
        """
      }
    }

    @Test func `compilation flags: Swift 6 mode`() async {
      await assertCompilation(flags: [.languageMode(.v6)]) {
        """
        class Counter {}
        enum Sharing { static var counter = Counter() }
        """
      } diagnostics: {
        """
        class Counter {}
        enum Sharing { static var counter = Counter() }
                                  ˄
                                  ╰─ error: static property 'counter' is not concurrency-safe because it is nonisolated global shared mutable state [#MutableGlobalVariable]
                                  ╰─ note: convert 'counter' to a 'let' constant to make 'Sendable' shared state immutable
                                  ╰─ fix-it: let
                                  ╰─ note: add '@MainActor' to make static property 'counter' part of global actor 'MainActor'
                                  ╰─ fix-it: @MainActor
                                  ╰─ note: disable concurrency-safety checks if accesses are protected by an external synchronization mechanism
                                  ╰─ fix-it: nonisolated(unsafe)
        """
      }
    }

    @Test func `compilation flags: Default main actor isolation`() async {
      await assertCompilation(
        flags: [.languageMode(.v6), .defaultIsolation(MainActor.self)]
      ) {
        """
        class Model {
          var count = 0
        }
        func send(_ value: some Sendable) {}
        func test() {
          send(Model())
        }
        """
      }
    }

    @Test func `compilation flags: Default nonisolated`() async {
      await assertCompilation(flags: [.languageMode(.v6)]) {
        """
        class Model {
          var count = 0
        }
        func send(_ value: some Sendable) {}
        func test() {
          send(Model())
        }
        """
      } diagnostics: {
        """
        class Model {
              ˄
              ╰─ note: class 'Model' does not conform to the 'Sendable' protocol
          var count = 0
        }
        func send(_ value: some Sendable) {}
        func test() {
          send(Model())
          ˄
          ╰─ error: type 'Model' does not conform to the 'Sendable' protocol
        }
        """
      }
    }

    @Test func `import a dependency`() async {
      await assertCompilation {
        """
        import SnapshotTesting
        func test() {
          SnapshotTesting.diffTool = .ksdiff
        }
        """
      } diagnostics: {
        """
        import SnapshotTesting
        func test() {
          SnapshotTesting.diffTool = .ksdiff
                          ˄
                          ╰─ warning: 'diffTool' is deprecated: Use 'withSnapshotTesting' to customize the diff tool. See the documentation for more information. [#DeprecatedDeclaration]
        }
        """
      }
    }

    @Test func `automatic imports accumulate`() async {
      await withCompilationTesting(imports: ["Foundation"]) {
        await assertCompilation(imports: ["TestMacros"]) {
          """
          func use(_: URL?) {}
          @Constant
          var count = 0
          """
        } diagnostics: {
          """
          import Foundation
          import TestMacros

          func use(_: URL?) {}
          @Constant
          var count = 0
          ˄
          ╰─ error: '@Constant' can only be applied to 'let' declarations (from macro 'Constant')
          """
        }
      }
    }

    @Test func `errors emitted by macros`() async {
      await assertCompilation {
        """
        import TestMacros

        @Constant
        var count = 0
        """
      } diagnostics: {
        """
        import TestMacros

        @Constant
        var count = 0
        ˄
        ╰─ error: '@Constant' can only be applied to 'let' declarations (from macro 'Constant')
        """
      }
    }

    @Test func `macro with no diagnostics`() async {
      await assertCompilation {
        """
        import TestMacros

        @Constant let count = 0
        """
      }
    }

    @Test func `invalid Equatable conformance generated by a macro`() async {
      await assertCompilation {
        """
        import TestMacros

        struct NonEquatable {}

        @InvalidDeriveEquatable
        struct User {
          var name: String
          var avatar: NonEquatable
        }
        """
      } diagnostics: {
        """
        import TestMacros
                        ˄
                        ╰─ note: where 'Self' = 'NonEquatable'

        struct NonEquatable {}
                              ˄
                              ╰─ error: referencing operator function '==' on 'Equatable' requires that 'NonEquatable' conform to 'Equatable'

        @InvalidDeriveEquatable
        struct User {
          var name: String
          var avatar: NonEquatable
        }
        """
      }
    }

    @Test func `errors emitted by macros applied by other macros`() async {
      await assertCompilation {
        """
        import TestMacros

        struct NonEquatable {}

        @DeriveEquatable
        struct User {
          var name: String
          var avatar: NonEquatable
        }
        """
      } diagnostics: {
        """
        import TestMacros

        struct NonEquatable {}

        @DeriveEquatable
        struct User {
          var name: String
          var avatar: NonEquatable
          ˄
          ╰─ error: 'NonEquatable' does not conform to 'Equatable' (from macro 'EquatableCheck')
        }
        """
      }
    }

    @Test func `compilation flags: mixed static and strings`() async {
      await assertCompilation(flags: [.languageMode(.v6), "-warnings-as-errors"]) {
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

    @Test func `override settings using 'withCompilationTesting'`() async {
      await withCompilationTesting(flags: [.languageMode(.v6)]) {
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
    }

    @Test func `override compilation mode using 'withCompilationTesting'`() async {
      await withCompilationTesting(mode: .main) {
        await assertCompilation {
          """
          var count = 0
          count += 1
          """
        }
      }
    }

    @Test func `non-existent Swift flag`() async {
      await assertCompilation(flags: ["-non-existent-flag"]) {
        """
        let x = 1
        """
      } diagnostics: {
        """
        Failed to compile: 'swiftc' terminated with status exited(1): …

        error: unknown argument: '-non-existent-flag'

        """
      }
    }

    @Test func `strict memory safety`() async {
      await assertCompilation(flags: [.strictMemorySafety]) {
        """
        @unsafe let count = 0
        let copy = count
        """
      } diagnostics: {
        """
        @unsafe let count = 0
        let copy = count
                   ˄
                   ╰─ warning: expression uses unsafe constructs but is not marked with 'unsafe' [#StrictMemorySafety]
                   ╰─ fix-it: unsafe
                   ╰─ note: reference to unsafe let 'count'
        """
      }
    }

    @Test func `experimental feature flag`() async {
      await assertCompilation(flags: [.enableExperimentalFeature("MoveOnlyClasses")]) {
        "class Value: ~Copyable {}"
      } 
    }

    @Test func `upcoming feature flag`() async {
      await assertCompilation(
        flags: [.languageMode(.v5), .enableUpcomingFeature("ExistentialAny")]
      ) {
        """
        protocol Value {}
        let value: Value? = nil
        """
      } diagnostics: {
        """
        protocol Value {}
        let value: Value? = nil
                   ˄
                   ╰─ warning: use of protocol 'Value' as a type must be written 'any Value'; this will be an error in a future Swift language mode [#ExistentialAny]
                   ╰─ fix-it: any Value
        """
      }
    }

  }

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
      }
    }

    @Test(.compilation(mode: .main))
    func `test trait compilation mode overrides suite compilation mode`() async {
      await assertCompilation {
        """
        var count = 0
        count += 1
        """
      }
    }

    @Test(.compilation(imports: ["Foundation"]))
    func `test trait adds imports`() async {
      await assertCompilation {
        """
        func use(_: URL?) {}
        """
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
  }
}
