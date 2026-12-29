import AppKit
import SwiftUI
import CoreGraphics
import Combine

// A dedicated native settings window. The existing app setters remain the
// source of truth, including confirmation, cancellation and UserDefaults.
@MainActor private struct GooseSettingsState: Equatable {
    var follows: Bool
    var grabs: Bool
    var canGrab: Bool
    var mud: Bool
    var honk: Bool
    var voice: Bool
    var sarcasmLevel: Int
    var activityLevel: Int
    var attentionLevel: Int
    var frequencyMode: Int
    var randomRemarks: Bool
    var automaticMemes: Bool
    var automaticAdvice: Bool
    var automaticGIF: Bool
    var internet: Bool
    var observing: Bool
    var screenPermission: Bool
    var layer: Int
    var size: Int
    var textFrequency: Int
    var memeFrequency: Int
    var adviceFrequency: Int
    var gifFrequency: Int
    var effectiveTextFrequency: Int
    var effectiveMemeFrequency: Int
    var effectiveGIFFrequency: Int
    var effectiveAdviceFrequency: Int
    var jokeMode: Int
    var memeMode: Int
    var gifMode: Int
    var adviceMode: Int
    var intelligence: String
    var russianAI: Bool
    var aiMode: Int
    var cloudAIStatus: String
    var cloudAIAvailable: Bool
    var role: String
    var status: String
    var queueCount: Int
    var queued: [GooseQueuePreview]
    var history: [GooseHistoryPreview]
    var scope: Int

    init(_ app: GooseApp) {
        follows = app.follow; grabs = app.prankEnabled; canGrab = app.hotkey.registered
        mud = app.mudEnabled; honk = app.honkEnabled; voice = app.sound
        sarcasmLevel = app.sarcasmLevel; randomRemarks = app.randomRemarksEnabled
        activityLevel = app.activityLevel; attentionLevel = app.attentionLevel; frequencyMode = app.frequencyMode
        automaticMemes = app.autoMemesEnabled; automaticGIF = app.autoGIFEnabled; automaticAdvice = app.autoAdviceEnabled; internet = app.internetMemes
        observing = app.observing; screenPermission = CGPreflightScreenCaptureAccess()
        layer = app.layerMode; size = Int((app.sizeFactor * 100).rounded())
        textFrequency = app.textFrequency.rawValue; memeFrequency = app.memeFrequency.rawValue
        adviceFrequency = app.adviceFrequency.rawValue; gifFrequency = app.gifFrequency.rawValue
        effectiveTextFrequency = app.effectiveTextFrequency.rawValue; effectiveMemeFrequency = app.effectiveMemeFrequency.rawValue
        effectiveGIFFrequency = app.effectiveGIFFrequency.rawValue; effectiveAdviceFrequency = app.effectiveAdviceFrequency.rawValue
        jokeMode = app.jokeContentMode; memeMode = app.memeContentMode; gifMode = app.gifContentMode; adviceMode = app.adviceContentMode
        intelligence = GooseBrain.availabilityText()
        russianAI = GooseBrain.supportsRussian()
        aiMode = app.aiMode.rawValue
        cloudAIStatus = app.cloudAIStatus; cloudAIAvailable = app.cloudAIAvailable
        role = app.gooseRole
        status = app.lastStatus
        queueCount = app.pendingActionsCount
        queued = app.queuePreview; history = app.historyPreview
        scope = app.observationScope
    }

    var aiAvailable: Bool { intelligence == "Apple Intelligence: доступна" }

    var observationStatus: GooseObservationStatus {
        GooseObservationStatus(allowed: screenPermission, enabled: observing)
    }

    var chosenAIAvailable: Bool {
        switch aiMode {
        case 1: return cloudAIAvailable
        case 2: return cloudAIAvailable || aiAvailable
        default: return aiAvailable
        }
    }

    var chosenAILabel: String {
        switch aiMode {
        case 1: return "Apple Cloud"
        case 2: return "Интеллект · Авто"
        default: return "Apple Intelligence"
        }
    }

    var chosenAIHint: String {
        switch aiMode {
        case 1: return cloudAIAvailable ? "Облако для ручных бесед" : "Облачная модель недоступна"
        case 2:
            if cloudAIAvailable { return "Облако доступно для бесед" }
            return aiAvailable ? "Облако недоступно · локально" : "Обе модели недоступны"
        default: return aiAvailable ? "Локальные беседы и контекст" : "Работают обычные шутки"
        }
    }
}

@MainActor private final class GooseSettingsModel: ObservableObject {
    private weak var app: GooseApp?
    @Published private(set) var state: GooseSettingsState
    @Published var tab: GooseSettingsTab = .behaviour
    @Published var logSection: Int = 0
    @Published var funSection: Int = 0
    @Published var selectedConversationID: UUID?
    @Published private(set) var roleDraft: String

    init(_ app: GooseApp) {
        self.app = app; self.state = GooseSettingsState(app)
        self.roleDraft = app.gooseRole
    }

    func refresh() {
        guard let app else { return }
        let current = GooseSettingsState(app)
        // The timer must never overwrite an unsaved edit in the multiline field.
        if current.role != state.role && roleDraft == state.role { roleDraft = current.role }
        if current != state { state = current }
    }

    var roleDirty: Bool { roleDraft != state.role }

    var roleBinding: Binding<String> {
        Binding(get: { self.roleDraft }, set: { self.roleDraft = String($0.prefix(1500)) })
    }

    func saveRole() {
        guard let app, roleDirty else { return }
        app.setGooseRole(roleDraft)
        // Adopt the persisted/normalized value only after explicit save.
        roleDraft = app.gooseRole
        refresh()
    }

    func discardRoleEdits() {
        refresh()
        roleDraft = state.role
    }

    func toggle(_ path: KeyPath<GooseSettingsState, Bool>, _ action: @escaping (GooseApp) -> Void) -> Binding<Bool> {
        Binding(get: { self.state[keyPath: path] }, set: { desired in
            self.refresh()
            guard let app = self.app, self.state[keyPath: path] != desired else { return }
            action(app); self.refresh()
        })
    }

    func pick(_ path: KeyPath<GooseSettingsState, Int>, _ action: @escaping (GooseApp, NSMenuItem) -> Void) -> Binding<Int> {
        Binding(get: { self.state[keyPath: path] }, set: { desired in
            self.refresh()
            guard let app = self.app, self.state[keyPath: path] != desired else { return }
            let sender = NSMenuItem(); sender.tag = desired
            action(app, sender); self.refresh()
        })
    }

    func perform(_ action: (GooseApp) -> Void) {
        guard let app else { return }
        action(app); refresh()
    }

