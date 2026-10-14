import CompilationTesting
import Testing

@Suite struct SwiftFlagTests {
  @Test func `experimental feature flag`() async {
    await assertCompilation(flags: [.enableExperimentalFeature(.moveOnlyClasses)]) {
      "class Value: ~Copyable {}"
    } diagnostics: {
      """
      class Value: ~Copyable {}
            ˄
            ╰─ error: classes cannot be '~Copyable'
      """
    }
  }

  @Test func `upcoming feature flag`() async {
    await assertCompilation(
      flags: [.languageMode(.v5), .enableUpcomingFeature(.existentialAny)]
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

  @Test func `known upcoming feature`() {
    #expect(
      SwiftFlag.enableUpcomingFeature(.existentialAny).arguments
        == ["-enable-upcoming-feature", "ExistentialAny"]
    )
  }

  @Test func `known experimental feature`() {
    #expect(
      SwiftFlag.enableExperimentalFeature(.embedded).arguments
        == ["-enable-experimental-feature", "Embedded"]
    )
  }

  @Test func `custom feature remains supported`() {
    #expect(
      SwiftFlag.enableUpcomingFeature("FutureFeature").arguments
        == ["-enable-upcoming-feature", "FutureFeature"]
    )
  }
}
