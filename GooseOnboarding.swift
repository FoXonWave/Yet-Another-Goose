import AppKit
import SwiftUI
import FoundationModels
import Combine

/// A saved draft deliberately holds only configuration choices, never screen
/// contents, AI messages or consent tokens. A separate flag identifies a
/// permission-flow interruption; the normal macOS consent ticket is still
/// required by GooseApp before any observation can start.
struct GooseSetupDraft: Codable, Equatable {
    var step = 0
    // Optional for drafts saved by versions before live application.
    var liveSettings: Bool? = nil
    var name = "Кряк"
    var excluded: Set<String> = []
    var graphics = 2
    var outline = false
    var shadow = true
    var plumage = 0
    var rubber = false
    var rubberSize: Int? = nil
    var size = 2
    var honk = true
    var voice = false
    var activity = 2
    var attention = 3
    var sarcasm = 2
    var grab = true
    var follow = false
    var chat = true
    var observe = false

    func includes(_ feature: GooseFeature) -> Bool {
        !excluded.contains(feature.rawValue)
    }
    mutating func include(_ feature: GooseFeature, _ included: Bool) {
        if included { excluded.remove(feature.rawValue) }
        else { excluded.insert(feature.rawValue) }
        switch feature {
        case .observation: if !included { observe = false }
        default: break
        }
    }
    static let key = "gooseSetupDraft.v1"
    static let awaitingKey = "gooseSetupAwaitingObservation.v1"
    static let completedKey = "gooseSetupCompleted.v1"
    static let offeredKey = "gooseSetupOffered.v1"

    static func load(_ prefs: UserDefaults) -> Self? {
        guard let bytes = prefs.data(forKey: key),
              var draft = try? JSONDecoder().decode(Self.self, from: bytes) else { return nil }
        draft.step = max(0, min(4, draft.step))
        draft.graphics = max(0, min(4, draft.graphics))
        draft.name = String(draft.name.prefix(40))
        draft.rubberSize = draft.rubberSize.map(GooseRubberSize.clamp)
        return draft
    }
    func save(_ prefs: UserDefaults) {
        if let bytes = try? JSONEncoder().encode(self) { prefs.set(bytes, forKey: Self.key) }
    }

    /// In-memory settings fixture; never changes the person's preferences.
    static func selfTest() -> Bool {
        let suite = "dev.foxonwave.goose.setup-test." + UUID().uuidString
        guard let prefs = UserDefaults(suiteName: suite) else { return false }
        defer { prefs.removePersistentDomain(forName: suite) }
        var draft = Self()
        guard draft.name == "Кряк", draft.step == 0, draft.graphics == 2,
              draft.honk, !draft.voice, !draft.outline, draft.shadow,
              GooseFeature.allCases.allSatisfy({ draft.includes($0) }) else { return false }
        draft.name = "Гуслава"
        draft.step = 4
        draft.observe = true
        draft.include(.observation, false)
        draft.include(.cursorTheft, false)
        draft.include(.conversations, false)
        guard !draft.observe, draft.grab, draft.chat, !draft.includes(.cursorTheft), !draft.includes(.conversations) else { return false }
        draft.graphics = 4
        draft.honk = false
        draft.plumage = 6
        draft.activity = 5
        draft.rubberSize = 8
        draft.save(prefs)
        prefs.set(true, forKey: awaitingKey)
        guard load(prefs) == draft, prefs.bool(forKey: awaitingKey) else { return false }
        draft.step = 99
        draft.graphics = -10
        draft.save(prefs)
        guard load(prefs)?.step == 4, load(prefs)?.graphics == 0 else { return false }
        return true
    }

}

@MainActor
private final class GooseSetupModel: ObservableObject {
    weak var app: GooseApp?
    @Published var draft: GooseSetupDraft {
        didSet {
            guard let app else { return }
            draft.save(app.prefs)
            // Navigation commits the departing step separately. Changes
            // within a step take effect immediately, even before Next.
            if oldValue.step == draft.step { applyStep(draft.step, previous: oldValue) }
        }
    }
    @Published var observationActive = false
    @Published var observationPending = false
    @Published var observationAuthorized = false