    func clearHistory() {
        guard let app, !state.history.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Очистить историю?"
        alert.informativeText = "Записи этого сеанса, включая общие темы и запросы поиска, будут удалены."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Очистить")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        app.clearActionHistory(); refresh()
    }
}

private enum GooseSettingsTab: String, CaseIterable, Identifiable {
    case behaviour, sounds, fun, intelligence, activity, conversations
    var id: Self { self }
    var title: String {
        switch self {
        case .behaviour: return "Поведение"
        case .fun: return "Шутки и мемы"
        case .sounds: return "Характер"
        case .intelligence: return "Интеллект"
        case .activity: return "Очередь и история"
        case .conversations: return "Беседы"
        }
    }
    var icon: String {
        switch self {
        case .behaviour: return "pawprint.fill"
        case .fun: return "quote.bubble.fill"
        case .sounds: return "face.smiling.inverse"
        case .intelligence: return "sparkles"
        case .activity: return "list.bullet.clipboard"
        case .conversations: return "bubble.left.and.bubble.right.fill"
        }
    }
    var subtitle: String {
        switch self {
        case .behaviour: return "Где гуляет гусь, как звучит и какие следы оставляет."
        case .fun: return "Выбери, сколько приятного хаоса впускать в свой день."
        case .sounds: return "Активность, внимательность и чувство юмора твоего гуся."
        case .intelligence: return "Локальный интеллект, роль гуся и область наблюдения."
        case .activity: return "Что запланировал гусь и чем он уже успел заняться."
        case .conversations: return "Твои переписки с гусём, сохранённые на этом Mac."
        }
    }
}

private enum GoosePalette {
    static let canvas = Color(red: 0.98, green: 0.97, blue: 0.945)
    static let sidebar = Color(red: 0.905, green: 0.934, blue: 0.879)
    static let card = Color(red: 1, green: 0.994, blue: 0.974)
    static let stroke = Color(red: 0.888, green: 0.892, blue: 0.842)
    static let ink = Color(red: 0.18, green: 0.23, blue: 0.16)
    static let muted = Color(red: 0.38, green: 0.43, blue: 0.35)
    static let sage = Color(red: 0.32, green: 0.45, blue: 0.30)
    static let lightSage = Color(red: 0.836, green: 0.891, blue: 0.784)
    static let pale = Color(red: 0.937, green: 0.95, blue: 0.906)
    static let orange = Color(red: 0.69, green: 0.37, blue: 0.14)
    static let orangeWash = Color(red: 0.987, green: 0.925, blue: 0.827)
}

/// Screen permission and the current observation switch are distinct.
private enum GooseObservationStatus: Equatable {
    case noPermission, ready, active

    init(allowed: Bool, enabled: Bool) {
        self = !allowed ? .noPermission : (enabled ? .active : .ready)
    }

    var color: Color {
        switch self {
        case .noPermission: return Color(red: 0.79, green: 0.22, blue: 0.22)
        case .ready: return Color(red: 0.85, green: 0.60, blue: 0.13)
        case .active: return Color(red: 0.28, green: 0.68, blue: 0.33)
        }
    }

    var label: String {
        switch self {
        case .noPermission: return "Нет разрешения"
        case .ready: return "Наблюдение выключено"
        case .active: return "Наблюдение включено"
        }
    }

    var detail: String {
        switch self {
        case .noPermission: return "Запись экрана не разрешена в macOS."
        case .ready: return "Разрешение записи экрана выдано, но гусь не наблюдает."
        case .active: return "Разрешение записи экрана выдано, гусь наблюдает."
        }
    }
}

private struct GooseSettingRow<Control: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let control: Control

    init(_ title: String, _ detail: String, @ViewBuilder control: () -> Control) {
        self.title = title; self.detail = detail; self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(GoosePalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control
        }
        .padding(.vertical, 12)
    }
}

private struct GooseSettingsCard<Content: View>: View {
    let title: String?
    let icon: String?
    @ViewBuilder let content: Content
    init(_ title: String? = nil, icon: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.icon = icon; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(spacing: 9) {
                    if let icon {
                        Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(GoosePalette.sage)
                    }
                    Text(title).font(.system(size: 11, weight: .bold)).tracking(0.7)
                        .foregroundStyle(GoosePalette.sage)
                }
                .padding(.top, 2).padding(.bottom, 7)
            }
            content
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoosePalette.card, in: RoundedRectangle(cornerRadius: 19))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(GoosePalette.stroke, lineWidth: 1) }
    }
}

private struct GooseSeparator: View {
    var body: some View { Rectangle().fill(GoosePalette.stroke).frame(height: 1) }
}

