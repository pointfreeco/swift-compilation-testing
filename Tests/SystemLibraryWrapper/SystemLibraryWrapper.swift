import SystemLibrary

public struct Version {
  public var rawValue: tsl_version

  public init(major: Int32, minor: Int32) {
    rawValue = tsl_version(major: major, minor: minor)
  }

  public var number: Int32 {
    tsl_version_number(rawValue)
  }
}

@available(*, deprecated, renamed: "Version.number")
public func number(of version: tsl_version) -> Int32 {
  tsl_version_number(version)
}
