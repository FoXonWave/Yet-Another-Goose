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
final class ScreenObserver: NSObject {
    // WindowServer lists visible windows front-to-back. Never substitute
    // a different window from the same application if the active one is unsuitable.
    struct WindowIdentity: Equatable {
        let pid: pid_t
        let id: CGWindowID
        let displayID:CGDirectDisplayID?
        let focusEpoch:UInt64?
        let title:String?
        init(pid:pid_t,id:CGWindowID,displayID:CGDirectDisplayID?=nil,focusEpoch:UInt64?=nil,title:String?=nil){
            self.pid=pid;self.id=id;self.displayID=displayID;self.focusEpoch=focusEpoch;self.title=title
        }
    }
    /// Ephemeral focus metadata, never screenshots, OCR or context strings.
    /// Own UI does not replace external focus; an excluded or ambiguous
    /// external app *does* replace it, so we cannot skip back past privacy.
    struct FocusMemory {
        struct External:Equatable {
            let pid:pid_t
            let windowID:CGWindowID?
            let excluded:Bool
        }
        private(set) var external:External?
        private(set) var epoch:UInt64=0
        mutating func observe(pid:pid_t,windowID:CGWindowID?,excluded:Bool,ownPID:pid_t) {
            guard pid != ownPID else{return}
            let value=External(pid:pid,windowID:excluded ? nil : windowID,excluded:excluded)
            if value != external {epoch &+= 1;external=value}
        }
        mutating func clear(){external=nil;epoch &+= 1}
        func target(frontPID:pid_t,ownPID:pid_t)->External? {
            guard let external else{return nil}
            if frontPID==ownPID {
                // Never guess a background window when the last active app
                // had no exact visible normal window.
                return external.excluded || external.windowID != nil ? external:nil
            }
            return external.pid==frontPID ? external:nil
        }
        static func fixtureChecks()->Bool {
            var f=Self()
            let own:pid_t=99
            f.observe(pid:12,windowID:23,excluded:false,ownPID:own)
            let epoch=f.epoch
            f.observe(pid:own,windowID:66,excluded:false,ownPID:own)
            guard f.target(frontPID:own,ownPID:own)?.windowID==23,f.epoch==epoch else{return false}
            f.observe(pid:14,windowID:25,excluded:true,ownPID:own)
            guard f.target(frontPID:own,ownPID:own)?.excluded==true,
                  f.target(frontPID:own,ownPID:own)?.windowID==nil,f.epoch != epoch else{return false}
            f.observe(pid:15,windowID:nil,excluded:false,ownPID:own)
            guard f.target(frontPID:own,ownPID:own)==nil else{return false}
            f.observe(pid:12,windowID:24,excluded:false,ownPID:own)
            guard f.target(frontPID:own,ownPID:own)?.windowID==24,
                  f.target(frontPID:14,ownPID:own)==nil else{return false}
            f.clear()
            return f.target(frontPID:own,ownPID:own)==nil
        }
    }
    private var focus=FocusMemory()
    private var trackingFocus=false
    private var ownPID:pid_t {ProcessInfo.processInfo.processIdentifier}
    func startTracking(){
        guard !trackingFocus else{return}
        focus.clear();trackingFocus=true
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(workspaceActivated(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        refreshForegroundIdentity()
    }
    func stopTracking(){
        NSWorkspace.shared.notificationCenter.removeObserver(self,name:NSWorkspace.didActivateApplicationNotification,object:nil)
        trackingFocus=false;focus.clear()
    }
    @objc private func workspaceActivated(_ note:Notification){
        guard trackingFocus,let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else{return}
        let pid=app.processIdentifier
        guard pid != ownPID else{return}
        if NSWorkspace.shared.frontmostApplication?.processIdentifier==pid {
            refreshForegroundIdentity()
        }else{
            // We saw a real intervening activation, but cannot establish its
            // exact active window after it lost focus. Fail closed.
            focus.observe(pid:pid,windowID:nil,excluded:GooseBrain.shouldSkip(bundle:app.bundleIdentifier ?? "",title:app.localizedName ?? ""),ownPID:ownPID)
        }
    }
    private static func visibleWindows()->[[String:Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
    }
    func refreshForegroundIdentity(){
        guard trackingFocus,CGPreflightScreenCaptureAccess(),let active=NSWorkspace.shared.frontmostApplication else{return}
        let pid=active.processIdentifier
        guard pid != ownPID else{return}
        let windows=Self.visibleWindows()
        let exact=Self.frontNormalWindow(pid:pid,windows:windows)
        let title=windows.first(where:{($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value==exact?.id && ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value==pid})?[kCGWindowName as String] as? String ?? ""
        let bundle=active.bundleIdentifier ?? ""
        let excluded=GooseBrain.shouldSkip(bundle:bundle,title:active.localizedName ?? "") || GooseBrain.shouldSkip(bundle:bundle,title:title)
        focus.observe(pid:pid,windowID:exact?.id,excluded:excluded,ownPID:ownPID)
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
        if let id=Self.frontNormalWindow(pid:pid,windows:Self.visibleWindows())?.id {
            // Do not skip the front window in favor of another, even from
            // the same app, if the front window is unavailable to capture.
            return usable.first(where:{$0.windowID==id})
        }
        return usable.count==1 ? usable[0]:nil
    }
    private func resolvedFocus()->(FocusMemory.External,Bool)? {
        guard trackingFocus,CGPreflightScreenCaptureAccess(),let front=NSWorkspace.shared.frontmostApplication else{return nil}
        refreshForegroundIdentity()
        guard let target=focus.target(frontPID:front.processIdentifier,ownPID:ownPID) else{return nil}
        return (target,front.processIdentifier==ownPID)
    }
    func isCurrent(_ expected:WindowIdentity) async -> Bool {
        guard let (target,ownFront)=resolvedFocus(),!target.excluded,target.pid==expected.pid,
              (!ownFront || expected.id != 0 && target.windowID==expected.id),
              expected.focusEpoch==nil || expected.focusEpoch==focus.epoch,
              let app=NSRunningApplication(processIdentifier:expected.pid),!app.isTerminated,!app.isHidden,
              !GooseBrain.shouldSkip(bundle:app.bundleIdentifier ?? "",title:app.localizedName ?? "") else{return false}
        guard let content=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true) else{return false}
        guard let (after,ownAfter)=resolvedFocus(),!after.excluded,after.pid==expected.pid,
              (!ownAfter || expected.id != 0 && after.windowID==expected.id),
              expected.focusEpoch==nil || expected.focusEpoch==focus.epoch,!app.isTerminated,!app.isHidden else{return false}
        if let displayID=expected.displayID {
            guard content.displays.contains(where:{$0.displayID==displayID}) else{return false}
            if expected.id==0 {return !ownAfter && after.windowID==nil && currentSelection(content,pid:expected.pid)==nil}
        }
        guard let window=currentSelection(content,pid:expected.pid),window.windowID==expected.id,
              !GooseBrain.shouldSkip(bundle:app.bundleIdentifier ?? "",title:window.title ?? ""),
              expected.title==nil || (window.title ?? "") == expected.title else{return false}
        // For inactive focus the exact WindowServer ID must remain live, not
        // just a singleton returned by ScreenCaptureKit from another Space.
        if ownAfter {return Self.frontNormalWindow(pid:expected.pid,windows:Self.visibleWindows())?.id==expected.id}
        return true
    }
    struct OCRLine:Sendable {
        let text:String
        let box:CGRect
        let confidence:Float
    }
    struct OCRevidence:Sendable {
        let center:String
        let peripheral:String
        var visualSubjects:[String]=[]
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
        // Inspect the working area even when OCR finds text: a browser with
        // cat images typically contains navigation, captions and advertisements.
        // Pixels stay in Vision on-device and only fixed subject labels survive.
        let w=image.width,h=image.height
        let crop=CGRect(x:Double(w)*0.10,y:Double(h)*0.13,width:Double(w)*0.80,height:Double(h)*0.74).integral
        let central=image.cropping(to:crop) ?? image
        let animals=VNRecognizeAnimalsRequest()
        let visual=VNClassifyImageRequest()
        var labels:[String]=[]
        do {
            try VNImageRequestHandler(cgImage:central).perform([animals])
            let hits=(animals.results ?? []).compactMap{item->(String,Float,CGFloat)? in
                guard let label=item.labels.first,
                    let subject=GooseBrain.visualSubject(for:label.identifier),
                    ["cat","dog"].contains(subject),label.confidence>=0.55 else{return nil}
                return (subject,label.confidence,item.boundingBox.width*item.boundingBox.height)
            }
            for subject in ["cat","dog"] {
                let matching=hits.filter{$0.0==subject}
                if matching.contains(where:{$0.2>=0.022}) || matching.filter({$0.2>=0.009 && $0.1>=0.65}).count>=2 {
                    labels.append(subject)
                }
            }
        }catch{}
        // Classification supplements animal detection (birds, rabbits, etc.)
        // without letting vague/low-confidence top labels dictate the subject.
        do {
            try VNImageRequestHandler(cgImage:central).perform([visual])
            let inferred=(visual.results ?? []).filter{$0.confidence>=0.38}.prefix(5).map{$0.identifier}
            let mapped=GooseBrain.fixedVisualTags(Array(inferred))
            if labels.isEmpty{labels.append(contentsOf:mapped)}
            else {labels.append(contentsOf:mapped.filter{!["cat","dog","animal"].contains($0)})}
        } catch {}
        result.visualSubjects=GooseBrain.fixedVisualTags(labels)
        return result
    }
    nonisolated static func analyzeImage(_ image:CGImage)->String {analyzeRelevantImage(image).combined}
    func snapshot(fullDisplay:Bool=false) async -> (Observation,WindowIdentity?) {
        guard CGPreflightScreenCaptureAccess() else{return (.unavailable("Нет разрешения записи экрана. Проверь настройки macOS и перезапусти гуся."),nil)}
        guard let (target,ownFront)=resolvedFocus() else{return (.unavailable("Выбери обычное видимое окно, затем вызови гуся."),nil)}
        guard !target.excluded else{return (.privateWindow,nil)}
        guard let active=NSRunningApplication(processIdentifier:target.pid),!active.isTerminated,!active.isHidden else{return (.unavailable("Предыдущее окно больше не открыто."),nil)}
        let capturedEpoch=focus.epoch
        let bundle=active.bundleIdentifier ?? "",app=active.localizedName ?? "Application"
        if GooseBrain.shouldSkip(bundle:bundle,title:app){return (.privateWindow,nil)}
        do {
            let shareable=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard let (after,ownAfter)=resolvedFocus(),after.pid==target.pid,!after.excluded,focus.epoch==capturedEpoch,!active.isHidden,!active.isTerminated else{return (.unavailable("Активное приложение сменилось."),nil)}
            let window=currentSelection(shareable,pid:target.pid)
            if let exact=target.windowID,window?.windowID != exact {
                return (.unavailable("Точное активное окно больше не доступно."),nil)
            }
            if ownFront || ownAfter {
                guard let window,window.windowID==target.windowID,window.windowID==after.windowID,
                      Self.frontNormalWindow(pid:target.pid,windows:Self.visibleWindows())?.id==window.windowID else{return (.unavailable("Предыдущее активное окно больше не видно или изменилось."),nil)}
            }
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
                expected=WindowIdentity(pid:active.processIdentifier,id:window?.windowID ?? 0,displayID:display.displayID,focusEpoch:capturedEpoch,title:title)
                // Exclude the goose's own UI and visible system/private
                // windows before pixels are captured. Redaction runs again
                // after OCR; not a guarantee for arbitrary private content.
                // A positive window list also keeps newly opened goose
                // windows out if one appears after the filter is created.
                let included=shareable.windows.filter{w in
                    guard let owner=w.owningApplication,owner.processID != ownPID,w.isOnScreen else{return false}
                    return !GooseBrain.shouldSkip(bundle:owner.bundleIdentifier,title:owner.applicationName) &&
                           !GooseBrain.shouldSkip(bundle:owner.bundleIdentifier,title:w.title ?? "")
                }
                guard !included.isEmpty else{return (.unavailable("Нет доступных окон на экране."),nil)}
                filter=SCContentFilter(display:display,including:included)
                let scale=min(1.7,2200/max(display.frame.width,display.frame.height))
                config.width=max(2,Int(display.frame.width*scale));config.height=max(2,Int(display.frame.height*scale))
            }else{
                guard let window else{return (.unavailable("Не удалось определить видимое основное окно приложения."),nil)}
                expected=WindowIdentity(pid:active.processIdentifier,id:window.windowID,focusEpoch:capturedEpoch,title:title)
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
            return (.context(ScreenContext(app: GooseBrain.sanitize(app,max: 70), title: GooseBrain.sanitize(fullDisplay ? "Весь активный экран — "+title : title,max:150), text: GooseBrain.sanitize(raw),centerText:evidence.center,peripheralText:evidence.peripheral,visualSubjects:evidence.visualSubjects)),expected)
        } catch { return (.unavailable("macOS не разрешила получить изображение выбранной области."),nil) }
    }
}