private struct GooseChoice: View {
    struct Option {
        let id: Int
        let title: String
        let icon: String?
        init(_ id: Int, _ title: String, icon: String? = nil) { self.id = id; self.title = title; self.icon = icon }
    }
    let options: [Option]
    @Binding var selection: Int
    var body: some View {
        HStack(spacing: 5) {
            ForEach(options, id: \.id) { option in
                let active = selection == option.id
                Button {
                    selection = option.id
                } label: {
                    HStack(spacing: 5) {
                        if let icon = option.icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                        Text(option.title).font(.system(size: 12, weight: active ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(active ? Color.white : GoosePalette.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 5)
                    .background(active ? GoosePalette.sage : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(GoosePalette.pale, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(GoosePalette.stroke, lineWidth: 1))
    }
}

private struct GooseLevelSlider: View {
    let title: String
    let ticks: [String]
    let detail: [String]
    @Binding var selection: Int

    private var selected: Int { min(max(selection, 0), ticks.count - 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 5)
                Text(ticks[selected]).font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(GoosePalette.sage)
            }
            Text(detail[selected]).font(.system(size: 11, weight: .medium))
                .foregroundStyle(GoosePalette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Slider(value: Binding(get: { Double(selected) }, set: { selection = Int($0.rounded()) }),
                   in: 0...Double(ticks.count - 1), step: 1)
                .tint(GoosePalette.sage)
                .accessibilityLabel(title)
                .accessibilityValue(ticks[selected] + ", " + detail[selected])
            HStack(spacing: 1) {
                ForEach(ticks.indices, id: \.self) { index in
                    Button {
                        selection = index
                    } label: {
                        Text(ticks[index]).font(.system(size: 10, weight: selected == index ? .bold : .medium))
                            .foregroundStyle(selected == index ? GoosePalette.sage : GoosePalette.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(selected == index ? GoosePalette.lightSage : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == index ? [.isSelected] : [])
                }
            }
        }
        .padding(.vertical, 12)
    }
}

@MainActor private struct GooseSettingsView: View {
    @ObservedObject var model: GooseSettingsModel
    private var tab: GooseSettingsTab { model.tab }
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar
                Rectangle().fill(GoosePalette.stroke).frame(width: 1)
                VStack(alignment: .leading, spacing: 0) {
                    header
                    ScrollView {
                        VStack(alignment: .leading, spacing: 13) {
                            switch tab {
                            case .behaviour: behaviour
                            case .fun: fun
                            case .sounds: sounds
                            case .intelligence: intelligence
                            case .activity: activity
                            case .conversations: GooseConversationsView(model: model)
                            }
                        }
                        .padding(.horizontal, 27).padding(.top, 6).padding(.bottom, 24)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .id(tab.rawValue + (tab == .conversations ? (model.selectedConversationID?.uuidString ?? "list") : ""))
                    .scrollIndicators(.visible)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(GoosePalette.canvas)
            }
            footer
        }
        .frame(minWidth: 758, idealWidth: 790, minHeight: 580, idealHeight: 620)
        .background(GoosePalette.canvas)
        .tint(GoosePalette.sage)
        .foregroundStyle(GoosePalette.ink)
        .preferredColorScheme(.light)
        .onReceive(timer) { _ in
            if GooseSettingsController.shared.isVisible { model.refresh() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .center, spacing: 5) {
                ZStack {
                    Circle().fill(GoosePalette.lightSage).frame(width: 66, height: 66)
                    Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1)
                        .frame(width: 58, height: 58)
                    if let path = Bundle.main.url(forResource: "Goose", withExtension: "icns"),
                       let image = NSImage(contentsOf: path) {
                        Image(nsImage: image).resizable().scaledToFit().frame(width: 62, height: 62)
                    } else {
                        Text("🪿").font(.system(size: 44))
                    }
                }
                .accessibilityHidden(true)
                Text("Yet Another Goose")
                    .font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(GoosePalette.ink)
                Text("Маленький сосед ✦")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(GoosePalette.muted)
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                Text("НАСТРОЙКИ").font(.system(size: 10, weight: .bold)).tracking(1)
                    .foregroundStyle(GoosePalette.muted).padding(.leading, 9).padding(.bottom, 3)
                ForEach(GooseSettingsTab.allCases) { item in
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { model.tab = item }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.icon)
                                .font(.system(size: 13, weight: .semibold)).frame(width: 20)
                            Text(item == .activity ? "Очередь и лог" : item.title).font(.system(size: 12, weight: tab == item ? .semibold : .medium))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if item == .intelligence {
                                Circle().fill(model.state.observationStatus.color)
                                    .frame(width: 9, height: 9)
                                    .overlay(Circle().strokeBorder(tab == item ? Color.white : Color.white.opacity(0.8), lineWidth: 1))
                                    .help(model.state.observationStatus.detail)
                                    .accessibilityLabel(model.state.observationStatus.label)
                            }
                        }
                        .foregroundStyle(tab == item ? Color.white : GoosePalette.ink)
                        .padding(.horizontal, 11).padding(.vertical, 9)
                        .background(tab == item ? GoosePalette.sage : Color.clear, in: RoundedRectangle(cornerRadius: 11))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == item ? [.isSelected] : [])
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Circle().fill(model.state.chosenAIAvailable ? GoosePalette.sage : GoosePalette.orange).frame(width: 7, height: 7)
                    Text(model.state.chosenAILabel)
                        .font(.system(size: 11, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(model.state.chosenAIHint)
                    .font(.system(size: 10)).foregroundStyle(GoosePalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.44), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 5) {
                Button {
                    model.perform { $0.checkUpdatesNow() }
                } label: {
                    Label("Проверить обновления", systemImage: "arrow.clockwise.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(GoosePalette.sage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Text("Crafted by FoXonWave")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(GoosePalette.muted)
            }
        }
        .padding(.horizontal, 14).padding(.top, 29).padding(.bottom, 11)
        .frame(width: 203)
        .background(GoosePalette.sidebar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tab.title).font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(GoosePalette.ink)
            Text(tab.subtitle).font(.system(size: 12, weight: .medium)).foregroundStyle(GoosePalette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 48).padding(.horizontal, 28).padding(.bottom, 18)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(GoosePalette.sage)
            Text(tab == .intelligence && model.roleDirty ? "Роль ещё не сохранена" : "Изменения сохраняются автоматически").font(.system(size: 11, weight: .medium))
            Spacer()
            Button {
                model.logSection = 0
                withAnimation(.easeInOut(duration: 0.15)) { model.tab = .activity }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "list.bullet.rectangle").font(.system(size: 10, weight: .semibold))
                    Text("В очереди: \(model.state.queueCount)").font(.system(size: 11, weight: .semibold))
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(GoosePalette.sage)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(GoosePalette.lightSage.opacity(0.72), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Открыть список действий")
            Spacer(minLength: 5)
            Button {
                model.perform { $0.quit() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "power").font(.system(size: 11, weight: .semibold))
                    Text("Выйти из приложения").font(.system(size: 11, weight: .semibold))
                    Text("⌘G").font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(GoosePalette.orange)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(GoosePalette.orangeWash, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Выйти из приложения")
            .accessibilityHint("Полностью закрыть гуся")
        }
        .foregroundStyle(GoosePalette.muted)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(GoosePalette.pale)
        .overlay(alignment: .top) { GooseSeparator() }
    }

    private var behaviour: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ПРОГУЛКИ", icon: "leaf.fill") {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Размер гуся")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                        Text("Малыш на рабочем столе или большой гусь?")
                            .font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                        GooseChoice(options: [.init(70, "70%"), .init(100, "100%"), .init(130, "130%"), .init(160, "160%")],
                                    selection: model.pick(\.size) { $0.setSize($1) })
                            .padding(.top, 6)
                    }
                    Spacer(minLength: 0)
                    ZStack {
                        RoundedRectangle(cornerRadius: 18).fill(GoosePalette.lightSage)
                            .frame(width: 100, height: 86)
                        if let path = Bundle.main.url(forResource: "Goose", withExtension: "icns"),
                           let icon = NSImage(contentsOf: path) {
                            Image(nsImage: icon).resizable().scaledToFit()
                                .frame(width: min(94, CGFloat(model.state.size) * 0.62),
                                       height: min(84, CGFloat(model.state.size) * 0.62))
                        } else {
                            Text("🪿").font(.system(size: min(60, CGFloat(model.state.size) * 0.43)))
                        }
                    }
                    .accessibilityHidden(true)
                    .animation(.spring(response: 0.36, dampingFraction: 0.76), value: model.state.size)
                }
                .padding(.vertical, 6)
                GooseSeparator().padding(.vertical, 8)
                Text("Где живёт гусь").font(.system(size: 14, weight: .semibold))
                GooseChoice(options: [
                    .init(0, "Поверх", icon: "square.on.square"),
                    .init(1, "Под окнами", icon: "macwindow"),
                    .init(2, "Авто", icon: "sparkles")
                ], selection: model.pick(\.layer) { $0.changeLayer($1) })
                .padding(.top, 8)
                Text(model.state.layer == 0 ? "Всегда поверх приложений." : model.state.layer == 1 ? "Гуляет за окнами приложений." : "Иногда прячется, иногда выходит погулять.")
                    .font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                    .padding(.top, 5).padding(.bottom, 4)
            }
            GooseSettingsCard("КУРСОР", icon: "cursorarrow.motionlines") {
                toggle("Преследовать курсор", "Гусь отправляется за указателем по экрану.", model.toggle(\.follows) { $0.toggleFollow() })
                GooseSeparator()
                toggle("Проказничать с мышью", model.state.canGrab ? "Иногда хватает курсор и немного его тащит." : "Недоступно: не удалось зарегистрировать ⌘G.", model.toggle(\.grabs) { $0.togglePrank() })
                    .disabled(!model.state.canGrab && !model.state.grabs)
            }
            GooseSettingsCard("ЗВУКИ И ГОЛОС", icon: "speaker.wave.2.fill") {
                toggle("Гусиные звуки", "Издавать короткие «га-га!» во время прогулок.", model.toggle(\.honk) { $0.toggleHonk() })
                GooseSeparator()
                toggle("Голосовые реплики", "Озвучивать шутки системным голосом macOS.", model.toggle(\.voice) { $0.toggleSound() })
            }
            GooseSettingsCard("МАЛЕНЬКИЕ МЕЛОЧИ", icon: "pawprint.fill") {
                toggle("Грязные следы", "Время от времени оставлять отпечатки лапок.", model.toggle(\.mud) { $0.toggleMud() })
                GooseSeparator()
                GooseSettingRow("Отдых", "Гусь время от времени спит и просыпается самостоятельно.") {
                    Image(systemName: "moon.stars.fill").font(.system(size: 20))
                        .foregroundStyle(GoosePalette.sage)
                }
            }
        }
    }

    private var fun: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ЧАСТОТА АКТИВНОСТИ", icon: "timer") {
                GooseChoice(options: [
                    .init(0, "По характеру гуся", icon: "pawprint.fill"),
                    .init(1, "Вручную", icon: "slider.horizontal.3")
                ], selection: model.pick(\.frequencyMode) { $0.setFrequencyMode($1) })
                    .padding(.top, 5).padding(.bottom, 7)
                Text(model.state.frequencyMode == 0
                     ? "Интервалы определяет активность гуся. Ручные значения сохранены."
                     : "Настраивай частоту каждого развлечения независимо.")
                    .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
                HStack(spacing: 5) {
                    frequencySummary("Шутки", effective: model.state.effectiveTextFrequency, enabled: model.state.randomRemarks)
                    frequencySummary("Мемы", effective: model.state.effectiveMemeFrequency, enabled: model.state.automaticMemes && model.state.internet)
                    frequencySummary("GIF", effective: model.state.effectiveGIFFrequency, enabled: model.state.automaticGIF && model.state.internet)
                    frequencySummary("Советы", effective: model.state.effectiveAdviceFrequency, enabled: model.state.automaticAdvice)
                }
            }
            GooseChoice(options: [
                .init(0, "Шутки", icon: "quote.bubble.fill"), .init(1, "Мемы", icon: "photo"),
                .init(2, "GIF", icon: "play.rectangle"), .init(3, "Советы", icon: "lightbulb.fill")
            ], selection: Binding(get: { model.funSection }, set: { model.funSection = $0 }))
            switch model.funSection {
            case 1: memeSettings
            case 2: gifSettings
            case 3: adviceSettings
            default: jokeSettings
            }
        }
    }

    private func frequencySummary(_ title: String, effective: Int, enabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(GoosePalette.muted)
                .lineLimit(1)
            Text(enabled ? Self.frequencyRanges[Self.frequencyIndex(effective)] : "Выкл.")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(enabled ? GoosePalette.sage : GoosePalette.muted)
                .lineLimit(1).minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 7)
        .background(GoosePalette.pale, in: RoundedRectangle(cornerRadius: 8))
    }

