import CryptoKit
import Foundation

// Run manually on the release Mac. Only the public key belongs in Git.
let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  ".config/current-release")
let keyFile = folder.appendingPathComponent("signing.key")
let publicFile = URL(fileURLWithPath: "Packaging/update-public.key")
let args = CommandLine.arguments
guard args.count == 2 else {
  print("Pass --initialize or a release file")
  exit(1)
}
if args[1] == "--initialize" {
  guard !FileManager.default.fileExists(atPath: publicFile.path) else {
    print("A trust anchor already exists.")
    exit(1)
  }
  try FileManager.default.createDirectory(
    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  let key = Curve25519.Signing.PrivateKey()
  umask(0o077)
  try key.rawRepresentation.write(to: keyFile, options: .withoutOverwriting)
  try key.publicKey.rawRepresentation.write(to: publicFile, options: .withoutOverwriting)
  exit(0)
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: keyFile))
guard try Data(contentsOf: publicFile) == key.publicKey.rawRepresentation else {
  print("Wrong release key")
  exit(1)
}
let file = URL(fileURLWithPath: args[1])
let signature = try key.signature(for: Data(contentsOf: file))
try signature.write(to: file.appendingPathExtension("sig"), options: .atomic)