    init(_ app: GooseApp, draft: GooseSetupDraft) {
        self.app = app
        self.draft = draft
        refresh()
    }
    var aiAvailable: Bool { SystemLanguageModel.default.isAvailable }
    func refresh() {
        guard let app else { return }
        observationActive = app.observing
        observationPending = app.observationPermissionPending
        observationAuthorized = CGPreflightScreenCaptureAccess()
        if observationActive && app.prefs.bool(forKey: GooseSetupDraft.awaitingKey) {
            if !draft.observe { draft.observe = true }
            // Keep the marker until the wizard is finished or dismissed:
            // a permission activation may ask to bring this wizard forward.
        }
    }
    func requestObservation() {
        guard let app, draft.includes(.observation) else { return }
        if app.observing || app.observationPermissionPending {
            app.toggleObserve()
            draft.observe = false
            app.prefs.removeObject(forKey: GooseSetupDraft.awaitingKey)
            refresh()
            return
        }
        draft.observe = true
        draft.save(app.prefs)
        app.prefs.set(true, forKey: GooseSetupDraft.awaitingKey)
        app.prefs.synchronize()
        // Restore feature access if the user is running the wizard manually
        // after disabling this feature. The explicit request still requires
        // GooseApp's independent privacy and macOS permission flow.
        if !app.featureEnabled(.observation) { app.setFeature(.observation, enabled: true) }
        app.toggleObserve()
        refresh()
        if !observationPending && !observationActive {
            draft.observe = false
            app.prefs.removeObject(forKey: GooseSetupDraft.awaitingKey)
        }
    }
    /// Older drafts only saved the selections, not the live settings. Apply
    /// already-completed steps once when such a draft is resumed.
    func prepareForDisplay() {
        guard draft.liveSettings != true else { return }
        for step in 0..<draft.step { applyStep(step) }
        draft.liveSettings = true
    }

    func go(to step: Int) {
        applyStep(draft.step)
        draft.step = max(0, min(4, step))
    }

    /// A nil previous value commits the current step (including unchanged
    /// defaults). For live control changes, update only the affected fields.
    /// No step can automatically grant observation or bypass macOS consent.
    private func applyStep(_ step: Int, previous: GooseSetupDraft? = nil) {
        guard let app else { return }
        let force = previous == nil
        switch step {
        case 0:
            if force || previous?.name != draft.name {
                let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                app.setGooseName(name.isEmpty ? "Кряк" : name)
            }
        case 1:
            if force || previous?.excluded != draft.excluded {
                for feature in GooseFeature.allCases {
                    let enabled = draft.includes(feature) &&
                        (feature != .conversations || (draft.chat && aiAvailable))
                    if app.featureEnabled(feature) != enabled { app.setFeature(feature, enabled: enabled) }
                }
            }
        case 2:
            let changedPreset = force || previous?.graphics != draft.graphics
            if changedPreset { app.applyGraphicsPreset(draft.graphics) }
            if changedPreset || previous?.shadow != draft.shadow {
                if !draft.shadow { app.setShadowQuality(0) }
                else { app.setShadowQuality(max(1, GooseGraphicsPreset.all[draft.graphics].shadow)) }
            }
            if force || previous?.outline != draft.outline { app.setGooseOutline(draft.outline ? 4 : 0) }
        case 3:
            if force || previous?.rubber != draft.rubber || previous?.size != draft.size || previous?.rubberSize != draft.rubberSize {
                if draft.rubber {
                    if let size = draft.rubberSize { app.setRubberSize(size) }
                    if !app.bodyStyle.isRubber { app.setBodyStyle(GooseBodyStyle.rubber.rawValue) }
                } else if app.bodyStyle.rawValue != draft.size {
                    app.setBodyStyle(draft.size)
                }
            }
            if !draft.rubber && (force || previous?.rubber != draft.rubber || previous?.plumage != draft.plumage),
               app.gooseColorIndex != draft.plumage { app.setGooseColor(draft.plumage) }
            if (force || previous?.honk != draft.honk) && app.honkEnabled != draft.honk { app.toggleHonk() }
            if (force || previous?.voice != draft.voice) && app.sound != draft.voice { app.toggleSound() }
        default:
            if (force || previous?.activity != draft.activity) && app.activityLevel != draft.activity {
                let item = NSMenuItem(); item.tag = draft.activity; app.setActivityLevel(item)
            }
            if (force || previous?.attention != draft.attention) && app.attentionLevel != draft.attention {
                let item = NSMenuItem(); item.tag = draft.attention; app.setAttentionLevel(item)
            }
            if (force || previous?.sarcasm != draft.sarcasm) && app.sarcasmLevel != draft.sarcasm {
                let item = NSMenuItem(); item.tag = draft.sarcasm; app.setSarcasmLevel(item)
            }
            if force || previous?.grab != draft.grab {
                if draft.includes(.cursorTheft), app.hotkey.registered, app.prankEnabled != draft.grab { app.togglePrank() }
                else if !draft.includes(.cursorTheft) || !app.hotkey.registered {
                    app.prefs.set(draft.grab, forKey: "prankEnabled")
                }
            }
            if (force || previous?.follow != draft.follow) && app.follow != draft.follow { app.toggleFollow() }
            if force || previous?.chat != draft.chat {
                let enabled = draft.includes(.conversations) && draft.chat && aiAvailable
                if app.featureEnabled(.conversations) != enabled { app.setFeature(.conversations, enabled: enabled) }
            }
            if (force || previous?.observe != draft.observe), !draft.observe &&
                (app.observing || app.observationPermissionPending) { app.toggleObserve() }
        }
    }

