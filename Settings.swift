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
    var randomRemarks: Bool
    var automaticMemes: Bool
    var automaticAdvice: Bool
    var internet: Bool
    var observing: Bool
    var screenPermission: Bool
    var layer: Int
    var size: Int
    var textFrequency: Int
    var memeFrequency: Int
    var adviceFrequency: Int
    var jokeMode: Int
    var memeMode: Int
    var adviceMode: Int
    var intelligence: String
    var russianAI: Bool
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
        automaticMemes = app.autoMemesEnabled; automaticAdvice = app.autoAdviceEnabled; internet = app.internetMemes
        observing = app.observing; screenPermission = CGPreflightScreenCaptureAccess()
        layer = app.layerMode; size = Int((app.sizeFactor * 100).rounded())
        textFrequency = app.textFrequency.rawValue; memeFrequency = app.memeFrequency.rawValue
        adviceFrequency = app.adviceFrequency.rawValue
        jokeMode = app.jokeContentMode; memeMode = app.memeContentMode; adviceMode = app.adviceContentMode
        intelligence = GooseBrain.availabilityText()
        russianAI = GooseBrain.supportsRussian()
        role = app.gooseRole
        status = app.lastStatus
        queueCount = app.pendingActionsCount
        queued = app.queuePreview; history = app.historyPreview
        scope = app.observationScope
    }

    var aiAvailable: Bool { intelligence == "Apple Intelligence: доступна" }
}

