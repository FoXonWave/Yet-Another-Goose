import Foundation

enum GooseAction: String, Equatable, CaseIterable {
    case comment, contextMeme, contextGIF, tip, randomTip, joke, randomMeme, trendingGIF, note, honk, steal, nap, aiNotice
    var requiresObservation:Bool {
        switch self {case .comment,.contextMeme,.contextGIF,.tip:return true;default:return false}
    }
    var requiresInternet:Bool {
        switch self {case .contextGIF,.contextMeme,.randomMeme,.trendingGIF:return true;default:return false}
    }
    var title:String {
        switch self {
        case .comment:return "Шутка по контексту"
        case .contextMeme:return "Мем по контексту"
        case .contextGIF:return "GIF по контексту"
        case .tip:return "Совет по контексту"
        case .randomTip:return "Случайный совет"
        case .joke:return "Случайная шутка"
        case .randomMeme:return "Случайный мем"
        case .trendingGIF:return "Трендовый GIF"
        case .note:return "Записка"
        case .honk:return "Га-га!"
        case .steal:return "Украсть курсор"
        case .nap:return "Сон"
        case .aiNotice:return "Статус Apple Intelligence"
        }
    }
    var family:String {
        switch self {
        case .comment,.joke,.note:return "text"
        case .tip,.randomTip:return "advice"
        case .contextMeme,.randomMeme:return "meme"
        case .contextGIF,.trendingGIF:return "gif"
        default:return rawValue
        }
    }
}
struct GooseActionQueue {
    struct Entry:Equatable {let id=UUID();let action:GooseAction;let manual:Bool}
    private(set) var entries:[Entry]=[]
    var count:Int {entries.count}
    var isEmpty:Bool {entries.isEmpty}
    mutating func push(_ action:GooseAction,manual:Bool) {
        // Timed duplicates are coalesced, preventing an endless backlog after
        // a long generation or nap. Explicit requests retain FIFO order.
        if !manual && entries.contains(where:{$0.action.family==action.family}) {return}
        let entry=Entry(action:action,manual:manual)
        if manual,let index=entries.firstIndex(where:{!$0.manual}) {entries.insert(entry,at:index)}
        else {entries.append(entry)}
    }
    mutating func pop()->Entry? {entries.isEmpty ? nil : entries.removeFirst()}
    mutating func remove(where predicate:(Entry)->Bool){entries.removeAll(where:predicate)}
    mutating func clear(){entries.removeAll()}
}