    func finish() {
        guard let app else { return }
        applyStep(draft.step)
        app.prefs.set(true, forKey: GooseSetupDraft.completedKey)
        app.prefs.removeObject(forKey: GooseSetupDraft.awaitingKey)
        app.prefs.removeObject(forKey: GooseSetupDraft.key)
        app.prefs.synchronize()
    }
}

@MainActor
final class GooseOnboardingController: NSObject, NSWindowDelegate {
    static let shared = GooseOnboardingController()
    private var window: NSWindow?
    private var model: GooseSetupModel?
    private var finishing = false
    private var offeredThisLaunch = false

    func isAwaitingObservation(for app: GooseApp) -> Bool {
        app.prefs.bool(forKey: GooseSetupDraft.awaitingKey) &&
        GooseSetupDraft.load(app.prefs)?.step == 4
    }

    @discardableResult
    func resumeIfNeeded(for app: GooseApp) -> Bool {
        guard isAwaitingObservation(for: app) else { return false }
        open(for: app)
        return true
    }

    /// The caller invokes this only on a fresh install. Closing or skipping
    /// the invitation never results in a recurring first-run interruption.
    func offerFirstRun(for app: GooseApp) {
        guard !offeredThisLaunch, !app.prefs.bool(forKey: GooseSetupDraft.offeredKey),
              !app.prefs.bool(forKey: GooseSetupDraft.completedKey) else { return }
        offeredThisLaunch = true
        app.prefs.set(true, forKey: GooseSetupDraft.offeredKey)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self, weak app] in
            guard let self, let app else { return }
            let alert = NSAlert()
            alert.messageText = "Га! Давай знакомиться?"
            alert.informativeText = "Я твой новый маленький сосед. Можно вместе выбрать моё имя, внешний вид и характер — или сразу отправиться в настройки."
            alert.addButton(withTitle: "Познакомиться")
            alert.addButton(withTitle: "Открыть настройки")
            alert.addButton(withTitle: "Не сейчас")
            NSApp.activate(ignoringOtherApps: true)
            switch alert.runModal() {
            case .alertFirstButtonReturn: self.open(for: app, useCurrentSettings: false)
            case .alertSecondButtonReturn: app.openSettings()
            default: break
            }
        }
    }

    func open(for app: GooseApp, useCurrentSettings: Bool = true) {
        if let window, let model, model.app === app {
            model.refresh()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        var draft = GooseSetupDraft.load(app.prefs) ?? GooseSetupDraft()
        if GooseSetupDraft.load(app.prefs) == nil && useCurrentSettings {
            draft.name = app.gooseName
            draft.excluded = Set(GooseFeature.allCases.filter { !app.featureEnabled($0) }.map(\.rawValue))
            let currentShadow = app.gooseShadowQuality, currentAA = app.gooseAntialias, currentResolution = app.gooseRenderResolution
            let closest = GooseGraphicsPreset.all.enumerated().min { a, b in
                func distance(_ p: GooseGraphicsPreset) -> Int {
                    abs(p.shadow-currentShadow)*30 + abs(p.antialias-currentAA)*25 + abs(p.resolution-currentResolution)
                }
                return distance(a.element) < distance(b.element)
            }
            draft.graphics = closest?.offset ?? 2
            draft.outline = app.gooseOutline > 0
            draft.shadow = app.gooseShadowQuality > 0
            draft.plumage = app.gooseColorIndex
            draft.rubber = app.bodyStyle.isRubber
            draft.rubberSize = app.rubberSize
            if !draft.rubber { draft.size = app.bodyStyle.rawValue }
            draft.honk = app.honkEnabled
            draft.voice = app.sound
            draft.activity = app.activityLevel
            draft.attention = app.attentionLevel
            draft.sarcasm = app.sarcasmLevel
            draft.grab = app.prankEnabled
            draft.follow = app.follow
            draft.chat = app.featureEnabled(.conversations)
            draft.observe = app.observing
        }
        if isAwaitingObservation(for: app) { draft.step = 4 }
        draft.save(app.prefs)
        let model = GooseSetupModel(app, draft: draft)
        model.prepareForDisplay()
        let host = NSHostingController(rootView: GooseSetupView(model: model, finish: { [weak self] in
            self?.finishing = true
            self?.model?.finish()
            self?.window?.close()
            app.openSettings()
        }, cancel: { [weak self] in self?.window?.close() }))
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let frame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let contentSize = NSSize(width: min(820, frame.width - 36), height: min(690, frame.height - 34))
        let newWindow = NSWindow(contentRect: NSRect(origin: .zero, size: contentSize),
                                 styleMask: [.titled, .closable, .resizable],
                                 backing: .buffered, defer: false)
        newWindow.contentViewController = host
        newWindow.title = "Знакомство с гусем"
        newWindow.minSize = NSSize(width: 580, height: 480)
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.appearance = app.settingsTheme == 1 ? NSAppearance(named: .aqua) : app.settingsTheme == 2 ? NSAppearance(named: .darkAqua) : nil
        newWindow.setContentSize(contentSize)
        newWindow.center()
        finishing = false
        self.model = model
        self.window = newWindow
        NSApp.activate(ignoringOtherApps: true)
        newWindow.makeKeyAndOrderFront(nil)
    }

    // Render all five real setup screens without opening windows or requesting permissions.
    static func renderFixture(app: GooseApp) -> Bool {
        var rendered = 0
        let fixtures: [(String, NSAppearance.Name, CGSize)] = [
            ("light", .aqua, CGSize(width: 820, height: 690)),
            ("dark", .darkAqua, CGSize(width: 820, height: 690)),
            ("compact", .darkAqua, CGSize(width: 580, height: 480))
        ]
        for (label, appearance, size) in fixtures {
            for step in 0..<5 {
                var draft = GooseSetupDraft()
                draft.step = step
                let model = GooseSetupModel(app, draft: draft)
                let view = NSHostingView(rootView: GooseSetupView(model: model, finish: {}, cancel: {}))
                let bounds = NSRect(origin: .zero, size: size)
                let window = NSWindow(contentRect: bounds, styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                window.contentView = view
                view.frame = bounds
                view.layoutSubtreeIfNeeded()
                view.displayIfNeeded()
                if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    if let data = bitmap.representation(using: .png, properties: [:]), data.count > 5000,
                       (try? data.write(to: URL(fileURLWithPath: "/tmp/goose-setup-\(label)-step-\(step + 1).png"))) != nil {
                        rendered += 1
                    }
                }
                window.close()
            }
        }
        return rendered == 15 && liveApplyFixture(app: app)
    }

    private static func liveApplyFixture(app: GooseApp) -> Bool {
        let savedName = app.gooseName, savedOutline = app.gooseOutline
        let savedBody = app.bodyStyle, savedRubberSize = app.rubberSize
        let draftBefore = app.prefs.object(forKey: GooseSetupDraft.key)
        defer {
            app.setGooseName(savedName)
            app.setGooseOutline(savedOutline)
            app.setRubberSize(savedRubberSize)
            app.setBodyStyle(savedBody.rawValue)
            if let draftBefore { app.prefs.set(draftBefore, forKey: GooseSetupDraft.key) }
            else { app.prefs.removeObject(forKey: GooseSetupDraft.key) }
        }
        var draft = GooseSetupDraft()
        draft.liveSettings = true
        let model = GooseSetupModel(app, draft: draft)
        model.draft.name = "Живой тест"
        guard app.gooseName == "Живой тест", GooseSetupDraft.load(app.prefs)?.name == "Живой тест" else { return false }
        model.draft.step = 2
        model.draft.outline = true
        guard app.gooseOutline == 4 else { return false }
        model.draft.step = 3
        model.draft.rubber = true
        model.draft.rubberSize = 8
        guard app.bodyStyle.isRubber, app.rubberSize == 8,
              GooseSetupDraft.load(app.prefs)?.rubberSize == 8 else { return false }
        // A new model can resume the same draft before Finish.
        let restored = GooseSetupDraft.load(app.prefs)
        return restored?.step == 3 && restored?.name == "Живой тест" && restored?.rubberSize == 8
    }

    func windowWillClose(_ notification: Notification) {
        if !finishing, let model, let app = model.app {
            model.draft.save(app.prefs)
            // Preserve a pending grant, but don't reopen the wizard at every
            // ordinary launch just because one was closed after completion.
            if !app.observationPermissionPending {
                app.prefs.removeObject(forKey: GooseSetupDraft.awaitingKey)
            }
        }
        window?.delegate = nil
        window = nil
        model = nil
        finishing = false
    }
}

