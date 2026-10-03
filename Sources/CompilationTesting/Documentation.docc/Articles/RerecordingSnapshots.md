# Re-recording snapshots

The first time an assertion runs, the rendered diagnostics are written into the `diagnostics`
closure and the test fails. Run the test again to verify the newly recorded snapshot.

When the compiler output intentionally changes, re-record the affected snapshots by using the
``RecordMode/all`` recording strategy. You can apply it to one assertion:

```swift
await assertCompilation(record: .all) {
  """
  let value = 1 + "!"
  """
}
```

Or apply it to a test or an entire suite with the
``Testing/Trait/compilation(mode:imports:flags:record:)`` trait:

```swift
import CompilationTesting
import Testing

@Suite(.compilation(record: .all))
struct CompilationTests {
  @Test func changedDiagnostics() async {
    await assertCompilation {
      """
      let value = 1 + "!"
      """
    }
  }
}
```

For a temporary scope, use ``withCompilationTesting(mode:imports:flags:record:operation:)``:

```swift
await withCompilationTesting(record: .all) {
  await assertCompilation {
    """
    let value = 1 + "!"
    """
  }
}
```

After the snapshots have been updated, remove `.all` and run the tests again. The default
``RecordMode/missing`` strategy records only snapshots that do not yet exist, while
``RecordMode/never`` disables recording (which is useful in continuous integration).
``RecordMode/failed`` records snapshots when an assertion fails and can be useful when updating a
group of changed diagnostics.

Snapshots are written directly into the test source. Review the resulting diff before committing
it, and remember that recording changes the source file in place.
