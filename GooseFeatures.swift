import Foundation

/// Master switches, independent from individual behavior preferences.
enum GooseFeature:String,CaseIterable,Identifiable {
    case observation,jokes,cursorTheft,conversations,sounds,hats,gacha
    var id:String {rawValue}
    var title:String {
        switch self {
        case .observation:return "Наблюдательность"
        case .jokes:return "Шутки"
        case .cursorTheft:return "Кража курсора"
        case .conversations:return "Разговоры"
        case .sounds:return "Звуки"
        case .hats:return "Шапки"
        case .gacha:return "Гатча"
        }
    }
    var detail:String {
        switch self {
        case .observation:return "Гусь может подмечать происходящее в активном окне и реагировать на него, если ты разрешишь."
        case .jokes:return "Приносит мемы, GIF, записки и советы и шутит с тобой."
        case .cursorTheft:return "Иногда догоняет указатель мышки и уносит его на прогулку."
        case .conversations:return "Можно поговорить с гусем и продолжать беседы с ним."
        case .sounds:return "Кряканье и необязательная озвучка его реплик."
        case .hats:return "Наряды, примерка и магазин за виртуальные крякойны."
        case .gacha:return "Капсульный автомат со случайными шапками за крякойны."
        }
    }
    var icon:String {
        switch self {
        case .observation:return "eye"
        case .jokes:return "face.smiling"
        case .cursorTheft:return "cursorarrow.rays"
        case .conversations:return "bubble.left.and.bubble.right"
        case .sounds:return "speaker.wave.2"
        case .hats:return "theatermasks"
        case .gacha:return "shippingbox"
        }
    }
}
struct GooseGraphicsPreset:Equatable {
    let shadow:Int
    let antialias:Int
    let resolution:Int
    static let all:[Self]=[
        .init(shadow:0,antialias:0,resolution:50),
        .init(shadow:1,antialias:0,resolution:100),
        .init(shadow:3,antialias:1,resolution:100),
        .init(shadow:4,antialias:1,resolution:125),
        .init(shadow:4,antialias:2,resolution:150)
    ]
    static let names=["Минимальный","Низкие","Средние","Высокие","Ультра-кряк"]
}
