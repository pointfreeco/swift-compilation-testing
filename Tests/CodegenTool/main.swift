import CodegenFixtures

var checksum = Checksum()
checksum.update(Array(CommandLine.arguments.joined().utf8))
print(checksum.value, sum(CommandLine.arguments.map(\.count)), twice(21), thrice(14))
