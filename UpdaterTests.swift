import Foundation
import CryptoKit
import AppKit

@main
struct UpdaterTests {
    @MainActor
    static func main() throws {
        var passed=0
        func check(_ condition:@autoclosure ()->Bool,_ message:String) {
            precondition(condition(),message)
            passed+=1
        }
        func expectError(_ message:String,_ body:()throws->Void){
            do{try body();fatalError("Expected rejection: "+message)}
            catch{passed+=1}
        }
        let start = GooseUpdateProgress.downloading(received: 0, total: 100)
        let halfway = GooseUpdateProgress.downloading(received: 50, total: 100)
        let done = GooseUpdateProgress.downloading(received: 100, total: 100)
        check(start.fraction==0 && halfway.fraction==0.5 && done.fraction==1,"download progress uses signed bytes")
        check(halfway.detail.contains("50%"),"download shows percentage")
        check(GooseUpdateProgress.downloading(received: 0, total: 0).fraction==nil,"unknown total is indeterminate")
        check(halfway.follows(start) && !start.follows(halfway),"download updates cannot regress")
        check(!GooseUpdateProgress.downloading(received: 90, total: 200).follows(halfway),"download cannot change signed denominator")
        check(GooseUpdateProgress.verifyingDownload.follows(done) && GooseUpdateProgress.verifyingDownload.fraction==nil,"verification is indeterminate")
        check(!done.follows(.verifyingDownload),"late download event cannot replace verification")
        let stages = GooseUpdateProgress.InstallStep.allCases.map(GooseUpdateProgress.installing)
        check(stages.count==8 && stages.first?.fraction==0 && stages.last?.fraction==1,"installation shows checkpoint completion")
        check(zip(stages.dropFirst(),stages).allSatisfy{ $0.0.follows($0.1) && !$0.1.follows($0.0) },"installation checkpoints monotonic")
        check(stages[4].detail.contains("5 из 8"),"installation reports current step")
        if CommandLine.arguments.contains("--progress-ui") {
            _ = NSApplication.shared
            NSApp.appearance = NSAppearance(named: .aqua)
            let app = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("dist/Yet Another Goose.app")
            if FileManager.default.fileExists(atPath:app.path) { NSApp.applicationIconImage = NSWorkspace.shared.icon(forFile:app.path) }
            let panel = GooseUpdateProgressWindow(version:"0.21.0",size:100)
            panel.update(halfway)
            check(panel.progress==halfway,"native panel accepts download update")
            func snapshot(_ name: String) {
                guard let view = panel.panel.contentView else { return }
                view.wantsLayer = true
                view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until:Date(timeIntervalSinceNow:0.5))
                view.displayIfNeeded()
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { return }
                view.cacheDisplay(in:view.bounds,to:bitmap)
                if let png = bitmap.representation(using:.png,properties:[:]) {
                    try? png.write(to:URL(fileURLWithPath:"/tmp/goose-updater-\(name).png"))
                }
            }
            snapshot("download")
            panel.update(.verifyingDownload)
            panel.update(done)
            check(panel.progress == .verifyingDownload,"native panel rejects late download update")
            panel.update(.installing(.stage))
            check(panel.progress == .installing(.stage),"native panel accepts installer checkpoint")
            snapshot("install")
            panel.close()
            check(!panel.panel.isVisible,"panel closes without installing")
            print("UPDATER_PROGRESS_UI_OK")
            print("UPDATER_TESTS_OK: \(passed) checks")
            return
        }
        check(GooseUpdateCheckPolicy.interval==3600,"hourly background polling")
        check(GooseUpdateCheckPolicy.isSkipped(GooseUpdateVersion("0.21.1")!,stored:"0.21.1"),"skip version suppresses exact candidate")
        check(!GooseUpdateCheckPolicy.isSkipped(GooseUpdateVersion("0.21.2")!,stored:"0.21.1"),"next version remains eligible")
        check(!GooseUpdateCheckPolicy.isSkipped(GooseUpdateVersion("0.21.1")!,stored:nil),"no skip by default")
        let version=GooseUpdateVersion("0.10.0")!
        check(version>GooseUpdateVersion("0.9.0")!,"semver compares numeric components")
        check(GooseUpdateVersion("v0.10.0",allowTag:true)==version,"canonical GitHub tag")
        check(GooseUpdateVersion("0.10.0-beta")==nil,"reject pre-release")
        check(GooseUpdateVersion("0.01.0")==nil,"reject leading zero")
        check(GooseUpdateVersion("0.10")==nil,"reject incomplete version")
        let testKey=Curve25519.Signing.PrivateKey()
        let testPublic=testKey.publicKey.rawRepresentation.base64EncodedString()
        let bytes=Data("test-only package bytes".utf8)
        let hash=SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
        let fields:[String:Any]=["schema":1,"version":version.description,"asset":GooseUpdateManifest.assetName(for:version),
                                 "size":bytes.count,"sha256":hash,"bundleIdentifier":GooseUpdateManifest.bundleID,"architecture":"arm64"]
        func encoded(_ fields:[String:Any])throws->Data{try JSONSerialization.data(withJSONObject:fields,options:.sortedKeys)}
        func signed(_ data:Data)throws->Data{try Data(testKey.signature(for:data).base64EncodedString().utf8)}
        let data=try encoded(fields)
        let signature=try signed(data)
        let manifest=try GooseUpdateManifest.verify(bytes:data,signature:signature,version:version,trustedKey:testPublic)
        check(manifest.version=="0.10.0","authentic release manifest")
        expectError("production key rejects unknown signer"){_=try GooseUpdateManifest.verify(bytes:data,signature:signature,version:version)}
        expectError("tampered signed manifest"){_=try GooseUpdateManifest.verify(bytes:data+Data([32]),signature:signature,version:version,trustedKey:testPublic)}
        expectError("incorrect release tag"){_=try GooseUpdateManifest.verify(bytes:data,signature:signature,version:GooseUpdateVersion("0.11.0")!,trustedKey:testPublic)}
        for (key,value) in [("asset","../../arbitrary.app"),("size",Int64(151*1024*1024)),("architecture","x86_64"),("bundleIdentifier","dev.other.app"),("sha256","00"),("schema",2)] as [(String,Any)] {
            var bad=fields;bad[key]=value
            let d=try encoded(bad)
            let sig=try signed(d)
            expectError("signed but invalid \(key)"){_=try GooseUpdateManifest.verify(bytes:d,signature:sig,version:version,trustedKey:testPublic)}
        }
        let fm=FileManager.default
        let test=fm.temporaryDirectory.appendingPathComponent("YAG-Updater-SelfTest-\(UUID().uuidString)",isDirectory:true)
        try fm.createDirectory(at:test,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:test)}
        let package=test.appendingPathComponent("test.dmg")
        try bytes.write(to:package)
        try manifest.verifyFile(package);passed+=1
        try Data(repeating:88,count:bytes.count).write(to:package)
        expectError("same-length malicious payload"){try manifest.verifyFile(package)}
        try bytes.write(to:package)
        let link=test.appendingPathComponent("link.dmg")
        try fm.createSymbolicLink(at:link,withDestinationURL:package)
        expectError("symbolic link"){try manifest.verifyFile(link)}
        check(GooseUpdateInstaller.allowedDestination(URL(fileURLWithPath:"/Applications/Yet Another Goose.app")),"Applications path")
        check(GooseUpdateInstaller.allowedDestination(URL(fileURLWithPath:"/Users/test/Applications/Goose.app"),home:URL(fileURLWithPath:"/Users/test")),"user Applications path")
        check(!GooseUpdateInstaller.allowedDestination(test.appendingPathComponent("Goose.app")),"non-install directory")
        var failedStages:[GooseUpdateProgress.InstallStep]=[]
        expectError("cannot update scratch directory"){_=try GooseUpdateInstaller.install(package,manifest:manifest,destination:test.appendingPathComponent("Goose.app"),oldVersion:"0.9.0"){failedStages.append($0)}}
        check(failedStages == [.preflight],"failed installation never reports false completion")
        // When provided a privately signed test artifact, independently verify
        // the committed production public key against its exact signed bytes.
        if CommandLine.arguments.count==2 || CommandLine.arguments.count==3 {
            let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
            let md=try Data(contentsOf:root.appendingPathComponent("update-manifest.json"))
            let sig=try Data(contentsOf:root.appendingPathComponent("update-manifest.sig"))
            let rawManifest=try JSONDecoder().decode(GooseUpdateManifest.self,from:md)
            guard let artifactVersion=GooseUpdateVersion(rawManifest.version) else {fatalError("Invalid release version")}
            let m=try GooseUpdateManifest.verify(bytes:md,signature:sig,version:artifactVersion)
            try m.verifyFile(root.appendingPathComponent(m.asset));passed+=2
            if CommandLine.arguments.count==3 {
                // Exercise HFS+ read-only mounting, staged code-sign verification,
                // atomic swap and rollback-preserved old app on a unique COPY.
                // No installed user app or process is touched or launched.
                let original=URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
                let apps=fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications",isDirectory:true)
                guard fm.fileExists(atPath:apps.path) else {fatalError("User Applications directory absent; skip install smoke")}
                let disposable=apps.appendingPathComponent(".YAG-updater-selftest-\(UUID().uuidString).app",isDirectory:true)
                try fm.copyItem(at:original,to:disposable)
                defer {try? fm.removeItem(at:disposable)}
                func version(_ app:URL) throws -> String {
                    let dict=try PropertyListSerialization.propertyList(from:Data(contentsOf:app.appendingPathComponent("Contents/Info.plist")),format:nil) as? [String:Any]
                    return dict?["CFBundleShortVersionString"] as? String ?? ""
                }
                let oldVersion=try version(disposable)
                var installStages:[GooseUpdateProgress.InstallStep]=[]
                let previous=try GooseUpdateInstaller.install(root.appendingPathComponent(m.asset),manifest:m,destination:disposable,oldVersion:oldVersion){installStages.append($0)}
                check(installStages == Array(GooseUpdateProgress.InstallStep.allCases.dropLast()),"verified atomic swap reports real installation checkpoints")
                defer {try? fm.removeItem(at:previous)}
                let installedVersion=try version(disposable),backupVersion=try version(previous)
                check(installedVersion==m.version,"atomic swap installed new app")
                check(backupVersion==oldVersion,"previous version retained")
                print("UPDATER_INSTALL_SMOKE_OK: \(oldVersion) → \(installedVersion); disposable app only")
            }
        }
        print("UPDATER_TESTS_OK: \(passed) checks")
    }
}
