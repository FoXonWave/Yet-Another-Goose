import Foundation
import FoundationModels
import Security

enum GooseAIMode:Int,CaseIterable,Sendable {
    case local=0,cloud=1,auto=2
    var label:String {
        switch self {
        case .local:return "Локальная"
        case .cloud:return "Apple Cloud"
        case .auto:return "Авто"
        }
    }
}
enum GooseAIPurpose:Sendable {
    // Screen-derived data and the local persona are never routed to PCC.
    case automaticContext
    // Explicitly typed conversation, with the user's selected provider.
    case typedChat
}
enum GooseAIRoute:Equatable,Sendable {
    case local,cloud
    var label:String {
        switch self {
        case .local:return "На устройстве"
        case .cloud:return "Apple Private Cloud Compute"
        }
    }
}
struct GooseAIAvailability:Sendable {
    let available:Bool
    let title:String
    let detail:String
    var quotaResetAt:Date?=nil
}
struct GooseAIStatus:Sendable {
    let local:GooseAIAvailability
    let cloud:GooseAIAvailability
    func available(for mode:GooseAIMode)->Bool {
        switch mode {
        case .local:return local.available
        case .cloud:return cloud.available
        case .auto:return local.available || cloud.available
        }
    }
}
struct GooseAISelection {
    let session:LanguageModelSession
    let route:GooseAIRoute
}
enum GooseAIBackend {
    enum Unavailable:LocalizedError {
        case local(String),cloud(String),privacyPolicy
        var errorDescription:String? {
            switch self {
            case .local(let message),.cloud(let message):return message
            case .privacyPolicy:return "Автоматический анализ экрана разрешён только на устройстве."
            }
        }
    }

    // Entitlement must come from the process's genuine signed entitlement
    // set. Availability alone is NOT sufficient (Apple's PCC SDK fatals on
    // prompt for unauthorized apps). No entitlements are added by this app.
    static var hasCloudEntitlement:Bool {
        guard let task=SecTaskCreateFromSelf(nil),
              let value=SecTaskCopyValueForEntitlement(task,"com.apple.developer.private-cloud-compute" as CFString,nil),
              CFGetTypeID(value)==CFBooleanGetTypeID(),
              (value as? Bool)==true else{return false}
        // An ad-hoc/self-signed binary is not an authorized Apple developer
        // distribution. Fail closed rather than touching the cloud SDK.
        var code:SecCode?
        guard SecCodeCopySelf([], &code)==errSecSuccess,let code else{return false}
        var requirement:SecRequirement?
        guard SecRequirementCreateWithString("anchor apple generic" as CFString,[],&requirement)==errSecSuccess,
              let requirement else{return false}
        return SecCodeCheckValidity(code,[],requirement)==errSecSuccess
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

    #if compiler(>=6.4)
    @available(macOS 27.0, *)
    private final class CloudStore:Sendable {
        let model=PrivateCloudComputeLanguageModel()
        static let shared=CloudStore()
    }
    #endif
    static func cloudStatus()->GooseAIAvailability {
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            guard hasCloudEntitlement else {
                return .init(available:false,title:"Требуется разрешение Apple",detail:"Эта сборка не имеет утверждённого Apple права Private Cloud Compute. Обычная установка из DMG не предоставляет его.")
            }
            let model=CloudStore.shared.model
            switch model.availability {
            case .available:break
            case .unavailable(.deviceNotEligible):return .init(available:false,title:"Недоступна",detail:"Устройство или регион не поддерживает Apple Private Cloud Compute.")
            case .unavailable(.systemNotReady):return .init(available:false,title:"Сервис не готов",detail:"Apple Private Cloud Compute ещё не готов к запросам.")
            @unknown default:return .init(available:false,title:"Недоступна",detail:"Apple Private Cloud Compute временно недоступен.")
            }
            let quota=model.quotaUsage
            switch quota.status {
            case .limitReached:return .init(available:false,title:"Дневной лимит исчерпан",detail:"Лимит Apple Cloud исчерпан. Дождитесь сброса.",quotaResetAt:quota.resetDate)
            case .belowLimit(let below):
                return .init(available:true,title:below.isApproachingLimit ? "Лимит почти исчерпан":"Доступна",detail:below.isApproachingLimit ? "Дневной лимит Apple Cloud почти исчерпан.":"Apple Private Cloud Compute · действует дневной лимит.",quotaResetAt:quota.resetDate)
            @unknown default:return .init(available:false,title:"Лимит неизвестен",detail:"Не удалось проверить доступный лимит Apple Cloud.")
            }
        }
        #endif
        return .init(available:false,title:"Требуется macOS 27",detail:"Apple Private Cloud Compute доступен начиная с macOS 27 при наличии разрешения Apple.")
    }
    static func status()->GooseAIStatus {
        .init(local:localStatus(),cloud:cloudStatus())
    }
    // Pure routing decision, injectable readiness values for tests.
    // On automatic context the caller cannot accidentally choose cloud.
    static func route(mode:GooseAIMode,purpose:GooseAIPurpose,localAvailable:Bool,cloudAvailable:Bool)->GooseAIRoute? {
        switch purpose {
        case .automaticContext:return localAvailable ? .local:nil
        case .typedChat:
            switch mode {
            case .local:return localAvailable ? .local:nil
            case .cloud:return cloudAvailable ? .cloud:nil
            case .auto:return cloudAvailable ? .cloud:(localAvailable ? .local:nil)
            }
        }
    }
    static func makeSession(mode:GooseAIMode,instructions:String,purpose:GooseAIPurpose = .typedChat) throws->GooseAISelection {
        // Do not even query the cloud SDK for automatic screen processing.
        let local=localStatus()
        let cloud:GooseAIAvailability
        switch purpose {
        case .automaticContext:return try makeLocalSession(instructions:instructions,status:local)
        case .typedChat:
            if mode == .local {return try makeLocalSession(instructions:instructions,status:local)}
            cloud=cloudStatus()
        }
        guard let route=route(mode:mode,purpose:purpose,localAvailable:local.available,cloudAvailable:cloud.available) else {
            if mode == .cloud {throw Unavailable.cloud(cloud.detail)}
            throw Unavailable.local("Нет доступной модели. Локальная: "+local.detail+" Apple Cloud: "+cloud.detail)
        }
        if route == .local {return try makeLocalSession(instructions:instructions,status:local)}
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            // Only reachable after the entitlement + availability + quota checks.
            return GooseAISelection(session:LanguageModelSession(model:CloudStore.shared.model,instructions:instructions),route:.cloud)
        }
        #endif
        throw Unavailable.cloud(cloud.detail)
    }
    private static func makeLocalSession(instructions:String,status:GooseAIAvailability) throws->GooseAISelection {
        guard status.available else{throw Unavailable.local(status.detail)}
        return GooseAISelection(session:LanguageModelSession(model:SystemLanguageModel.default,instructions:instructions),route:.local)
    }
}