    private var jokeSettings: some View {
        GooseSettingsCard("ШУТКИ", icon: "quote.bubble.fill") {
            toggle("Автоматические шутки", "Гусь иногда высказывает неожиданную мысль.", model.toggle(\.randomRemarks) { $0.toggleRandomRemarks() })
            GooseSeparator()
            frequency("Частота шуток и записок", model.pick(\.textFrequency) { $0.setTextFrequency($1) },
                      effective: model.state.effectiveTextFrequency, enabled: model.state.randomRemarks)
            GooseSeparator()
            modeSelector(model.pick(\.jokeMode) { $0.setJokeContentMode($1) })
                .opacity(model.state.randomRemarks ? 1 : 0.48)
                .disabled(!model.state.randomRemarks)
        }
    }

    private var memeSettings: some View {
        GooseSettingsCard("МЕМЫ", icon: "photo.on.rectangle.angled") {
            toggle("Интернет-мемы и GIF", "Загружать общедоступные картинки и GIF.", model.toggle(\.internet) { $0.toggleInternetMemes() })
            GooseSeparator()
            toggle("Автоматически приносить мемы", "Гусь сам ходит за картинками без твоего запроса.", model.toggle(\.automaticMemes) { $0.toggleAutoMemes() })
                .disabled(!model.state.internet)
            GooseSeparator()
            frequency("Частота мемов", model.pick(\.memeFrequency) { $0.setMemeFrequency($1) },
                      effective: model.state.effectiveMemeFrequency, enabled: model.state.automaticMemes && model.state.internet)
            GooseSeparator()
            modeSelector(model.pick(\.memeMode) { $0.setMemeContentMode($1) })
                .opacity(model.state.automaticMemes && model.state.internet ? 1 : 0.48)
                .disabled(!model.state.automaticMemes || !model.state.internet)
        }
    }

    private var gifSettings: some View {
        GooseSettingsCard("GIF", icon: "play.rectangle.fill") {
            toggle("Интернет-мемы и GIF", "Общий доступ к общедоступным картинкам и GIF.", model.toggle(\.internet) { $0.toggleInternetMemes() })
            GooseSeparator()
            toggle("Автоматически приносить GIF", "Гусь сам ходит за анимациями без твоего запроса.", model.toggle(\.automaticGIF) { $0.toggleAutoGIF() })
                .disabled(!model.state.internet)
            GooseSeparator()
            frequency("Частота GIF", model.pick(\.gifFrequency) { $0.setGIFFrequency($1) },
                      effective: model.state.effectiveGIFFrequency, enabled: model.state.automaticGIF && model.state.internet)
            GooseSeparator()
            modeSelector(model.pick(\.gifMode) { $0.setGIFContentMode($1) })
                .opacity(model.state.automaticGIF && model.state.internet ? 1 : 0.48)
                .disabled(!model.state.automaticGIF || !model.state.internet)
            GooseSeparator()
            GooseSettingRow("Трендовые GIF · случайный из подборки до 100", "Публичная подборка GIPHY без ключа. Недавно показанные пропускаются; при сбое берётся доступная часть.") {
                Image(systemName: "shuffle").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(GoosePalette.sage)
            }
        }
    }

