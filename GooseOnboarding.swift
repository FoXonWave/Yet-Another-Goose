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
    var name = "Кряк"
    var excluded: Set<String> = []
    var graphics = 2
    var outline = false
    var shadow = true
    var plumage = 0
    var rubber = false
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
        didSet { if let app { draft.save(app.prefs) } }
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
    func finish() {
        guard let app else { return }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        app.setGooseName(name.isEmpty ? "Кряк" : name)
        for feature in GooseFeature.allCases {
            let enabled = draft.includes(feature) &&
                (feature != .conversations || (draft.chat && aiAvailable))
            app.setFeature(feature, enabled: enabled)
        }
        app.applyGraphicsPreset(draft.graphics)
        if !draft.shadow { app.setShadowQuality(0) }
        else if draft.graphics == 0 { app.setShadowQuality(1) }
        app.setGooseOutline(draft.outline ? 4 : 0)
        if draft.rubber {
            app.setBodyStyle(GooseBodyStyle.rubber.rawValue)
            app.setRubberColor(0)
        } else {
            app.setBodyStyle(draft.size)
            app.setGooseColor(draft.plumage)
        }
        let activity = NSMenuItem()
        activity.tag = draft.activity
        app.setActivityLevel(activity)
        let attention = NSMenuItem()
        attention.tag = draft.attention
        app.setAttentionLevel(attention)
        let sarcasm = NSMenuItem()
        sarcasm.tag = draft.sarcasm
        app.setSarcasmLevel(sarcasm)
        if app.honkEnabled != draft.honk { app.toggleHonk() }
        if app.sound != draft.voice { app.toggleSound() }
        if draft.includes(.cursorTheft), app.hotkey.registered, app.prankEnabled != draft.grab {
            app.togglePrank()
        } else if !draft.includes(.cursorTheft) || !app.hotkey.registered {
            // Keep the behavioral choice independently of the master switch
            // and safety hotkey; neither missing hotkey nor a disabled feature
            // is permission to capture the cursor.
            app.prefs.set(draft.grab, forKey: "prankEnabled")
        }
        if app.follow != draft.follow { app.toggleFollow() }
        if !draft.observe && (app.observing || app.observationPermissionPending) { app.toggleObserve() }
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
        for step in 0..<5 {
            var draft = GooseSetupDraft()
            draft.step = step
            let model = GooseSetupModel(app, draft: draft)
            let view = NSHostingView(rootView: GooseSetupView(model: model, finish: {}, cancel: {}))
            let bounds = NSRect(x: 0, y: 0, width: 820, height: 690)
            let window = NSWindow(contentRect: bounds, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = view
            view.frame = bounds
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                if let data = bitmap.representation(using: .png, properties: [:]), data.count > 5000,
                   (try? data.write(to: URL(fileURLWithPath: "/tmp/goose-setup-step-\(step + 1).png"))) != nil {
                    rendered += 1
                }
            }
            window.close()
        }
        return rendered == 5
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
        "Подбери имя своему новому пернатому соседу. Можно оставить моё любимое — Кряк.",
        "Выбери, какие возможности оставить. Всё можно изменить позже в разделе «Общие».",
        "Выбери качество картинки под свой Mac. Обводка и тень настраиваются отдельно.",
        "Выбери любимый окрас или резиновую уточку, а затем — размер и звук.",
        "Последний штрих: характер, курсор и твоя приватность."
    ]
    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(headings[model.draft.step])
                        .font(.system(size: 29, weight: .heavy, design: .rounded))
                    Text(details[model.draft.step]).font(.system(size: 13))
                        .foregroundStyle(SetupColors.muted)
                    Group {
                        switch model.draft.step {
                        case 0: nameStep
                        case 1: featureStep
                        case 2: graphicsStep
                        case 3: appearanceStep
                        default: behaviorStep
                        }
                    }
                    .transition(.opacity)
                }.padding(30).frame(maxWidth: 740)
                .frame(maxWidth: .infinity)
            }
            footer
        }
        .background(SetupColors.canvas)
        .foregroundStyle(SetupColors.ink)
        .tint(SetupColors.accent)
        .onReceive(refreshTimer) { _ in model.refresh() }
        .animation(.easeInOut(duration: 0.2), value: model.draft.step)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 11) {
                Text("🪿").font(.system(size: 31)).frame(width: 48, height: 48)
                    .background(SetupColors.selected, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Знакомство с гусем").font(.system(size: 17, weight: .bold, design: .rounded))
                    Text("Маленький сосед · Шаг \(model.draft.step + 1) из 5")
                        .font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                }
                Spacer()
            }
            HStack(spacing: 8) {
                ForEach(stepTitles.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(index <= model.draft.step ? SetupColors.accent : SetupColors.stroke).frame(height: 5)
                        Text(stepTitles[index]).font(.system(size: 10, weight: index == model.draft.step ? .bold : .medium))
                            .foregroundStyle(index == model.draft.step ? SetupColors.accent : SetupColors.muted)
                            .lineLimit(1)
                    }.accessibilityLabel("Шаг \(index+1): \(stepTitles[index])")
                }
            }
        }.padding(22).background(SetupColors.card)
    }

    private var footer: some View {
        HStack {
            Button("Закрыть", action: cancel).buttonStyle(.plain)
                .foregroundStyle(SetupColors.muted)
            Spacer()
            if model.draft.step > 0 {
                Button("Назад") { model.draft.step -= 1 }.buttonStyle(.bordered)
                    .controlSize(.large)
            }
            Button(model.draft.step == 4 ? "Готово!" : "Далее") {
                if model.draft.step == 4 { finish() }
                else { model.draft.step += 1 }
            }.buttonStyle(.borderedProminent).controlSize(.large)
        }.padding(.horizontal, 24).padding(.vertical, 16).background(SetupColors.card)
    }

    private var nameStep: some View {
        VStack(alignment: .center, spacing: 16) {
            thumbnail("Plumage-0", fallback: "🪿", size: 148)
            TextField("Кряк", text: $model.draft.name)
                .font(.system(size: 23, weight: .semibold, design: .rounded))
                .textFieldStyle(.roundedBorder).multilineTextAlignment(.center)
                .onChange(of: model.draft.name) { _, value in
                    if value.count > 40 { model.draft.name = String(value.prefix(40)) }
                }
                .accessibilityLabel("Имя утки").frame(maxWidth: 330)
            HStack {
                Button { model.draft.name = ["Кряк", "Пухля", "Гоша", "Га-Га", "Гуслава", "Сэр Кряк", "Хонк", "Крякот", "Бублик", "Крендель", "Пончик", "Перси"]
                    .filter { $0 != model.draft.name }.randomElement() ?? "Кряк" } label: {
                    Label("Случайное", systemImage: "die.face.5")
                }.buttonStyle(.bordered)
                Button("Пропустить") { model.draft.name = "Кряк"; model.draft.step = 1 }
                    .buttonStyle(.bordered)
            }
            Label("В мастере выберем основные настройки. Все детали можно будет настроить на свой вкус в настройках приложения.", systemImage: "slider.horizontal.3")
                .font(.system(size: 12)).foregroundStyle(SetupColors.muted)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }.frame(maxWidth: .infinity).padding(24).modifier(SetupCard())
    }

    private var featureStep: some View {
        VStack(spacing: 8) {
            ForEach(GooseFeature.allCases) { feature in
                Toggle(isOn: Binding(get: { model.draft.includes(feature) },
                                     set: { model.draft.include(feature, $0) })) {
                    HStack(spacing: 12) {
                        Image(systemName: feature.icon)
                            .foregroundStyle(SetupColors.accent).frame(width: 31, height: 31)
                            .background(SetupColors.selected, in: RoundedRectangle(cornerRadius: 9))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(feature.title).font(.system(size: 13, weight: .semibold))
                            Text(feature.detail).font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.toggleStyle(.switch).padding(12).modifier(SetupCard())
            }
        }
    }

    private static let graphicsPresets: [(String, String, String)] = [
        ("Минимальный", "50% · без сглаживания · без тени", "leaf"),
        ("Низкие", "100% · без сглаживания · простая тень", "hare"),
        ("Средние", "100% · 2× · реалистичная средняя тень", "circle.lefthalf.filled"),
        ("Высокие", "125% · 2× · реалистичная высокая тень", "sparkles"),
        ("Ультра-кряк", "150% · 4× · реалистичная высокая тень", "star.circle.fill")
    ]

    private var graphicsStep: some View {
        VStack(spacing: 8) {
            ForEach(Self.graphicsPresets.indices, id: \.self) { index in
                let preset = Self.graphicsPresets[index]
                Button {
                    model.draft.graphics = index
                    model.draft.shadow = index != 0
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: preset.2).font(.system(size: 18)).frame(width: 34, height: 34)
                            .foregroundStyle(SetupColors.accent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(GooseGraphicsPreset.names[index]).font(.system(size: 14, weight: .semibold))
                            Text(preset.1).font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                        }
                        Spacer()
                        Image(systemName: model.draft.graphics == index ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(SetupColors.accent)
                    }.padding(11).modifier(SetupCard(active: model.draft.graphics == index))
                }.buttonStyle(.plain)
            }
            VStack(spacing: 10) {
                Toggle("Включить обводку", isOn: $model.draft.outline).toggleStyle(.switch)
                Toggle("Включить тень", isOn: $model.draft.shadow).toggleStyle(.switch)
                if model.draft.graphics == 0 {
                    Text("Минимальный пресет не рисует тень.").font(.caption)
                        .foregroundStyle(SetupColors.muted).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(14).modifier(SetupCard())
        }
    }

    private var appearanceStep: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Вид и окрас").font(.system(size: 15, weight: .bold, design: .rounded))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(Goose3DView.plumageNames.indices, id: \.self) { index in
                    pictureOption(Goose3DView.plumageNames[index], resource: "Plumage-\(index)", fallback: "🪿",
                                  active: !model.draft.rubber && model.draft.plumage == index) {
                        model.draft.rubber = false
                        model.draft.plumage = index
                    }
                }
                pictureOption("Уточка для ванны", resource: "BodyStyle-\(GooseBodyStyle.rubber.rawValue)", fallback: "🦆",
                              active: model.draft.rubber) { model.draft.rubber = true }
            }
            if !model.draft.rubber {
                Text("Размер").font(.system(size: 15, weight: .bold, design: .rounded))
                let styles: [GooseBodyStyle] = [.tiny, .young, .adult, .big, .giant]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(styles, id: \.rawValue) { style in
                        pictureOption(style.title, resource: "BodyStyle-\(style.rawValue)", fallback: "🪿",
                                      active: model.draft.size == style.rawValue) {
                            model.draft.size = style.rawValue
                        }
                    }
                }
            }
            if model.draft.includes(.sounds) {
                VStack(spacing: 10) {
                    Toggle("Крякание", isOn: $model.draft.honk).toggleStyle(.switch)
                    Toggle("Озвучивать реплики", isOn: $model.draft.voice).toggleStyle(.switch)
                }.padding(14).modifier(SetupCard())
            }
        }
    }

    private var behaviorStep: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(spacing: 16) {
                level("Активность", names: ["Ленивый", "Соня", "Спокойный", "Бодрый", "Юркий", "Непоседа"],
                      value: $model.draft.activity)
                level("Язвительность", names: ["Добкряк", "Милашка", "Шутник", "Остряк", "Язва", "Злокряк"],
                      value: $model.draft.sarcasm)
                if model.draft.includes(.observation) {
                    level("Внимательность", names: ["Растяпа", "Мечтатель", "Любопытный", "Зоркий", "Сыщик", "Надзор"],
                          value: $model.draft.attention)
                }
            }.padding(15).modifier(SetupCard())
            VStack(alignment: .leading, spacing: 12) {
                if model.draft.includes(.cursorTheft) {
                    Toggle("Иногда красть курсор", isOn: $model.draft.grab).toggleStyle(.switch)
                }
                Toggle("Бегать за курсором", isOn: $model.draft.follow).toggleStyle(.switch)
                if model.draft.includes(.conversations) {
                    Toggle("Разговаривать с гусем", isOn: $model.draft.chat).toggleStyle(.switch)
                        .disabled(!model.aiAvailable)
                    if !model.aiAvailable {
                        Label("\(GooseBrain.availabilityText()). Включи Apple Intelligence и затем разговоры в настройках гуся.",
                              systemImage: "info.circle")
                            .font(.system(size: 11)).foregroundStyle(SetupColors.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.padding(15).modifier(SetupCard())
            if model.draft.includes(.observation) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Наблюдение за экраном", systemImage: "eye").font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Circle().fill(model.observationActive ? Color.green : model.observationAuthorized ? Color.orange : Color.red)
                            .frame(width: 8, height: 8)
                        Text(model.observationActive ? "Включено" : model.observationPending ? "Ожидаю разрешение" : "Выключено")
                            .font(.system(size: 11)).foregroundStyle(SetupColors.muted)
                    }
                    Text("Гусь сможет шутить о том, что видно в активном окне. Обработка по умолчанию локальная. Наблюдение включается только после отдельного разрешения.")
                        .font(.system(size: 12)).foregroundStyle(SetupColors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(model.observationActive || model.observationPending ? "Отключить" : "Разрешить наблюдение") {
                            model.requestObservation()
                        }.buttonStyle(.borderedProminent)
                        if model.observationPending {
                            Button("Настройки macOS") { model.app?.openScreenSettings() }
                                .buttonStyle(.bordered)
                        }
                    }
                    if model.observationPending {
                        Text("Если macOS попросит перезапустить гуся, вернёмся сюда. Твои ответы сохранены.")
                            .font(.caption).foregroundStyle(SetupColors.muted)
                    }
                }.padding(15).modifier(SetupCard())
            }
        }
    }

    private func level(_ title: String, names: [String], value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(names[max(0, min(names.count-1, value.wrappedValue))])
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(SetupColors.accent)
            }
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                   in: 0...Double(names.count - 1), step: 1).accessibilityLabel(title)
            HStack {
                Text(names.first ?? "")
                Spacer()
                Text(names.last ?? "")
            }.font(.caption).foregroundStyle(SetupColors.muted)
        }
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
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                thumbnail(resource, fallback: fallback, size: 61)
                Text(title).font(.system(size: 10, weight: active ? .semibold : .medium))
                    .lineLimit(2).multilineTextAlignment(.center).frame(minHeight: 24)
            }.frame(maxWidth: .infinity).padding(6).modifier(SetupCard(active: active))
        }.buttonStyle(.plain)
    }
}

private struct SetupCard: ViewModifier {
    var active = false
    func body(content: Content) -> some View {
        content
            .background(active ? SetupColors.selected : SetupColors.card, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(active ? SetupColors.accent : SetupColors.stroke, lineWidth: active ? 1.5 : 1))
    }
}
