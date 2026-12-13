/// A running checksum: public API whose work happens in an internal helper.
public struct Checksum {
  public private(set) var value: UInt32 = 0

  public init() {}

  public mutating func update(_ bytes: [UInt8]) {
    value = fold(bytes, into: value)
  }
}

/// An internal function kept out of line, so its machine code can be inspected.
@inline(never)
func fold(_ bytes: [UInt8], into seed: UInt32) -> UInt32 {
  var accumulator = seed
  for byte in bytes {
    accumulator = accumulator &* 31 &+ UInt32(byte)
  }
  return accumulator
}

/// A loop the optimizer vectorizes.
public func sum(_ values: [Int]) -> Int {
  var total = 0
  for value in values { total &+= value }
  return total
}

/// Inlinable generic code: clients get its body, and the module also emits a copy.
@inlinable
public func twice<T: Numeric>(_ value: T) -> T { value + value }

/// Generic code emitted only into clients.
@export(implementation)
public func thrice<T: Numeric>(_ value: T) -> T { value + value + value }