    private var adviceSettings: some View {
        GooseSettingsCard("СОВЕТЫ", icon: "lightbulb.fill") {
            toggle("Автоматические советы", "Иногда гусь подсказывает, как облегчить работу.", model.toggle(\.automaticAdvice) { $0.toggleAutoAdvice() })
            GooseSeparator()
            frequency("Частота советов", model.pick(\.adviceFrequency) { $0.setAdviceFrequency($1) },
                      effective: model.state.effectiveAdviceFrequency, enabled: model.state.automaticAdvice)
            GooseSeparator()
            modeSelector(model.pick(\.adviceMode) { $0.setAdviceContentMode($1) })
                .opacity(model.state.automaticAdvice ? 1 : 0.48)
                .disabled(!model.state.automaticAdvice)
        }
    }

    private func modeSelector(_ selection: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Источник").font(.system(size: 13, weight: .semibold))
            if model.state.observing {
                GooseChoice(options: [.init(1, "По контексту", icon: "sparkles"),
                                      .init(2, "Случайно + контекст", icon: "shuffle")],
                            selection: Binding(get: { selection.wrappedValue == 1 ? 1 : 2 },
                                               set: { selection.wrappedValue = $0 }))
                Text("Контекст используется после твоего разрешения. В смешанном режиме доля контекста зависит от внимательности.")
                    .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "shuffle")
                    Text("Случайно")
                    Spacer()
                    Image(systemName: "lock.fill").opacity(0.65)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GoosePalette.sage)
                .padding(.vertical, 8).padding(.horizontal, 11)
                .background(GoosePalette.pale, in: RoundedRectangle(cornerRadius: 9))
                Text("Контекст отключён. Включи наблюдение, чтобы появились другие варианты.")
                    .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sounds: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ХАРАКТЕР", icon: "face.smiling.inverse") {
                GooseLevelSlider(title: "Активность", ticks: Self.activityNames,
                                 detail: Self.activityDetails,
                                 selection: model.pick(\.activityLevel) { $0.setActivityLevel($1) })
                GooseSeparator()
                GooseLevelSlider(title: "Внимательность", ticks: Self.attentionNames,
                                 detail: Self.attentionDetails,
                                 selection: model.pick(\.attentionLevel) { $0.setAttentionLevel($1) })
                GooseSeparator()
                GooseLevelSlider(title: "Язвительность", ticks: Self.sarcasmNames,
                                 detail: Self.sarcasmDetails,
                                 selection: model.pick(\.sarcasmLevel) { $0.setSarcasmLevel($1) })
                Text("Активность определяет интервалы в режиме «По характеру гуся». Внимательность влияет на долю контекстных действий в смешанном режиме.")
                    .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2).padding(.bottom, 6)
            }

        }
    }

    private var intelligence: some View {
        VStack(alignment: .leading, spacing: 13) {
            aiModeCard
            roleCard
            GooseSettingsCard("ОБЛАСТЬ НАБЛЮДЕНИЯ", icon: "lock.shield.fill") {
                HStack(alignment: .top, spacing: 9) {
                    Circle().fill(model.state.observationStatus.color)
                        .frame(width: 9, height: 9)
                        .padding(.top, 3)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.state.observationStatus.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(GoosePalette.ink)
                        Text(model.state.observationStatus.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(GoosePalette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(9)
                .background(GoosePalette.pale, in: RoundedRectangle(cornerRadius: 9))
                .padding(.top, 5).padding(.bottom, 3)
                Text("Что видит гусь").font(.system(size: 14, weight: .semibold)).padding(.top, 8)
                GooseChoice(options: [.init(0, "Активное окно", icon: "macwindow"), .init(1, "Весь экран", icon: "display")], selection: model.pick(\.scope) { $0.setObservationScope($1) })
                    .padding(.top, 8)
                Text(model.state.scope == 0 ? "Только активное окно. OCR выполняется локально." : "Весь текущий экран, кроме приватных и системных окон. OCR выполняется локально.")
                    .font(.system(size: 12)).foregroundStyle(GoosePalette.muted).padding(.top, 5)
                Text("Для смены области необходимо отдельное подтверждение.").font(.system(size: 11)).foregroundStyle(GoosePalette.muted).padding(.top, 4).padding(.bottom, 12)
                GooseSeparator()
                toggle("Наблюдение", "Включается вручную на каждый сеанс, обрабатывается на Mac.", model.toggle(\.observing) { $0.toggleObserve() })
                GooseSeparator()
                GooseSettingRow("Запись экрана", model.state.screenPermission ? "Разрешение macOS выдано." : "Необходим доступ в системных настройках.") {
                    HStack(spacing: 7) {
                        Circle().fill(model.state.screenPermission ? GoosePalette.sage : GooseObservationStatus.noPermission.color).frame(width: 7, height: 7)
                        Text(model.state.screenPermission ? "Разрешено" : "Нет доступа").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(model.state.screenPermission ? GoosePalette.sage : GooseObservationStatus.noPermission.color)
                }
                Button {
                    model.perform { $0.openScreenSettings() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "gearshape.fill")
                        Text("Открыть настройки macOS")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GoosePalette.sage)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                if !model.state.status.isEmpty {
                    GooseSeparator().padding(.top, 6)
                    Text(model.state.status)
                        .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                        .padding(.top, 9).fixedSize(horizontal: false, vertical: true)
                }
            }
            GooseSettingsCard("ПРИВАТНОСТЬ", icon: "hand.raised.fill") {
                Text("Содержимое экрана обрабатывается только на Mac: гусь не хранит снимки и не отправляет наблюдения в сеть. Чувствительные данные по возможности скрываются. В режиме Apple Cloud или Авто через официальную облачную модель Apple могут обрабатываться только текст явно начатых тобой бесед, необходимые предыдущие реплики и настройка роли. Сохранённые беседы можно удалить. История наблюдений за этот сеанс содержит только общие темы и поисковые запросы, без снимков, названий окон и исходного текста.")
                    .font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 5)
                Button {
                    model.perform { $0.privacy() }
                } label: {
                    Label("Подробнее о разрешениях", systemImage: "info.circle.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(GoosePalette.sage)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var aiModeCard: some View {
        GooseSettingsCard("РЕЖИМ ИНТЕЛЛЕКТА", icon: "sparkles") {
            GooseChoice(options: [.init(0, "Локально", icon: "desktopcomputer"),
                                  .init(1, "Apple Cloud", icon: "cloud.fill"),
                                  .init(2, "Авто", icon: "sparkles")],
                        selection: model.pick(\.aiMode) { $0.setAIMode($1) })
                .padding(.top, 5).padding(.bottom, 8)
            Text(aiModeDescription)
                .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                .fixedSize(horizontal: false, vertical: true)
            GooseSeparator().padding(.top, 9)
            aiStatusRow("Локальная модель", available: model.state.aiAvailable,
                        detail: model.state.aiAvailable
                            ? (model.state.russianAI ? "Apple Intelligence · русский язык поддерживается." : "Apple Intelligence · для русского возможен локальный перевод.")
                            : model.state.intelligence)
            GooseSeparator()
            aiStatusRow("Apple Cloud", available: model.state.cloudAIAvailable,
                        detail: model.state.cloudAIStatus.isEmpty
                            ? (model.state.cloudAIAvailable ? "Облачная модель Apple доступна." : "Облачная модель Apple сейчас недоступна.")
                            : model.state.cloudAIStatus)
            if (model.state.aiMode == 1 && !model.state.cloudAIAvailable) ||
                (model.state.aiMode == 2 && !model.state.cloudAIAvailable) ||
                (model.state.aiMode == 0 && !model.state.aiAvailable) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GoosePalette.orange)
                    Text(aiModeWarning)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GoosePalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(GoosePalette.orangeWash, in: RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 8)
            }
            Text("Apple Cloud использует официальный Apple Private Cloud Compute, если доступ разрешён и поддерживается. Наблюдение за экраном, шутки и советы по контексту остаются локальными.")
                .font(.system(size: 10)).foregroundStyle(GoosePalette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4).padding(.bottom, 3)
        }
    }

    private var aiModeDescription: String {
        switch model.state.aiMode {
        case 1:
            return "Только облачная модель для ручной беседы. Если она недоступна, ответ не подменяется локальным."
        case 2:
            return "Автоматически выбирает доступную модель для ручной беседы: облако, а при его недоступности — локальную."
        default:
            return "Ручные беседы выполняются на твоём Mac. Облачная модель не используется."
        }
    }

    private var aiModeWarning: String {
        switch model.state.aiMode {
        case 1: return "В Apple Cloud беседа сейчас недоступна. Переключись на «Локально» или «Авто», чтобы использовать локальную модель."
        case 2:
            return model.state.aiAvailable
                ? "Облако сейчас недоступно. В режиме «Авто» будет использована локальная модель."
                : "Пока недоступны обе модели. Ручная беседа сможет продолжиться после восстановления доступа."
        default: return "Локальная модель сейчас недоступна. Обычные гусиные шутки продолжат работать."
        }
    }

    private func aiStatusRow(_ title: String, available: Bool, detail: String) -> some View {
        GooseSettingRow(title, detail) {
            HStack(spacing: 6) {
                Image(systemName: available ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text(available ? "Доступно" : "Недоступно")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(available ? GoosePalette.sage : GoosePalette.orange)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(available ? GoosePalette.pale : GoosePalette.orangeWash, in: Capsule())
            .accessibilityLabel(title + (available ? ": доступно" : ": недоступно"))
        }
    }

    private var roleCard: some View {
        GooseSettingsCard("РОЛЬ ИНТЕЛЛЕКТА", icon: "person.text.rectangle.fill") {
            Text("Кто я?")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .padding(.top, 4)
            Text("Опиши, кто такой гусь: его роль, способности и то, как он помогает. Это повлияет на диалоги, шутки и советы.")
                .font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5).padding(.bottom, 10)
            ZStack(alignment: .topLeading) {
                TextEditor(text: model.roleBinding)
                    .font(.system(size: 13))
                    .foregroundStyle(GoosePalette.ink)
                    .scrollContentBackground(.hidden)
                    .padding(7)
                    .frame(height: 92)
                    .accessibilityLabel("Кто я? Роль и способности гуся")
                if model.roleDraft.isEmpty {
                    Text("Я специалист по хаосу, я помогу с... ")
                        .font(.system(size: 13))
                        .foregroundStyle(GoosePalette.muted.opacity(0.75))
                        .padding(.horizontal, 12).padding(.vertical, 14)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(GoosePalette.pale, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(GoosePalette.stroke, lineWidth: 1))
            HStack(spacing: 10) {
                Text("\(model.roleDraft.count) / 1500")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(GoosePalette.muted)
                Spacer()
                if model.roleDirty {
                    Button("Отменить") { model.discardRoleEdits() }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GoosePalette.muted).buttonStyle(.plain)
                }
                Button {
                    model.saveRole()
                } label: {
                    Label("Сохранить", systemImage: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(GoosePalette.sage, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(!model.roleDirty)
                .opacity(model.roleDirty ? 1 : 0.44)
            }
            .padding(.top, 9)
            Text("Хранится локально. Не указывай пароли и ключи.")
                .font(.system(size: 10))
                .foregroundStyle(GoosePalette.muted)
                .padding(.top, 8).padding(.bottom, 3)
        }
    }

    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        GooseSettingRow(title, detail) {
            Toggle(title, isOn: value)
                .toggleStyle(.switch)
                .labelsHidden()
                .accessibilityLabel(title)
                .tint(GoosePalette.sage)
        }
    }

    private static let sarcasmNames = ["Добкряк", "Мягкряк", "Хитрокряк", "Язвокряк", "Злюкряк", "Злокряк"]
    private static let sarcasmDetails = ["Добряк — тепло и поддерживающе", "Мягкий — безобидные подколы", "Хитрец — игривый и остроумный", "Остряк — язвительные замечания", "Злюка — дерзко и колко", "Злодей — гусиная бездна сарказма"]
    private static let activityNames = ["Ленивый", "Дремлющий", "Спокойный", "Подвижный", "Шустрый", "Непоседа"]
    private static let activityDetails = ["Почти не отвлекает", "Предпочитает отдых", "Размеренные прогулки", "Чаще занимается своими делами", "Бодрый и общительный", "Постоянно ищет приключения"]
    private static let attentionNames = ["Растяпа", "Рассеянный", "Любопытный", "Внимательный", "Наблюдатель", "Надзор"]
    private static let attentionDetails = ["Почти всегда выбирает случайные действия", "Редко вспоминает контекст", "Иногда интересуется происходящим", "Чаще замечает контекст", "Много внимания к происходящему", "Предпочитает контекст при разрешённом наблюдении"]
    private static let frequencyNames = ["Хаос", "Часто", "Умеренно", "Редко", "Тихо", "Штиль"]
    private static let frequencyRanges = ["10–30 сек.", "30–90 сек.", "45–240 сек.", "120–480 сек.", "300–900 сек.", "600–1800 сек."]
    private static func frequencyIndex(_ value: Int) -> Int { min(max(value, 0), 5) }

    private func frequency(_ title: String, _ selection: Binding<Int>, effective: Int, enabled: Bool) -> some View {
        let manualMode = model.state.frequencyMode == 1
        let displayed = Binding(get: { manualMode ? selection.wrappedValue : effective },
                                set: { if manualMode { selection.wrappedValue = $0 } })
        return VStack(alignment: .leading, spacing: 0) {
            GooseLevelSlider(title: title, ticks: Self.frequencyNames,
                             detail: Self.frequencyRanges, selection: displayed)
                .disabled(!manualMode || !enabled)
            if !manualMode {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                    Text("По характеру · ручная частота: " + Self.frequencyRanges[Self.frequencyIndex(selection.wrappedValue)])
                }
                .font(.system(size: 10, weight: .medium)).foregroundStyle(GoosePalette.muted)
                .padding(.bottom, 10)
            }
        }
        .opacity(enabled ? 1 : 0.48)
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseChoice(options: [.init(0, "Очередь", icon: "list.number"), .init(1, "История", icon: "clock.arrow.circlepath")],
                        selection: Binding(get: { model.logSection }, set: { model.logSection = $0 }))
            if model.logSection == 0 {
                GooseSettingsCard("ДЕЙСТВИЯ В ОЧЕРЕДИ", icon: "list.bullet.rectangle") {
                    HStack {
                        Text("Ожидают: \(model.state.queueCount)").font(.system(size: 16, weight: .semibold, design: .rounded))
                        Spacer()
                        Button {
                            model.perform { $0.clearActionQueue() }
                        } label: {
                            Label("Очистить", systemImage: "xmark.circle")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(GoosePalette.sage)
                        }
                        .buttonStyle(.plain).disabled(model.state.queued.isEmpty)
                    }
                    .padding(.vertical, 8)
                    if model.state.queued.isEmpty {
                        emptyLog("hamper", "Очередь пуста", "Гусь ждёт, пока появится следующее действие.")
                    } else {
                        ForEach(Array(model.state.queued.enumerated()), id: \.element.id) { index, entry in
                            GooseSeparator()
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(index + 1)").font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(GoosePalette.sage)
                                    .frame(width: 27, height: 27)
                                    .background(GoosePalette.pale, in: Circle())
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title).font(.system(size: 13, weight: .semibold))
                                    if !entry.detail.isEmpty {
                                        Text(entry.detail).font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 0)
                                Text(entry.isManual ? "Твой запрос" : "Авто")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(entry.isManual ? GoosePalette.orange : GoosePalette.sage)
                                    .padding(.horizontal, 6).padding(.vertical, 4)
                                    .background(entry.isManual ? GoosePalette.orangeWash : GoosePalette.pale, in: Capsule())
                            }
                            .padding(.vertical, 11)
                        }
                    }
                }
            } else {
                GooseSettingsCard("ЛОКАЛЬНАЯ ИСТОРИЯ", icon: "clock.arrow.circlepath") {
                    HStack {
                        Text("Записей: \(model.state.history.count)").font(.system(size: 16, weight: .semibold, design: .rounded))
                        Spacer()
                        Button {
                            model.clearHistory()
                        } label: {
                            Label("Очистить историю", systemImage: "trash")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(GoosePalette.orange)
                        }
                        .buttonStyle(.plain).disabled(model.state.history.isEmpty)
                    }
                    .padding(.vertical, 8)
                    Text("На время сеанса. Без снимков, названий окон и исходного текста. Только общие темы, запросы и результаты.")
                        .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                        .padding(.bottom, 8)
                    if model.state.history.isEmpty {
                        emptyLog("book.closed", "История пуста", "Здесь появятся выполненные действия и их контекст.")
                    } else {
                        ForEach(model.state.history) { entry in
                            GooseSeparator()
                            historyRow(entry)
                        }
                    }
                }
            }
        }
    }

    private func emptyLog(_ icon: String, _ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 24, weight: .medium)).foregroundStyle(GoosePalette.sage)
            Text(title).font(.system(size: 14, weight: .semibold, design: .rounded))
            Text(detail).font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 26).frame(maxWidth: .infinity)
    }

    private func historyRow(_ entry: GooseHistoryPreview) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                logField("Контекст", entry.context.isEmpty ? "Не использовался" : entry.context)
                logField("Поиск", entry.searchTerms.isEmpty ? "Не выполнялся" : entry.searchTerms.joined(separator: "\n"))
                if !entry.result.isEmpty { logField("Результат", entry.result) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 9).padding(.bottom, 3)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.title).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 10)
                    Text(entry.date, format: .dateTime.day().month().hour().minute().locale(Locale(identifier: "ru_RU")))
                        .font(.system(size: 10)).foregroundStyle(GoosePalette.muted)
                }
                if !entry.result.isEmpty {
                    Text(entry.result).font(.system(size: 11))
                        .foregroundStyle(GoosePalette.muted).lineLimit(2)
                }
                if !entry.context.isEmpty || !entry.searchTerms.isEmpty {
                    let info = [entry.context.isEmpty ? nil : "Контекст: " + entry.context,
                                entry.searchTerms.isEmpty ? nil : "Поиск: " + entry.searchTerms.joined(separator: ", ")]
                        .compactMap { $0 }.joined(separator: " · ")
                    Text(info).font(.system(size: 10)).foregroundStyle(GoosePalette.sage)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
    }

    private func logField(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name.uppercased()).font(.system(size: 10, weight: .semibold))
                .tracking(0.3).foregroundStyle(GoosePalette.sage)
            Text(value).font(.system(size: 12)).foregroundStyle(GoosePalette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(GoosePalette.pale, in: RoundedRectangle(cornerRadius: 9))
    }

}

