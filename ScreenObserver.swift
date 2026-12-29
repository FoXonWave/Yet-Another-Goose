import AppKit
import ScreenCaptureKit
import Vision
import CoreGraphics

enum Observation {
    case context(ScreenContext)
    case privateWindow
    case unavailable(String)
}
@MainActor
final class ScreenObserver {
    // WindowServer lists visible windows front-to-back. Never substitute
    // a different window from the same application if the active one is unsuitable.
    struct WindowIdentity: Equatable {
        let pid: pid_t
        let id: CGWindowID
        let displayID:CGDirectDisplayID?
        init(pid:pid_t,id:CGWindowID,displayID:CGDirectDisplayID?=nil){
            self.pid=pid;self.id=id;self.displayID=displayID
        }
    }
    static func frontNormalWindow(pid:pid_t,windows:[[String:Any]])->WindowIdentity? {
        orderedWindowIDs(pid:pid,windows:windows).first.map{WindowIdentity(pid:pid,id:$0)}
    }
    static func orderedWindowIDs(pid:pid_t,windows:[[String:Any]])->[CGWindowID] {
        windows.compactMap{ w in
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value==pid,
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue==0,
                  (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.05,
                  let number=w[kCGWindowNumber as String] as? NSNumber else{return nil}
            if let b=w[kCGWindowBounds as String] as? [String:Any],
               let width=b["Width"] as? NSNumber,let height=b["Height"] as? NSNumber,
               (width.doubleValue<180 || height.doubleValue<120) {return nil}
            return number.uint32Value
        }
    }
    private func currentSelection(_ content:SCShareableContent, pid:pid_t)->SCWindow? {
        let usable=content.windows.filter{$0.owningApplication?.processID==pid && $0.windowLayer==0 && $0.isOnScreen && $0.frame.width>=180 && $0.frame.height>=120}
        let info=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        for id in Self.orderedWindowIDs(pid:pid,windows:info) {if let w=usable.first(where:{$0.windowID==id}){return w}}
        // Some browser/Spaces combinations are missing from the WindowServer list.
        // When exactly one real window is available, it is unambiguous.
        return usable.count==1 ? usable[0]:nil
    }
    func isCurrent(_ expected:WindowIdentity) async -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier==expected.pid,
              CGPreflightScreenCaptureAccess() else{return false}
        guard let content=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true) else{return false}
        if let displayID=expected.displayID {
            guard content.displays.contains(where:{$0.displayID==displayID}) else{return false}
            if expected.id==0 {return NSWorkspace.shared.frontmostApplication?.processIdentifier==expected.pid}
        }
        return currentSelection(content,pid:expected.pid)?.windowID==expected.id && NSWorkspace.shared.frontmostApplication?.processIdentifier==expected.pid
    }
    struct OCRLine:Sendable {
        let text:String
        let box:CGRect
        let confidence:Float
    }
    struct OCRevidence:Sendable {
        let center:String
        let peripheral:String
        var combined:String{[center,peripheral].filter{!$0.isEmpty}.joined(separator:"\n")}
    }
    // Deterministic center relevance; independent of the real desktop and
    // testable with synthetic bounding boxes. Navigation bars and sidebars do
    // not drown out the working area; only a few peripheral lines survive.
    nonisolated static func rankOCR(_ candidates:[OCRLine])->OCRevidence {
        let center=CGRect(x:0.15,y:0.17,width:0.70,height:0.68)
        var seen=Set<String>()
        let cleaned=candidates.filter{
            $0.confidence>=0.25 && !$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.text.count<=360
        }.sorted{a,b in
            func relevance(_ line:OCRLine)->Double {
                let mid=CGPoint(x:line.box.midX,y:line.box.midY)
                let inside=center.contains(mid)
                let d=hypot(mid.x-0.5,mid.y-0.49)
                let nav=mid.y>0.89 || mid.y<0.09 || mid.x<0.10 || mid.x>0.90
                return (inside ? 3.0:0.0)+Double(line.confidence)-Double(d)*1.3-(nav ? 1.0:0.0)
            }
            return relevance(a)>relevance(b)
        }.filter{line in
            let key=line.text.lowercased().components(separatedBy:.whitespacesAndNewlines).filter{!$0.isEmpty}.joined(separator:" ")
            return seen.insert(key).inserted
        }
        let primary=cleaned.filter{center.contains(CGPoint(x:$0.box.midX,y:$0.box.midY))}
        let other=cleaned.filter{!center.contains(CGPoint(x:$0.box.midX,y:$0.box.midY))}
        func ordered(_ entries:[OCRLine])->String {
            entries.sorted{a,b in
                let rowA=Int(a.box.midY/0.018),rowB=Int(b.box.midY/0.018)
                return rowA != rowB ? rowA>rowB:a.box.midX<b.box.midX
            }.map{$0.text}.joined(separator:"\n")
        }
        // If the center is genuinely blank, prefer a few high-confidence
        // non-navigation observations rather than inventing an activity.
        let selected=primary.isEmpty ? Array(other.filter{$0.box.midY<0.89 && $0.box.midY>0.09}.prefix(16)) : Array(primary.prefix(38))
        let selectedKeys=Set(selected.map{$0.text})
        let secondary=Array(other.filter{!selectedKeys.contains($0.text)}.prefix(12))
        return OCRevidence(center:GooseBrain.sanitize(ordered(selected),max:1200),peripheral:GooseBrain.sanitize(ordered(secondary),max:350))
    }
    nonisolated static func analyzeRelevantImage(_ image:CGImage)->OCRevidence {
        let request=VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection=false
        let supported=(try? request.supportedRecognitionLanguages()) ?? []
        request.recognitionLanguages=["ru-RU","en-US"].filter{supported.contains($0)}
        if request.recognitionLanguages.isEmpty{request.recognitionLanguages=["en-US"]}
        var result=OCRevidence(center:"",peripheral:"")
        do {
            try VNImageRequestHandler(cgImage:image).perform([request])
            let lines=(request.results ?? []).compactMap{observation->OCRLine? in
                guard let candidate=observation.topCandidates(1).first else{return nil}
                return OCRLine(text:candidate.string,box:observation.boundingBox,confidence:candidate.confidence)
            }
            result=rankOCR(lines)
        }catch{}
        if result.combined.trimmingCharacters(in:.whitespacesAndNewlines).count<40 {
            // Generic local visual topics only; no person/face recognition.
            let visual=VNClassifyImageRequest()
            do {
                try VNImageRequestHandler(cgImage:image).perform([visual])
                let labels=(visual.results ?? []).filter{$0.confidence>0.24}.prefix(4).map{$0.identifier}
                if !labels.isEmpty {
                    result=OCRevidence(center:result.center,peripheral:[result.peripheral,"Visual topics: "+labels.joined(separator:", ")].filter{!$0.isEmpty}.joined(separator:"\n"))
                }
            }catch{}
        }
        return result
    }
    nonisolated static func analyzeImage(_ image:CGImage)->String {analyzeRelevantImage(image).combined}
    func snapshot(fullDisplay:Bool=false) async -> (Observation,WindowIdentity?) {
        guard CGPreflightScreenCaptureAccess() else{return (.unavailable("Нет разрешения записи экрана. Проверь настройки macOS и перезапусти гуся."),nil)}
        guard let active=NSWorkspace.shared.frontmostApplication,active.processIdentifier != ProcessInfo.processInfo.processIdentifier else{return (.unavailable("Выбери обычное окно (например Chrome), затем вызови гуся из строки меню."),nil)}
        let bundle=active.bundleIdentifier ?? "",app=active.localizedName ?? "Application"
        if GooseBrain.shouldSkip(bundle:bundle,title:app){return (.privateWindow,nil)}
        do {
            let shareable=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier==active.processIdentifier else{return (.unavailable("Активное приложение сменилось."),nil)}
            let window=currentSelection(shareable,pid:active.processIdentifier)
            let title=window?.title ?? ""
            guard !GooseBrain.shouldSkip(bundle:bundle,title:title) else{return (.privateWindow,nil)}
            let expected:WindowIdentity
            let filter:SCContentFilter
            let config=SCStreamConfiguration()
            if fullDisplay {
                // Current display is selected from the frontmost window's
                // overlap, or the mouse display when there is no normal window.
                let mainHeight=CGDisplayBounds(CGMainDisplayID()).height
                let mouse=NSEvent.mouseLocation
                let quartz=CGPoint(x:mouse.x,y:mainHeight-mouse.y)
                func overlap(_ d:SCDisplay)->CGFloat {
                    guard let f=window?.frame else{return d.frame.contains(quartz) ? 1:0}
                    let r=d.frame.intersection(f)
                    return r.isNull ? 0:r.width*r.height
                }
                guard let display=shareable.displays.max(by:{overlap($0)<overlap($1)}) else{return (.unavailable("Не найден активный экран."),nil)}
                expected=WindowIdentity(pid:active.processIdentifier,id:window?.windowID ?? 0,displayID:display.displayID)
                // Exclude the goose's own UI and visible system/private
                // windows before pixels are captured. Redaction runs again
                // after OCR; not a guarantee for arbitrary private content.
                let excluded=shareable.windows.filter{w in
                    let app=w.owningApplication
                    return app?.processID==ProcessInfo.processInfo.processIdentifier ||
                        GooseBrain.shouldSkip(bundle:app?.bundleIdentifier ?? "",title:w.title ?? "")
                }
                filter=SCContentFilter(display:display,excludingWindows:excluded)
                let scale=min(1.7,2200/max(display.frame.width,display.frame.height))
                config.width=max(2,Int(display.frame.width*scale));config.height=max(2,Int(display.frame.height*scale))
            }else{
                guard let window else{return (.unavailable("Не удалось определить видимое основное окно приложения."),nil)}
                expected=WindowIdentity(pid:active.processIdentifier,id:window.windowID)
                filter=SCContentFilter(desktopIndependentWindow:window)
                let scale=min(1.8,1680/max(window.frame.width,window.frame.height))
                config.width=max(2,Int(window.frame.width*scale));config.height=max(2,Int(window.frame.height*scale))
            }
            config.showsCursor = false
            config.capturesAudio = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            guard !Task.isCancelled,await isCurrent(expected) else {return (.unavailable("Активное окно сменилось во время анализа."),nil)}
            let evidence = await Task.detached(priority: .utility) { () -> OCRevidence in
                Self.analyzeRelevantImage(image)
            }.value
            let raw=evidence.combined
            guard !Task.isCancelled,await isCurrent(expected) else {return (.unavailable("Активное окно сменилось во время анализа."),nil)}
            guard !GooseBrain.shouldSkip(bundle: bundle, title: title, text: raw) else { return (.privateWindow,nil) }
            return (.context(ScreenContext(app: GooseBrain.sanitize(app,max: 70), title: GooseBrain.sanitize(fullDisplay ? "Весь активный экран — "+title : title,max:150), text: GooseBrain.sanitize(raw),centerText:evidence.center,peripheralText:evidence.peripheral)),expected)
        } catch { return (.unavailable("macOS не разрешила получить изображение выбранной области."),nil) }
    }
}