@MainActor private final class GooseSettingsModel: ObservableObject {
    private weak var app: GooseApp?
    @Published private(set) var state: GooseSettingsState
    @Published var tab: GooseSettingsTab = .behaviour
    @Published var logSection: Int = 0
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
    case behaviour, fun, sounds, intelligence, activity
    var id: Self { self }
    var title: String {
        switch self {
        case .behaviour: return "Поведение"
        case .fun: return "Шутки и мемы"
        case .sounds: return "Характер и звуки"
        case .intelligence: return "Интеллект"
        case .activity: return "Очередь и история"
        }
    }
    var icon: String {
        switch self {
        case .behaviour: return "pawprint.fill"
        case .fun: return "face.smiling.inverse"
        case .sounds: return "waveform"
        case .intelligence: return "sparkles"
        case .activity: return "list.bullet.clipboard"
        }
    }
    var subtitle: String {
        switch self {
        case .behaviour: return "Где гуляет твой пернатый сосед и сколько места занимает."
        case .fun: return "Выбери, сколько приятного хаоса впускать в свой день."
        case .sounds: return "Гусиный голос, характер и маленькие следы."
        case .intelligence: return "Локальный интеллект, роль гуся и область наблюдения."
        case .activity: return "Что запланировал гусь и чем он уже успел заняться."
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
                            }
                        }
                        .padding(.horizontal, 27).padding(.top, 6).padding(.bottom, 24)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .id(tab)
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
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .center, spacing: 5) {
                ZStack {
                    Circle().fill(GoosePalette.lightSage).frame(width: 85, height: 85)
                    Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1)
                        .frame(width: 77, height: 77)
                    if let path = Bundle.main.url(forResource: "Goose", withExtension: "icns"),
                       let image = NSImage(contentsOf: path) {
                        Image(nsImage: image).resizable().scaledToFit().frame(width: 82, height: 82)
                    } else {
                        Text("🪿").font(.system(size: 57))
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
                        }
                        .foregroundStyle(tab == item ? Color.white : GoosePalette.ink)
                        .padding(.horizontal, 11).padding(.vertical, 11)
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
                    Circle().fill(model.state.aiAvailable ? GoosePalette.sage : GoosePalette.orange).frame(width: 7, height: 7)
                    Text(model.state.aiAvailable ? "Apple Intelligence" : "Apple Intelligence недоступна")
                        .font(.system(size: 11, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(model.state.aiAvailable ? "Локальные шутки и контекст" : "Работают обычные шутки")
                    .font(.system(size: 10)).foregroundStyle(GoosePalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.44), in: RoundedRectangle(cornerRadius: 12))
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
        }
        .padding(.horizontal, 14).padding(.top, 39).padding(.bottom, 18)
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
            Image(systemName: "command").font(.system(size: 10, weight: .medium))
            Text("G · Закрыть гуся").font(.system(size: 11))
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
        }
    }

    private var fun: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ШУТКИ", icon: "quote.bubble.fill") {
                toggle("Автоматические шутки", "Гусь иногда высказывает неожиданную мысль.", model.toggle(\.randomRemarks) { $0.toggleRandomRemarks() })
                GooseSeparator()
                frequency("Частота шуток и записок", model.pick(\.textFrequency) { $0.setTextFrequency($1) })
                    .opacity(model.state.randomRemarks ? 1 : 0.48)
                    .disabled(!model.state.randomRemarks)
                GooseSeparator()
                modeSelector(model.pick(\.jokeMode) { $0.setJokeContentMode($1) })
                    .opacity(model.state.randomRemarks ? 1 : 0.48)
                    .disabled(!model.state.randomRemarks)
            }
            GooseSettingsCard("МЕМЫ И GIF", icon: "photo.on.rectangle.angled") {
                toggle("Интернет-мемы", "Загружать общедоступные картинки и GIF.", model.toggle(\.internet) { $0.toggleInternetMemes() })
                GooseSeparator()
                toggle("Автоматически приносить", "Гусь сам ходит за мемами без твоего запроса.", model.toggle(\.automaticMemes) { $0.toggleAutoMemes() })
                    .disabled(!model.state.internet)
                GooseSeparator()
                frequency("Частота мемов и GIF", model.pick(\.memeFrequency) { $0.setMemeFrequency($1) })
                    .opacity(model.state.automaticMemes && model.state.internet ? 1 : 0.48)
                    .disabled(!model.state.automaticMemes || !model.state.internet)
                GooseSeparator()
                modeSelector(model.pick(\.memeMode) { $0.setMemeContentMode($1) })
                    .opacity(model.state.automaticMemes && model.state.internet ? 1 : 0.48)
                    .disabled(!model.state.automaticMemes || !model.state.internet)
                GooseSeparator()
                GooseSettingRow("Трендовые GIF · случайный из подборки до 100", "Публичная подборка GIPHY без ключа. Недавно показанные пропускаются; при сбое берётся доступная часть.") {
                    Image(systemName: "shuffle").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(GoosePalette.sage)
                }
            }
            GooseSettingsCard("СОВЕТЫ", icon: "lightbulb.fill") {
                toggle("Автоматические советы", "Иногда гусь подсказывает, как облегчить работу.", model.toggle(\.automaticAdvice) { $0.toggleAutoAdvice() })
                GooseSeparator()
                frequency("Частота советов", model.pick(\.adviceFrequency) { $0.setAdviceFrequency($1) })
                    .opacity(model.state.automaticAdvice ? 1 : 0.48)
                    .disabled(!model.state.automaticAdvice)
                GooseSeparator()
                modeSelector(model.pick(\.adviceMode) { $0.setAdviceContentMode($1) })
                    .opacity(model.state.automaticAdvice ? 1 : 0.48)
                    .disabled(!model.state.automaticAdvice)
            }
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
                Text("Контекст используется после твоего разрешения, обработка локальная.")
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
            GooseSettingsCard("ГОЛОС", icon: "speaker.wave.2.fill") {
                toggle("Гусиные звуки", "Издавать короткие «га-га!» во время прогулок.", model.toggle(\.honk) { $0.toggleHonk() })
                GooseSeparator()
                toggle("Голосовые реплики", "Озвучивать шутки системным голосом macOS.", model.toggle(\.voice) { $0.toggleSound() })
            }
            GooseSettingsCard("ХАРАКТЕР", icon: "face.smiling.inverse") {
                GooseLevelSlider(title: "Сарказм", ticks: Self.sarcasmNames,
                                 detail: Self.sarcasmDetails,
                                 selection: model.pick(\.sarcasmLevel) { $0.setSarcasmLevel($1) })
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

    private var intelligence: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: model.state.aiAvailable ? "sparkles" : "exclamationmark.triangle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(model.state.aiAvailable ? GoosePalette.sage : GoosePalette.orange)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.60), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.state.aiAvailable ? "Apple Intelligence доступна" : "Apple Intelligence недоступна")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(model.state.aiAvailable
                         ? (model.state.russianAI ? "Локальная модель поддерживает русский язык." : "Русский напрямую не поддерживается: возможен локальный перевод.")
                         : "Контекстные ответы будут ограничены обычными локальными шутками.")
                        .font(.system(size: 12)).foregroundStyle(GoosePalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if !model.state.aiAvailable {
                        Text(model.state.intelligence).font(.system(size: 10)).foregroundStyle(GoosePalette.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(model.state.aiAvailable ? GoosePalette.lightSage : GoosePalette.orangeWash,
                        in: RoundedRectangle(cornerRadius: 19))
            roleCard
            GooseSettingsCard("ОБЛАСТЬ НАБЛЮДЕНИЯ", icon: "lock.shield.fill") {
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
                        Circle().fill(model.state.screenPermission ? GoosePalette.sage : GoosePalette.orange).frame(width: 7, height: 7)
                        Text(model.state.screenPermission ? "Разрешено" : "Нет доступа").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(model.state.screenPermission ? GoosePalette.sage : GoosePalette.orange)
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
                Text("Гусь не хранит снимки, не отправляет содержимое экрана в сеть и не подглядывает в системные настройки. Чувствительные данные по возможности скрываются. История этого сеанса содержит только общие темы и поисковые запросы, без снимков, названий окон и исходного текста. Историю можно удалить.")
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

    private var roleCard: some View {
        GooseSettingsCard("РОЛЬ ИНТЕЛЛЕКТА", icon: "person.text.rectangle.fill") {
            Text("Кто я?")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .padding(.top, 4)
            Text("Опиши профессию, интересы или задачу. Гусь учтёт это в диалоге, запросах, шутках и советах.")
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
                    .accessibilityLabel("Кто я? Роль и пожелания пользователя")
                if model.roleDraft.isEmpty {
                    Text("Ты специалист по PHP, помоги с…")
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

    private func frequency(_ title: String, _ selection: Binding<Int>) -> some View {
        GooseLevelSlider(title: title,
                         ticks: ["Хаос", "Часто", "Умеренно", "Редко", "Тихо", "Штиль"],
                         detail: ["10–30 сек.", "30–90 сек.", "45–240 сек.", "120–480 сек.", "300–900 сек.", "600–1800 сек."],
                         selection: selection)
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