// Read-only details use only explicitly written conversations from the durable
// local store; no active-window OCR or activity history is included.
@MainActor private struct GooseConversationsView: View {
    @ObservedObject var model: GooseSettingsModel
    @ObservedObject private var store = GooseConversationStore.shared

    private var selected: GooseConversation? {
        guard let id = model.selectedConversationID else { return nil }
        return store.conversations.first { $0.id == id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let error = store.storageError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GoosePalette.orange)
                .padding(12)
                .background(GoosePalette.orangeWash, in: RoundedRectangle(cornerRadius: 12))
            }
            if let conversation = selected {
                detail(conversation)
            } else {
                conversationList
            }
        }
    }

    private var conversationList: some View {
        GooseSettingsCard("СОХРАНЁННЫЕ БЕСЕДЫ", icon: "bubble.left.and.bubble.right.fill") {
            HStack {
                Text("Бесед: \(store.conversations.count)")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Spacer()
                Button { confirmClear() } label: {
                    Label("Удалить все", systemImage: "trash")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(GoosePalette.orange)
                }
                .buttonStyle(.plain).disabled(store.conversations.isEmpty)
            }
            .padding(.vertical, 8)
            Text("Сохраняются только сообщения и изображения из диалога с гусём. Данные наблюдения за экраном сюда не попадают.")
                .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            if store.conversations.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 26, weight: .medium)).foregroundStyle(GoosePalette.sage)
                    Text("Пока нет бесед")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                    Text("Здесь будут диалоги, которые ты начнёшь с гусём.")
                        .font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                }
                .padding(.vertical, 28).frame(maxWidth: .infinity)
            } else {
                ForEach(store.conversations.sorted { $0.createdAt > $1.createdAt }) { conversation in
                    GooseSeparator()
                    conversationRow(conversation)
                }
            }
        }
    }

    private func conversationRow(_ conversation: GooseConversation) -> some View {
        Button {
            model.selectedConversationID = conversation.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(GoosePalette.sage)
                    .frame(width: 34, height: 34)
                    .background(GoosePalette.pale, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(conversation.title.isEmpty ? "Беседа с гусём" : conversation.title)
                            .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 7)
                        dateLabel(conversation.createdAt)
                    }
                    Text(conversation.messages.last.map { $0.text.isEmpty && $0.imagePNG != nil ? "Изображение" : $0.text } ?? "Нет сообщений")
                        .font(.system(size: 11)).foregroundStyle(GoosePalette.muted).lineLimit(2)
                    Text("Сообщений: \(conversation.messages.count)")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(GoosePalette.sage)
                }
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(GoosePalette.muted)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Открыть сохранённую беседу")
    }

    private func detail(_ conversation: GooseConversation) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    model.selectedConversationID = nil
                } label: {
                    Label("Все беседы", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(GoosePalette.sage)
                }.buttonStyle(.plain)
                Spacer()
                Button {
                    confirmDelete(conversation)
                } label: {
                    Label("Удалить беседу", systemImage: "trash")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(GoosePalette.orange)
                }.buttonStyle(.plain)
            }
            GooseSettingsCard {
                Text(conversation.title.isEmpty ? "Беседа с гусём" : conversation.title)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 7) {
                    dateLabel(conversation.createdAt)
                    Text("· Сообщений: \(conversation.messages.count)")
                        .font(.system(size: 11)).foregroundStyle(GoosePalette.muted)
                }
                .padding(.top, 5)
            }
            if conversation.messages.isEmpty {
                Text("В этой беседе нет сообщений.")
                    .font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                    .padding(.vertical, 12)
            } else {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(conversation.messages) { message in
                        messageBubble(message)
                    }
                }
            }
        }
    }

    private func messageBubble(_ message: GooseConversationMessage) -> some View {
        let human = message.human
        return HStack(alignment: .top, spacing: 5) {
            if human { Spacer(minLength: 24) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(human ? "Ты" : "Гусь")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(GoosePalette.sage)
                    Spacer(minLength: 12)
                    dateLabel(message.date)
                }
                if !message.text.isEmpty {
                    Text(message.text).font(.system(size: 13))
                        .foregroundStyle(GoosePalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let data = message.imagePNG {
                    conversationImage(data)
                }
            }
            .padding(12)
            .frame(maxWidth: 440, alignment: .leading)
            .background(human ? GoosePalette.lightSage.opacity(0.74) : GoosePalette.card,
                        in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(GoosePalette.stroke, lineWidth: 1))
            if !human { Spacer(minLength: 24) }
        }
    }

    private func conversationImage(_ data: Data) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image = NSImage(data: data) {
                Button {
                    GooseChatImage.open(data)
                } label: {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 345, maxHeight: 220, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Открыть прикреплённое изображение")
                HStack(spacing: 14) {
                    Button { GooseChatImage.open(data) } label: {
                        Label("Открыть", systemImage: "arrow.up.left.and.arrow.down.right")
                    }.buttonStyle(.plain)
                        .accessibilityLabel("Открыть изображение")
                    Button { GooseChatImage.save(data) } label: {
                        Label("Сохранить PNG", systemImage: "square.and.arrow.down")
                    }.buttonStyle(.plain)
                        .accessibilityLabel("Сохранить изображение PNG")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GoosePalette.sage)
            } else {
                Label("Изображение не удалось открыть", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GoosePalette.orange)
            }
        }
        .padding(.top, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dateLabel(_ date: Date) -> some View {
        Text(date, format: .dateTime.day().month().hour().minute().locale(Locale(identifier: "ru_RU")))
            .font(.system(size: 10)).foregroundStyle(GoosePalette.muted)
            .lineLimit(1)
    }

    private func confirmDelete(_ conversation: GooseConversation) {
        let alert = NSAlert()
        alert.messageText = "Удалить эту беседу?"
        alert.informativeText = "Сообщения этой беседы будут удалены с Mac. Восстановить их не получится."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Удалить")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.delete(conversation.id)
        if !store.conversations.contains(where: { $0.id == conversation.id }) {
            model.selectedConversationID = nil
        }
    }

    private func confirmClear() {
        guard !store.conversations.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Удалить все беседы?"
        alert.informativeText = "Все сохранённые диалоги с гусём будут удалены с Mac. Это действие нельзя отменить."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Удалить всё")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.clear()
        if store.conversations.isEmpty { model.selectedConversationID = nil }
    }
}

@MainActor private final class GooseSettingsController {
    static let shared = GooseSettingsController()
    private var window: NSWindow?
    private var model: GooseSettingsModel?

    var isVisible: Bool { window?.isVisible == true }
    func open(for app: GooseApp, tab: GooseSettingsTab? = nil) {
        if let window, let model {
            if let tab { model.tab = tab; if tab == .activity { model.logSection = 0 } }
            model.refresh()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = GooseSettingsModel(app)
        if let tab { model.tab = tab; if tab == .activity { model.logSection = 0 } }
        let host = NSHostingController(rootView: GooseSettingsView(model: model))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 790, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Настройки"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(srgbRed: 0.98, green: 0.97, blue: 0.945, alpha: 1)
        window.contentViewController = host
        window.minSize = NSSize(width: 758, height: 580)
        window.isReleasedWhenClosed = false
        window.center()
        self.model = model; self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

// Main.swift's menu calls this direct action; settings remain native and separate
// from the goose overlay, so they never swallow desktop cursor events.
@MainActor extension GooseApp {
    @objc func openSettings() {
        GooseSettingsController.shared.open(for: self)
    }

    @objc func openQueue() {
        GooseSettingsController.shared.open(for: self, tab: .activity)
    }
}
