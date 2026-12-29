#!/usr/bin/swift
import Foundation
import CryptoKit
import Darwin

let fm = FileManager.default
let keyDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Yet Another Goose Release Signing", isDirectory: true)
let keyFile = keyDir.appendingPathComponent("update-ed25519.private")

func die(_ message: String) -> Never { FileHandle.standardError.write(Data((message + "\n").utf8)); exit(1) }
func loadKey() throws -> Curve25519.Signing.PrivateKey {
    let d = try Data(contentsOf: keyFile)
    return try Curve25519.Signing.PrivateKey(rawRepresentation: d)
}
func sha256(_ url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer {try? handle.close()}
    var hasher = SHA256()
    while let bytes = try handle.read(upToCount: 1024 * 1024), !bytes.isEmpty {hasher.update(data:bytes)}
    return hasher.finalize().map{String(format:"%02x",$0)}.joined()
}
func validVersion(_ v:String)->Bool {
    let p=v.split(separator:".",omittingEmptySubsequences:false)
    return p.count==3 && p.allSatisfy { s in
        !s.isEmpty && s.utf8.allSatisfy { $0>=48 && $0<=57 } && (s.count==1 || s.first != "0") && UInt32(s) != nil
    }
}
let args=Array(CommandLine.arguments.dropFirst())
do {
    if args == ["--init"] {
        try fm.createDirectory(at:keyDir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        if !fm.fileExists(atPath:keyFile.path) {
            let key=Curve25519.Signing.PrivateKey()
            guard fm.createFile(atPath:keyFile.path,contents:key.rawRepresentation,attributes:[.posixPermissions:0o600]) else {die("Cannot create release key")}
        }
        // Only the public key is printed; the private release key never leaves this directory.
        let key=try loadKey()
        print(key.publicKey.rawRepresentation.base64EncodedString())
        exit(0)
    }
    guard args.count==2 || args.count==3 else {die("usage: swift sign-release.swift VERSION /path/to/Yet-Another-Goose-vVERSION-macOS-arm64.dmg [output-dir]")}
    let version=args[0]
    guard validVersion(version) else {die("Version must be canonical major.minor.patch")}
    let asset=URL(fileURLWithPath:args[1]).standardizedFileURL
    guard asset.lastPathComponent=="Yet-Another-Goose-v\(version)-macOS-arm64.dmg" else {die("DMG name must match release version")}
    let output=args.count==3 ? URL(fileURLWithPath:args[2],isDirectory:true):asset.deletingLastPathComponent()
    let size=try asset.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
    guard size.isRegularFile == true, let bytes=size.fileSize, bytes>0, bytes <= 150*1024*1024 else {die("Invalid DMG asset")}
    let key=try loadKey()
    let json:[String:Any]=[
        "schema":1, "version":version, "asset":asset.lastPathComponent, "size":bytes,
        "sha256":try sha256(asset), "bundleIdentifier":"dev.foxonwave.contextgoose", "architecture":"arm64"
    ]
    let manifest=try JSONSerialization.data(withJSONObject:json,options:[.sortedKeys])
    let signature=try key.signature(for:manifest).base64EncodedString()+"\n"
    try fm.createDirectory(at:output,withIntermediateDirectories:true)
    try manifest.write(to:output.appendingPathComponent("update-manifest.json"),options:.atomic)
    try Data(signature.utf8).write(to:output.appendingPathComponent("update-manifest.sig"),options:.atomic)
    print("Signed manifest for \(asset.lastPathComponent) (\(bytes) bytes)")
} catch {die("Release signing failed: \(error.localizedDescription)")}
