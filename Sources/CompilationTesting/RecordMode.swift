import SnapshotTesting

/// Controls when compilation diagnostic snapshots are written back to test source files.
public enum RecordMode: Sendable {
  /// Records every snapshot, replacing snapshots that already exist.
  case all

  /// Records snapshots when an assertion fails.
  case failed

  /// Records only snapshots that do not already exist.
  case missing

  /// Never records snapshots. Missing snapshots fail the test.
  case never
}

extension RecordMode {
  var snapshotTestingRecord: SnapshotTestingConfiguration.Record {
    switch self {
    case .all: .all
    case .failed: .failed
    case .missing: .missing
    case .never: .never
    }
  }
}
