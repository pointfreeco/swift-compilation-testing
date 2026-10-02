@attached(peer)
public macro Constant() = #externalMacro(module: "TestMacrosPlugin", type: "ConstantMacro")

@attached(extension, conformances: Equatable, names: named(==))
public macro InvalidDeriveEquatable() =
  #externalMacro(module: "TestMacrosPlugin", type: "InvalidDeriveEquatableMacro")

@attached(memberAttribute)
public macro DeriveEquatable() =
  #externalMacro(module: "TestMacrosPlugin", type: "DeriveEquatableMacro")

@attached(peer)
public macro EquatableCheck<T: Equatable>(_ type: T.Type) =
  #externalMacro(module: "TestMacrosPlugin", type: "EquatableCheckPassMacro")

@attached(peer)
public macro EquatableCheck<T>(_ type: T.Type) =
  #externalMacro(module: "TestMacrosPlugin", type: "EquatableCheckFailMacro")
