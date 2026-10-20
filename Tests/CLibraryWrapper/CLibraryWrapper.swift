import CLibrary

public struct Size {
  public var rawValue: tcl_size

  public init(width: Int32, height: Int32) {
    rawValue = tcl_size(width: width, height: height)
  }

  public var area: Int32 {
    tcl_area(rawValue)
  }
}

@available(*, deprecated, renamed: "Size.area")
public func area(of size: tcl_size) -> Int32 {
  tcl_area(size)
}