private enum SetupColors {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let canvas = adaptive(0xFAF7F1, 0x20251F)
    static let card = adaptive(0xFFFDF8, 0x30382D)
    static let pale = adaptive(0xEFF2E7, 0x252D23)
    static let stroke = adaptive(0xE2E3D7, 0x475343)
    static let ink = adaptive(0x2E3B29, 0xE7EDE2)
    static let muted = adaptive(0x616F59, 0xA9B6A3)
    static let accent = adaptive(0x466541, 0xB8DDB0)
    static let selected = adaptive(0xD5E3C8, 0x455B41)
    static let selectionInk = adaptive(0xFFFFFF, 0x263628)
    static let warning = adaptive(0x985018, 0xF3AE6E)
}

@MainActor private struct GooseSetupView: View {
    @ObservedObject var model: GooseSetupModel
    let finish: () -> Void
    let cancel: () -> Void
    private let refreshTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
    private let stepTitles = ["Знакомство", "Возможности", "Графика", "Внешность", "Характер"]
    private let headings = ["Как меня зовут?", "Что будем делать?", "Красиво и плавно", "Как я выгляжу?", "Какой я сосед?"]
    private let details = [
        "Дай своему маленькому соседу имя. Если не выберешь, останусь Кряком.",
        "Включи только то, что хочется видеть. Остальное можно вернуть в разделе «Общие».",
        "Выбери баланс между красивой картинкой и нагрузкой на Mac.",
        "Выбери облик, размер и голос. Остальные детали доступны в настройках.",
        "Настрой характер и реши, как гусь будет с тобой взаимодействовать."
    ]
    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 700
            VStack(spacing: 0) {
                header
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(headings[model.draft.step])
                                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                                Text(details[model.draft.step]).font(.system(size: 12))
                                    .foregroundStyle(SetupColors.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.frame(maxWidth: .infinity, alignment: .leading).id("step-top")
                            Group {
                                switch model.draft.step {
                                case 0: nameStep
                                case 1: featureStep(wide: wide)
                                case 2: graphicsStep(wide: wide)
                                case 3: appearanceStep(wide: wide)
                                default: behaviorStep(wide: wide)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 24).padding(.vertical, 16)
                        .frame(maxWidth: 820, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .onChange(of: model.draft.step) { _, _ in
                        proxy.scrollTo("step-top", anchor: .top)
                    }
                }
                footer
            }
        }
        .background(SetupColors.canvas)
        .foregroundStyle(SetupColors.ink)
        .tint(SetupColors.accent)
        .onReceive(refreshTimer) { _ in model.refresh() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                thumbnail("Plumage-0", fallback: "🪿", size: 40)
                    .background(SetupColors.selected, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Знакомство с гусем").font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("Настроим твоего маленького соседа")
                        .font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                }
                Spacer(minLength: 8)
                Text("\(model.draft.step + 1) / 5")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(SetupColors.accent)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(SetupColors.pale, in: Capsule())
                    .accessibilityLabel("Шаг \(model.draft.step+1) из 5")
            }
            HStack(spacing: 8) {
                ForEach(stepTitles.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule().fill(index <= model.draft.step ? SetupColors.accent : SetupColors.stroke).frame(height: 4)
                        HStack(spacing: 4) {
                            if index < model.draft.step {
                                Image(systemName: "checkmark").font(.system(size: 8, weight: .bold))
                            }
                            Text(stepTitles[index]).font(.system(size: 10, weight: index == model.draft.step ? .bold : .medium))
                                .lineLimit(1).minimumScaleFactor(0.85)
                        }.foregroundStyle(index == model.draft.step ? SetupColors.accent : SetupColors.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Шаг \(index+1): \(stepTitles[index])")
                }
            }
        }.padding(.horizontal, 24).padding(.vertical, 12).background(SetupColors.card)
        .overlay(alignment: .bottom) { Rectangle().fill(SetupColors.stroke).frame(height: 1) }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Закрыть", action: cancel).buttonStyle(.plain)
                .foregroundStyle(SetupColors.muted)
            Label("Изменения сохраняются сразу", systemImage: "checkmark.circle.fill")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(SetupColors.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            if model.draft.step > 0 {
                Button("Назад") { model.go(to: model.draft.step - 1) }.buttonStyle(SetupActionButton(primary: false))
            }
            Button(model.draft.step == 4 ? "Готово!" : "Далее") {
                if model.draft.step == 4 { finish() }
                else { model.go(to: model.draft.step + 1) }
            }.buttonStyle(SetupActionButton(primary: true))
        }.padding(.horizontal, 24).padding(.vertical, 11).background(SetupColors.card)
        .overlay(alignment: .top) { Rectangle().fill(SetupColors.stroke).frame(height: 1) }
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 24) {
                thumbnail("Plumage-0", fallback: "🪿", size: 138)
                    .background(SetupColors.pale, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 10) {
                    Text("Имя утки").font(.system(size: 14, weight: .semibold))
                    TextField("Кряк", text: $model.draft.name)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: model.draft.name) { _, value in
                            if value.count > 40 { model.draft.name = String(value.prefix(40)) }
                        }.accessibilityLabel("Имя утки")
                    HStack(spacing: 8) {
                        Button {
                            model.draft.name = ["Кряк", "Пухля", "Гоша", "Га-Га", "Гуслава", "Сэр Кряк", "Хонк", "Крякот", "Бублик", "Крендель", "Пончик", "Перси"]
                                .filter { $0 != model.draft.name }.randomElement() ?? "Кряк"
                        } label: { Label("Случайное", systemImage: "die.face.5") }.buttonStyle(.bordered)
                        Button("Пропустить") { model.draft.name = "Кряк"; model.go(to: 1) }.buttonStyle(.bordered)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16).modifier(SetupCard())
            info("Основные настройки", "Этот мастер поможет начать. Позже в настройках можно изменить каждую деталь: внешность, характер, поведение, звук и интеллект.", icon: "slider.horizontal.3")
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func featureDetail(_ feature: GooseFeature) -> String {
        switch feature {
        case .observation: return "Понимает, что происходит в окне, и шутит в тему. Нужно отдельное разрешение."
        case .jokes: return "Приносит мемы, GIF, смешные записки и полезные советы."
        case .cursorTheft: return "Иногда хватает курсор и ненадолго тащит его. Можно отключить."
        case .conversations: return "Задавай вопросы гусю и продолжай беседы с ним."
        case .sounds: return "Слышно кряканье; по желанию гусь озвучивает реплики."
        case .hats: return "Примеряй и покупай наряды за игровую валюту."
        case .gacha: return "Случайная шапка из автомата за крякойны. Без реальных денег."
        }
    }

    private func featureStep(wide: Bool) -> some View {
        let features = GooseFeature.allCases
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: wide ? 2 : 1)
        return VStack(spacing: 8) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(features) { feature in
                    toggleCard(feature.title, detail: featureDetail(feature), icon: feature.icon,
                               value: Binding(get: { model.draft.includes(feature) },
                                              set: { model.draft.include(feature, $0) }), minHeight: wide ? 72 : 54)
                }
                if wide {
                    info("Можно передумать", "Отключённые функции скрываются из меню. Настройки и шапки останутся.", icon: "slider.horizontal.3", minHeight: 72)
                }
            }
            if !wide {
                Text("Выключенные возможности скрываются из меню. Настройки и купленные шапки не удаляются.")
                    .font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let graphicsPresets: [(String, String, String)] = [
        ("Экономия энергии", "50% · без сглаживания · без тени", "leaf"),
        ("Лёгкая нагрузка", "100% · без сглаживания · простая тень", "hare"),
        ("Баланс качества и скорости", "100% · 2× сглаживание · средняя тень", "circle.lefthalf.filled"),
        ("Более чёткая картинка", "125% · 2× сглаживание · высокая тень", "sparkles"),
        ("Максимальная детализация", "150% · 4× сглаживание · высокая тень", "star.circle.fill")
    ]

    private func graphicsStep(wide: Bool) -> some View {
        VStack(spacing: 7) {
            ForEach(Self.graphicsPresets.indices, id: \.self) { index in
                let preset = Self.graphicsPresets[index]
                let selected = model.draft.graphics == index
                Button {
                    var choice = model.draft
                    choice.graphics = index
                    choice.shadow = index != 0
                    model.draft = choice
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: preset.2).font(.system(size: 16, weight: .medium)).frame(width: 29, height: 29)
                            .foregroundStyle(SetupColors.accent)
                            .background(SetupColors.pale, in: RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(GooseGraphicsPreset.names[index]).font(.system(size: 13, weight: .semibold))
                                if index == 2 {
                                    Text("Рекомендуем").font(.system(size: 9, weight: .medium)).foregroundStyle(SetupColors.accent)
                                }
                            }
                            Text(preset.0).font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                            if !wide {
                                Text(preset.1).font(.system(size: 10)).foregroundStyle(SetupColors.muted)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if wide {
                            Text(preset.1).font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                        }
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 15)).foregroundStyle(SetupColors.accent)
                    }.padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .modifier(SetupCard(active: selected))
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: wide ? 2 : 1)
            LazyVGrid(columns: columns, spacing: 8) {
                toggleCard("Обводка", detail: "Контур вокруг гуся, чтобы он выделялся на экране.", icon: "scribble.variable",
                           value: $model.draft.outline, minHeight: wide ? 65 : 54)
                toggleCard("Тень", detail: model.draft.graphics == 0 ? "Если включить, появится простая тень." : "Мягкая тень под гусем для эффекта объёма.",
                           icon: "circle.bottomhalf.filled", value: $model.draft.shadow, minHeight: wide ? 65 : 54)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func appearanceStep(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Вид и окрас", detail: "Выбери пернатого соседа или резиновую уточку.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
                ForEach(Goose3DView.plumageNames.indices, id: \.self) { index in
                    pictureOption(Goose3DView.plumageNames[index], resource: "Plumage-\(index)", fallback: "🪿", active: !model.draft.rubber && model.draft.plumage == index, size: 62) {
                        var choice = model.draft
                        choice.rubber = false; choice.plumage = index
                        model.draft = choice
                    }
                }
                pictureOption("Уточка для ванны", resource: "BodyStyle-\(GooseBodyStyle.rubber.rawValue)", fallback: "🦆", active: model.draft.rubber, size: 62) {
                    model.draft.rubber = true
                }
            }
            if model.draft.rubber {
                VStack(alignment: .leading, spacing: 4) {
                    level("Размер уточки", detail: "Масштаб без изменения формы.", names: GooseRubberSize.names,
                          value: Binding(get: { model.draft.rubberSize ?? GooseRubberSize.standard }, set: { model.draft.rubberSize = $0 }))
                }.padding(9).modifier(SetupCard())
            } else {
                sectionTitle("Размер", detail: "От крошечного утёнка до большого кряка.")
                let styles = GooseBodyStyle.livingPresets
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: wide ? 8 : 4), spacing: 6) {
                    ForEach(styles, id: \.rawValue) { style in
                        pictureOption(style.title, resource: "BodyStyle-\(style.rawValue)", fallback: "🪿", active: model.draft.size == style.rawValue, size: 54) {
                            model.draft.size = style.rawValue
                        }
                    }
                }
                if model.draft.size == GooseBodyStyle.custom.rawValue {
                    Text("Параметры своего размера можно изменить в разделе «Внешность».")
                        .font(.system(size: 10)).foregroundStyle(SetupColors.muted)
                }
            }
            if model.draft.includes(.sounds) {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: wide ? 2 : 1)
                LazyVGrid(columns: columns, spacing: 8) {
                    toggleCard("Крякание", detail: "Гусь подаёт голос время от времени.", icon: "speaker.wave.2", value: $model.draft.honk, minHeight: 58)
                    toggleCard("Озвучивать реплики", detail: "Гусь вслух читает свои шутки и ответы.", icon: "waveform", value: $model.draft.voice, minHeight: 58)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func behaviorStep(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if wide {
                HStack(alignment: .top, spacing: 10) {
                    personalityCard
                    VStack(alignment: .leading, spacing: 10) {
                        interactionCard
                        if model.draft.includes(.observation) { observationCard }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                personalityCard
                interactionCard
                if model.draft.includes(.observation) { observationCard }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var personalityCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Характер", systemImage: "face.smiling").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(SetupColors.accent)
            level("Активность", detail: "Как часто бегает, отдыхает и шалит.",
                  names: ["Ленивый", "Дремлющий", "Спокойный", "Подвижный", "Шустрый", "Непоседа"], value: $model.draft.activity)
            Divider()
            level("Язвительность", detail: "От добрых шуток до колкого сарказма.",
                  names: ["Добкряк", "Мягкряк", "Хитрокряк", "Язвокряк", "Злюкряк", "Злокряк"], value: $model.draft.sarcasm)
            if model.draft.includes(.observation) {
                Divider()
                level("Внимательность", detail: "Как часто замечает контекст окна.",
                      names: ["Растяпа", "Рассеянный", "Любопытный", "Внимательный", "Наблюдатель", "Надзор"], value: $model.draft.attention)
            }
        }.padding(11).frame(maxWidth: .infinity, alignment: .leading).modifier(SetupCard())
    }

    private var interactionCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Взаимодействие", systemImage: "hand.point.up.left").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(SetupColors.accent)
            if model.draft.includes(.cursorTheft) {
                toggleRow("Красть курсор", detail: "Иногда ненадолго утащит мышку.", value: $model.draft.grab)
                Divider()
            }
            toggleRow("Бегать за курсором", detail: "Будет чаще ходить рядом с указателем.", value: $model.draft.follow)
            if model.draft.includes(.conversations) {
                Divider()
                toggleRow("Разговаривать", detail: "Двойной клик по гусю открывает беседу.", value: $model.draft.chat)
                    .disabled(!model.aiAvailable)
                if !model.aiAvailable {
                    Label("Apple Intelligence недоступен. Разговоры можно включить позже в настройках.", systemImage: "info.circle")
                        .font(.system(size: 10)).foregroundStyle(SetupColors.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(11).frame(maxWidth: .infinity, alignment: .leading).modifier(SetupCard())
    }

    private var observationCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Label("Наблюдение за экраном", systemImage: "eye").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SetupColors.accent)
                Spacer(minLength: 4)
                Circle().fill(model.observationActive ? Color.green : model.observationAuthorized ? Color.orange : Color.red).frame(width: 7, height: 7)
                Text(model.observationActive ? "Включено" : model.observationPending ? "Жду разрешение" : "Выключено")
                    .font(.system(size: 10)).foregroundStyle(SetupColors.muted)
            }
            Text("Реагирует на активное окно. Контекст по умолчанию обрабатывается локально. Нужно разрешение macOS.")
                .font(.system(size: 11)).foregroundStyle(SetupColors.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Button(model.observationActive || model.observationPending ? "Отключить" : "Разрешить") { model.requestObservation() }
                    .buttonStyle(SetupActionButton(primary: true))
                if model.observationPending {
                    Button("Настройки macOS") { model.app?.openScreenSettings() }.buttonStyle(SetupActionButton(primary: false))
                }
                Spacer(minLength: 0)
            }
            if model.observationPending {
                Text("После перезапуска вернёмся сюда. Ответы сохранены.")
                    .font(.system(size: 10)).foregroundStyle(SetupColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(11).frame(maxWidth: .infinity, alignment: .leading).modifier(SetupCard())
    }

    private func level(_ title: String, detail: String, names: [String], value: Binding<Int>) -> some View {
        let index = max(0, min(names.count - 1, value.wrappedValue))
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 4)
                Text(names[index]).font(.system(size: 11, weight: .semibold)).foregroundStyle(SetupColors.accent)
            }
            Text(detail).font(.system(size: 10)).foregroundStyle(SetupColors.muted)
                .fixedSize(horizontal: false, vertical: true)
            Slider(value: Binding(get: { Double(index) }, set: { value.wrappedValue = Int($0.rounded()) }),
                   in: 0...Double(names.count - 1), step: 1).controlSize(.small).accessibilityLabel(title).accessibilityValue(names[index])
            HStack {
                Text(names.first ?? ""); Spacer(); Text(names.last ?? "")
            }.font(.system(size: 9)).foregroundStyle(SetupColors.muted)
        }
    }

    private func toggleRow(_ title: String, detail: String, value: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small).fixedSize()
                .accessibilityLabel(title)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggleCard(_ title: String, detail: String, icon: String, value: Binding<Bool>, minHeight: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .foregroundStyle(SetupColors.accent).frame(width: 29, height: 29)
                .background(SetupColors.selected, in: RoundedRectangle(cornerRadius: 8))
            toggleRow(title, detail: detail, value: value)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .modifier(SetupCard())
    }

    private func sectionTitle(_ title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(title).font(.system(size: 13, weight: .bold, design: .rounded))
            Text(detail).font(.system(size: 10)).foregroundStyle(SetupColors.muted)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func info(_ title: String, _ detail: String, icon: String, minHeight: CGFloat = 0) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(SetupColors.accent)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(12).frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading).modifier(SetupCard())
    }

