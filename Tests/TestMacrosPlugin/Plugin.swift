import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxMacros

@main
struct TestMacrosPlugin: CompilerPlugin {
  let providingMacros: [any Macro.Type] = [
    ConstantMacro.self,
    DeriveEquatableMacro.self,
    EquatableCheckPassMacro.self,
    EquatableCheckFailMacro.self,
    InvalidDeriveEquatableMacro.self,
  ]
}
