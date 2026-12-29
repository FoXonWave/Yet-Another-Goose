import Foundation
import FoundationModels

struct GooseAIAvailability:Sendable {
    let available:Bool
    let title:String
    let detail:String
}

/// The AI provider is exclusively the on-device Apple Intelligence model.
enum GooseAIBackend {
    // The prior provider selection is obsolete. Remove it without touching
    // unrelated preferences; the only remaining provider is local.
    static func migratePreferences(_ defaults:UserDefaults) {
        defaults.removeObject(forKey:"aiMode")
    }
    static func localStatus()->GooseAIAvailability {
        switch SystemLanguageModel.default.availability {
        case .available:return .init(available:true,title:"Доступна",detail:"Apple Intelligence · обработка на устройстве")
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:return .init(available:false,title:"Недоступна",detail:"Устройство не поддерживает Apple Intelligence.")
            case .appleIntelligenceNotEnabled:return .init(available:false,title:"Выключена",detail:"Включите Apple Intelligence в настройках macOS.")
            case .modelNotReady:return .init(available:false,title:"Модель не готова",detail:"Apple Intelligence ещё загружает локальную модель.")
            @unknown default:return .init(available:false,title:"Недоступна",detail:"Локальная модель пока недоступна.")
            }
        }
    }
    struct Unavailable:LocalizedError {
        let detail:String
        var errorDescription:String? {detail}
    }
    static func makeSession(instructions:String) throws->LanguageModelSession {
        let status=localStatus()
        guard status.available else{throw Unavailable(detail:status.detail)}
        return LanguageModelSession(model:SystemLanguageModel.default,instructions:instructions)
    }
    static func migrationFixtureChecks()->Bool {
        let suiteName="goose-local-provider-fixture-"+UUID().uuidString
        guard let defaults=UserDefaults(suiteName:suiteName) else{return false}
        defer{defaults.removePersistentDomain(forName:suiteName)}
        defaults.set("keep",forKey:"gooseRole")
        for legacy in [0,1,2,999] {
            defaults.set(legacy,forKey:"aiMode")
            migratePreferences(defaults)
            if defaults.object(forKey:"aiMode") != nil || defaults.string(forKey:"gooseRole") != "keep" {return false}
        }
        return true
    }
}