    private func thumbnail(_ resource: String, fallback: String, size: CGFloat) -> some View {
        Group {
            if let url = Bundle.main.url(forResource: resource, withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Text(fallback).font(.system(size: size * 0.48))
            }
        }.frame(width: size, height: size)
    }

    private func pictureOption(_ title: String, resource: String, fallback: String, active: Bool,
                               size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 1) {
                ZStack(alignment: .topTrailing) {
                    thumbnail(resource, fallback: fallback, size: size)
                    if active {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 11))
                            .foregroundStyle(SetupColors.accent)
                    }
                }
                Text(title).font(.system(size: 10, weight: active ? .semibold : .medium))
                    .lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.center).frame(height: 23)
            }.frame(maxWidth: .infinity).padding(.vertical, 5).padding(.horizontal, 3).modifier(SetupCard(active: active))
        }.buttonStyle(.plain).accessibilityAddTraits(active ? [.isSelected] : [])
    }
}

private struct SetupActionButton: ButtonStyle {
    let primary: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(primary ? SetupColors.selectionInk : SetupColors.accent)
            .padding(.horizontal, 15).padding(.vertical, 8)
            .background(primary ? SetupColors.accent : SetupColors.pale, in: RoundedRectangle(cornerRadius: 9))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

private struct SetupCard: ViewModifier {
    var active = false
    func body(content: Content) -> some View {
        content
            .background(active ? SetupColors.selected : SetupColors.card, in: RoundedRectangle(cornerRadius: 13))
            // Use surface contrast instead of a border on every card.
            // A selected option keeps a clear, accessible accent.
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(active ? SetupColors.accent : Color.clear, lineWidth: active ? 1.5 : 0))
    }
}
