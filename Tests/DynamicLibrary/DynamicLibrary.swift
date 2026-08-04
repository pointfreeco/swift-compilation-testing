public struct Counter {
  public var count: Int
  public init(count: Int = 0) {
    self.count = count
  }
  public mutating func increment() {
    count += 1
  }
}

@available(*, deprecated, renamed: "Counter.increment()")
public func increment(_ counter: inout Counter) {
  counter.increment()
}
