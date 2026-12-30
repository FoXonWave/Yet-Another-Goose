import Foundation

enum GooseRarity:Int,CaseIterable,Identifiable {
    case common,uncommon,rare,epic,legendary
    var id:Int {rawValue}
    var title:String {["Обычная","Необычная","Редкая","Эпическая","Легендарная"][rawValue]}
    var colorHex:UInt32 {[0xf8f7f0,0x6bc983,0x58aafa,0xf5a24f,0xf36367][rawValue]}
    var weight:Int {[48,28,16,7,1][rawValue]}
}
extension GooseHat {
    var rarity:GooseRarity {
        switch cataloguePrice {
        case ...68:return .common
        case ...115:return .uncommon
        case ...190:return .rare
        case ...375:return .epic
        default:return .legendary
        }
    }
}
/// This is a closed, non-purchasable in-app reward pool. Selection is by
/// rarity, then uniformly among unowned hats within that rarity.
enum GooseGacha {
    static let cost=75
    static func candidates(owned:[Int])->[GooseHat] {
        GooseHat.allCases.filter{$0 != .none && $0.price>0 && !owned.contains($0.rawValue)}
    }
    static func odds(owned:[Int])->[Double] {
        let pool=candidates(owned:owned)
        let tiers=Set(pool.map{$0.rarity})
        let total=GooseRarity.allCases.filter{tiers.contains($0)}.reduce(0){$0+$1.weight}
        return GooseRarity.allCases.map{tiers.contains($0) && total>0 ? Double($0.weight)/Double(total):0}
    }
    static func pick(owned:[Int],rarityRoll:Double,hatRoll:Double)->GooseHat? {
        let pool=candidates(owned:owned)
        guard !pool.isEmpty,rarityRoll.isFinite,hatRoll.isFinite else{return nil}
        var r=max(0,min(0.999999999,rarityRoll))
        let probabilities=odds(owned:owned)
        for tier in GooseRarity.allCases {
            let p=probabilities[tier.rawValue]
            guard p>0 else{continue}
            if r<p {
                let hats=pool.filter{$0.rarity==tier}
                let pos=min(hats.count-1,max(0,Int(max(0,min(0.999999999,hatRoll))*Double(hats.count))))
                return hats[pos]
            }
            r-=p
        }
        return pool.last
    }
}
/// Display-only reel: the real outcome is fixed by the wallet transaction.
struct GooseGachaReelPlan {
    static let winnerIndex=32
    let hats:[GooseHat]
    let duration:Double
    init(owned:[Int],winner:GooseHat,duration:Double) {
        self.duration=max(3,min(7,duration))
        hats=(0..<37).map { index in
            index == Self.winnerIndex ? winner :
                (GooseGacha.pick(owned:owned,rarityRoll:Double.random(in:0..<1),hatRoll:Double.random(in:0..<1)) ?? winner)
        }
    }
    func position(elapsed:Double)->Double {
        let t=max(0,min(1,elapsed/duration))
        // Long initial glide, then progressively slower until the winning
        // capsule lands precisely under the marker, with no overshoot.
        return 3+Double(Self.winnerIndex-3)*(1-pow(1-t,3))
    }
    func centered(elapsed:Double)->GooseHat {
        hats[max(0,min(hats.count-1,Int(position(elapsed:elapsed).rounded())))]
    }
    static func fixtureChecks()->Bool {
        for duration in [3.0,5.0,7.0] {
            let plan=Self(owned:[0,1],winner:.crown,duration:duration)
            guard plan.hats.count==37, plan.position(elapsed:0)==3,
                  plan.position(elapsed:duration)==Double(winnerIndex),
                  plan.centered(elapsed:duration) == .crown,
                  plan.centered(elapsed:duration+20) == .crown,
                  plan.hats.allSatisfy({$0.price>0}) else{return false}
            let samples=(0...100).map{plan.position(elapsed:duration*Double($0)/100)}
            guard zip(samples,samples.dropFirst()).allSatisfy({$0<=$1}) else{return false}
        }
        let only=Self(owned:GooseHat.allCases.filter{$0 != .crown}.map{$0.rawValue},winner:.crown,duration:5)
        return only.hats.allSatisfy{$0 == .crown}
    }
}
struct GooseGachaReceipt:Equatable {
    let hat:GooseHat
    let balance:Int
    let owned:[Int]
}

extension GooseHat {
    /// Purely in-app collectible prices. No payment or network integration.
    // Preserve the original rarity independently of later price changes.
    var cataloguePrice:Int {
        if self == .crown{return 3333}
        let base=[0,0,30,45,180,120,90,80,500,110,75,35,15,20,25,65,100,350,50,250,60,55,95,45,85,95,180,110,140,100,120,125,150,70,350,110,95,60,35,50,120,65,100,45,40,55,60,30,85,80,25,25,105,420,150][rawValue]
        // Round half coins upward without introducing fractional purchase prices.
        return (base*3+1)/2
    }
    var price:Int {
        if self == .crown {return 6666}
        // All bonuses are on the previously published prices, rounded half up.
        switch rarity {
        case .common:return cataloguePrice
        case .uncommon:return (cataloguePrice*5+2)/4
        case .rare:return (cataloguePrice*3+1)/2
        case .epic:return cataloguePrice*2
        case .legendary:return (cataloguePrice*7+1)/2
        }
    }
}

enum GooseHatSort:Int,CaseIterable,Identifiable {
    case catalogue,rarityAscending,rarityDescending,priceAscending,priceDescending
    var id:Int {rawValue}
    var title:String { ["По умолчанию","Редкость: от обычных","Редкость: от легендарных","Цена: от меньшей","Цена: от большей"][rawValue] }
    func sorted(_ hats:[GooseHat])->[GooseHat] {
        hats.sorted { a,b in
            switch self {
            case .catalogue:return a.rawValue<b.rawValue
            case .rarityAscending,.rarityDescending:
                if a.rarity != b.rarity {return self == .rarityAscending ? a.rarity.rawValue < b.rarity.rawValue:a.rarity.rawValue > b.rarity.rawValue}
                if a.price != b.price {return a.price<b.price}
            case .priceAscending,.priceDescending:
                if a.price != b.price {return self == .priceAscending ? a.price<b.price:a.price>b.price}
            }
            return a.rawValue<b.rawValue
        }
    }
    static func fixtureChecks()->Bool {
        let hats=GooseHat.allCases
        for mode in allCases {
            let values=mode.sorted(Array(hats.reversed()))
            guard Set(values)==Set(hats),values.count==hats.count else{return false}
            let scores=values.map{ h in mode == .rarityAscending || mode == .rarityDescending ? h.rarity.rawValue : mode == .catalogue ? h.rawValue:h.price}
            let desc=mode == .priceDescending || mode == .rarityDescending
            guard zip(scores,scores.dropFirst()).allSatisfy({desc ? $0 >= $1:$0 <= $1}) else{return false}
        }
        return GooseGacha.cost==75 && GooseHat.crown.price==6666 && GooseHat.teemo.price==270 && GooseHat.mallardHelmet.price==450 && GooseHat.santa.price==0 && hats.reduce(0,{$0+$1.price})==21917
    }
}

/// The wardrobe keeps its existing catalogue order as the default. Unknown
/// dates (including the built-in Santa gift) stay below dated hats in either
/// chronological direction, rather than pretending they were acquired today.
enum GooseWardrobeSort:Int,CaseIterable,Identifiable {
    case catalogue,dateAscending,dateDescending,rarityAscending,rarityDescending
    var id:Int {rawValue}
    var title:String {
        ["По умолчанию","Дата получения: сначала старые","Дата получения: сначала новые","Редкость: от обычных","Редкость: от легендарных"][rawValue]
    }
    func sorted(_ hats:[GooseHat],dates:[Int:Date])->[GooseHat] {
        hats.sorted {a,b in
            if a == .none || b == .none {return a == .none && b != .none}
            switch self {
            case .catalogue:break
            case .dateAscending,.dateDescending:
                let left=dates[a.rawValue],right=dates[b.rawValue]
                if let left,let right,left != right {return self == .dateAscending ? left<right:left>right}
                // Unknown dates have no meaningful chronological position.
                if (left == nil) != (right == nil) {return left != nil}
            case .rarityAscending,.rarityDescending:
                if a.rarity != b.rarity {return self == .rarityAscending ? a.rarity.rawValue<b.rarity.rawValue:a.rarity.rawValue>b.rarity.rawValue}
            }
            return a.rawValue<b.rawValue
        }
    }
    static func fixtureChecks()->Bool {
        let first=Date(timeIntervalSince1970:1_800_000_000),second=first.addingTimeInterval(86400)
        let hats:[GooseHat]=[.santa,.beret,.devil,.none,.teemo,.crown]
        let dates=[GooseHat.teemo.rawValue:first,GooseHat.crown.rawValue:second,GooseHat.devil.rawValue:first]
        let expectedOld:[GooseHat]=[.none,.devil,.teemo,.crown,.santa,.beret]
        let expectedNew:[GooseHat]=[.none,.crown,.devil,.teemo,.santa,.beret]
        guard dateAscending.sorted(hats,dates:dates)==expectedOld,
              dateDescending.sorted(hats,dates:dates)==expectedNew,
              dateAscending.sorted(Array(hats.reversed()),dates:dates)==expectedOld,
              dateDescending.sorted(Array(hats.reversed()),dates:dates)==expectedNew else{return false}
        for mode in [rarityAscending,rarityDescending] {
            let sorted=mode.sorted(hats,dates:dates)
            guard sorted.first == GooseHat.none, Set(sorted)==Set(hats),
                zip(sorted.dropFirst(),sorted.dropFirst(2)).allSatisfy({mode == .rarityAscending ? $0.rarity.rawValue<=$1.rarity.rawValue:$0.rarity.rawValue>=$1.rarity.rawValue}),
                sorted==mode.sorted(Array(hats.reversed()),dates:dates) else{return false}
        }
        return true
    }
}

/// One Codable snapshot keeps ownership, equipped hat, and balance together,
/// so a purchase cannot be separated from its debit across app updates.
@MainActor final class GooseWallet {
    private struct Snapshot:Codable {
        var version=1
        var balance=250
        var owned:[Int]=[GooseHat.none.rawValue,GooseHat.santa.rawValue]
        var equipped=GooseHat.none.rawValue
        var remainder:Double=0
        // Optional for backwards decoding of v0.21.0 wallet snapshots.
        var rewardThirds:Int?=nil
        var lastGachaHat:Int?=nil
        var lastCapReminder:Double?=nil
        // Missing in earlier snapshots. Do not assign guessed dates to old hats.
        var acquisitionDates:[Int:Date]?=nil
    }
    static let key="gooseQuackCoinWalletV1"
    private let prefs:UserDefaults
    private var state:Snapshot
    private var secondsSinceSave:Double=0
    static let initialBalance=250
    static let balanceLimit=6666
    static let accrualSeconds:Double=300
    static let cursorReward=6
    static let contentReward=3
    static let capReminderInterval:Double=1800

    init(prefs:UserDefaults) {
        self.prefs=prefs
        if let data=prefs.data(forKey:Self.key),let decoded=try? JSONDecoder().decode(Snapshot.self,from:data) {
            var clean=decoded
            // Existing over-cap balances remain spendable; never confiscate coins.
            clean.balance=max(0,min(Int.max/4,clean.balance))
            clean.owned=Array(Set(clean.owned.filter{GooseHat(rawValue:$0) != nil} + [GooseHat.none.rawValue,GooseHat.santa.rawValue])).sorted()
            if !clean.owned.contains(clean.equipped){clean.equipped=GooseHat.none.rawValue}
            clean.remainder=clean.remainder.isFinite ? max(0,min(Self.accrualSeconds-0.001,clean.remainder)):0
            clean.rewardThirds=max(0,min(2,clean.rewardThirds ?? 0))
            if clean.balance>=Self.balanceLimit {clean.remainder=0;clean.rewardThirds=0}
            if let reminder=clean.lastCapReminder,!reminder.isFinite {clean.lastCapReminder=nil}
            if let id=clean.lastGachaHat,!clean.owned.contains(id) {clean.lastGachaHat=nil}
            if let dates=clean.acquisitionDates {
                clean.acquisitionDates=dates.filter {id,date in
                    clean.owned.contains(id) && (GooseHat(rawValue:id)?.price ?? 0)>0 && date.timeIntervalSinceReferenceDate.isFinite
                }
            }
            state=clean
        } else {
            // Earlier development versions stored an outfit but no purchases.
            // Preserve the free Santa hat if selected; never invent paid ownership.
            var initial=Snapshot()
            initial.balance=Self.initialBalance
            if prefs.integer(forKey:"gooseHat")==GooseHat.santa.rawValue {initial.equipped=GooseHat.santa.rawValue}
            state=initial
            flush() // The starter grant is a one-time persisted event.
        }
    }

    var balance:Int {state.balance}
    var isAtCap:Bool {state.balance>=Self.balanceLimit}
    var ownedHatIDs:[Int] {state.owned}
    var hatAcquisitionDates:[Int:Date] {state.acquisitionDates ?? [:]}
    var lastGachaHat:GooseHat? {state.lastGachaHat.flatMap{GooseHat(rawValue:$0)}}
    var equipped:GooseHat {GooseHat(rawValue:state.equipped) ?? .none}
    var remainderSeconds:Double {state.remainder}
    func owns(_ hat:GooseHat)->Bool {state.owned.contains(hat.rawValue)}
    func canBuy(_ hat:GooseHat)->Bool {owns(hat) || balance>=hat.price}

    func flush(){
        if let data=try? JSONEncoder().encode(state){prefs.set(data,forKey:Self.key);secondsSinceSave=0}
    }
    @discardableResult func earn(_ amount:Int)->Int {
        guard amount>0 else{return 0}
        let credited=min(max(0,Self.balanceLimit-state.balance),amount)
        guard credited>0 else{return 0}
        state.balance+=credited
        if isAtCap {state.remainder=0;state.rewardThirds=0}
        flush();return credited
    }
    /// User-commanded antics earn exactly one third over time; preserve
    /// fractional thirds without changing existing integer prices/balances.
    @discardableResult func reward(_ base:Int,manual:Bool)->Int {
        guard !isAtCap,(base==Self.cursorReward || base==Self.contentReward) else{return 0}
        if !manual{return earn(base)}
        let total=base+(state.rewardThirds ?? 0)
        state.rewardThirds=total%3
        let earned=earn(total/3)
        if earned==0{flush()}
        return earned
    }
    @discardableResult func advance(seconds:Double)->Int {
        guard seconds.isFinite,seconds>0,!isAtCap else{return 0}
        // The caller supplies monotonic elapsed running time, not calendar time.
        let elapsed=min(86400,seconds)
        state.remainder+=elapsed;secondsSinceSave+=elapsed
        let coins=Int(state.remainder/Self.accrualSeconds)
        state.remainder-=Double(coins)*Self.accrualSeconds
        if coins>0 {let n=earn(coins);if n==0{flush()};return n}
        if secondsSinceSave>=15{flush()}
        return 0
    }
    /// Only record an actual displayed reminder. Throttle across restarts.
    func recordCapReminderIfDue(now:Double)->Bool {
        guard isAtCap,now.isFinite else{return false}
        if let last=state.lastCapReminder,now>=last,now-last<Self.capReminderInterval {return false}
        state.lastCapReminder=now;flush();return true
    }
    private func spentCoins(){if !isAtCap {state.lastCapReminder=nil}}
    @discardableResult func equip(_ hat:GooseHat)->Bool {
        guard owns(hat) else{return false}
        state.equipped=hat.rawValue;flush();return true
    }
    @discardableResult func purchase(_ hat:GooseHat,now:Date=Date())->Bool {
        if owns(hat){return equip(hat)}
        guard hat.price>0,balance>=hat.price else{return false}
        state.balance-=hat.price;spentCoins();state.owned.append(hat.rawValue);state.owned.sort()
        recordAcquisition(hat,now:now)
        state.equipped=hat.rawValue;flush();return true
    }
    private func recordAcquisition(_ hat:GooseHat,now:Date) {
        guard hat.price>0,now.timeIntervalSinceReferenceDate.isFinite else{return}
        if state.acquisitionDates == nil {state.acquisitionDates=[:]}
        // Equip / repeat purchases should never overwrite the original timestamp.
        if state.acquisitionDates?[hat.rawValue] == nil {state.acquisitionDates?[hat.rawValue]=now}
    }

    /// One atomic wallet transaction: the reward is saved with its debit
    /// before any animation starts, so a closed window cannot lose a prize.
    func spin(rarityRoll:Double=Double.random(in:0..<1),hatRoll:Double=Double.random(in:0..<1),now:Date=Date())->GooseGachaReceipt? {
        guard state.balance>=GooseGacha.cost,let hat=GooseGacha.pick(owned:state.owned,rarityRoll:rarityRoll,hatRoll:hatRoll) else{return nil}
        state.balance-=GooseGacha.cost;spentCoins();state.owned.append(hat.rawValue);state.owned.sort();state.lastGachaHat=hat.rawValue
        recordAcquisition(hat,now:now)
        flush()
        return GooseGachaReceipt(hat:hat,balance:state.balance,owned:state.owned)
    }
    static func gachaFixtureChecks()->Bool {
        let name="dev.foxonwave.goose.gacha-fixture.\(UUID().uuidString)"
        guard let prefs=UserDefaults(suiteName:name) else{return false}
        defer{prefs.removePersistentDomain(forName:name)}
        let w=GooseWallet(prefs:prefs)
        let acquisition=Date(timeIntervalSince1970:1_800_000_000)
        guard w.hatAcquisitionDates.isEmpty,w.balance==Self.initialBalance,GooseGacha.candidates(owned:w.ownedHatIDs).count==GooseHat.allCases.count-2 else{return false}
        let odds=GooseGacha.odds(owned:w.ownedHatIDs)
        guard abs(odds.reduce(0,+)-1)<0.000001,odds==[0.48,0.28,0.16,0.07,0.01] else{return false}
        let remainder=Self.initialBalance-GooseGacha.cost*3
        guard let first=w.spin(rarityRoll:0,hatRoll:0,now:acquisition),first.hat.rarity == .common,first.balance==GooseGacha.cost*2+remainder,w.owns(first.hat),
              let second=w.spin(rarityRoll:0.999,hatRoll:0.999,now:acquisition.addingTimeInterval(42)),second.hat.rarity == .legendary,second.balance==GooseGacha.cost+remainder,
              let third=w.spin(rarityRoll:0,hatRoll:0,now:acquisition.addingTimeInterval(60)),third.hat != first.hat,third.balance==remainder,w.spin()==nil else{return false}
        let restored=GooseWallet(prefs:prefs)
        guard restored.balance==remainder,restored.owns(first.hat),restored.owns(second.hat),restored.owns(third.hat),restored.lastGachaHat==third.hat,restored.equipped == .none,
              restored.hatAcquisitionDates == [first.hat.rawValue:acquisition,second.hat.rawValue:acquisition.addingTimeInterval(42),third.hat.rawValue:acquisition.addingTimeInterval(60)] else{return false}
        let allExceptCrown=GooseHat.allCases.filter{$0 != .crown}.map{$0.rawValue}
        guard GooseGacha.odds(owned:allExceptCrown)==[0,0,0,0,1],GooseGacha.pick(owned:allExceptCrown,rarityRoll:0,hatRoll:0) == .crown else{return false}
        return GooseGacha.pick(owned:GooseHat.allCases.map{$0.rawValue},rarityRoll:0,hatRoll:0)==nil
    }

    /// Isolated tests of real persistence, purchase idempotency and time accounting.
    static func fixtureChecks()->Bool {
        let name="dev.foxonwave.goose.wallet-fixture.\(UUID().uuidString)"
        guard let prefs=UserDefaults(suiteName:name) else{return false}
        defer{prefs.removePersistentDomain(forName:name)}
        let wallet=GooseWallet(prefs:prefs)
        let boughtAt=Date(timeIntervalSince1970:1_800_000_000)
        guard GooseWardrobeSort.fixtureChecks(),wallet.hatAcquisitionDates.isEmpty,GooseHat.allCases.count==55,GooseHat.allCases.filter{$0.price==0}==[.none,.santa],
              GooseHat.allCases.filter{$0.price>0}.allSatisfy{(23...6666).contains($0.price)},GooseHat.crown.price==6666,GooseHat.devil.price==45,GooseHat.teemo.price==270,
              wallet.balance==Self.initialBalance,wallet.equipped == .none,wallet.owns(.santa),!wallet.owns(.teemo),
              !wallet.purchase(.teemo),!wallet.equip(.teemo) else{return false}
        guard wallet.advance(seconds:299.5)==0,wallet.advance(seconds:0.5)==1,wallet.balance==251,
              wallet.advance(seconds:750)==2,wallet.remainderSeconds==150,wallet.earn(30)==30,wallet.earn(5)==5,wallet.balance==288 else{return false}
        guard wallet.purchase(.beret,now:boughtAt),wallet.balance==288-GooseHat.beret.price,wallet.owns(.beret),wallet.equipped == .beret,
              wallet.purchase(.beret,now:boughtAt.addingTimeInterval(3600)),wallet.balance==288-GooseHat.beret.price,wallet.hatAcquisitionDates == [GooseHat.beret.rawValue:boughtAt] else{return false}
        wallet.flush()
        let restored=GooseWallet(prefs:prefs)
        guard restored.balance==wallet.balance,restored.ownedHatIDs==wallet.ownedHatIDs,restored.equipped == .beret,restored.hatAcquisitionDates == wallet.hatAcquisitionDates,
              restored.advance(seconds:150)==1,restored.remainderSeconds==0,restored.equip(.santa),restored.earn(-2)==0,
              !restored.purchase(.crown) else{return false}
        let final=GooseWallet(prefs:prefs)
        guard final.balance==wallet.balance+1 && final.owns(.beret) && final.owns(.santa) && final.equipped == .santa else{return false}
        let baseline=final.balance
        guard final.reward(Self.cursorReward,manual:false)==6,final.reward(Self.cursorReward,manual:true)==2,
              final.reward(Self.contentReward,manual:false)==3,final.reward(Self.contentReward,manual:true)==1 else{return false}
        let resumed=GooseWallet(prefs:prefs)
        guard resumed.reward(Self.contentReward,manual:true)==1,resumed.reward(Self.contentReward,manual:true)==1,resumed.balance==baseline+14 else{return false}
        // Cap enforces partial credit, no stored time or manual thirds, and one-time reminders.
        guard resumed.earn(Self.balanceLimit-resumed.balance-1)>0,resumed.advance(seconds:299)==0,
              resumed.reward(Self.cursorReward,manual:false)==1,resumed.balance==Self.balanceLimit,
              resumed.remainderSeconds==0,resumed.advance(seconds:900)==0,resumed.reward(Self.contentReward,manual:true)==0,
              resumed.recordCapReminderIfDue(now:1000),!resumed.recordCapReminderIfDue(now:1001) else{return false}
        let capped=GooseWallet(prefs:prefs)
        guard capped.balance==Self.balanceLimit,!capped.recordCapReminderIfDue(now:2799),capped.recordCapReminderIfDue(now:2800),
              capped.spin(rarityRoll:0,hatRoll:0) != nil,capped.balance==Self.balanceLimit-GooseGacha.cost,
              capped.advance(seconds:299)==0,capped.advance(seconds:1)==1,capped.reward(Self.contentReward,manual:true)==1 else{return false}
        guard capped.earn(1000)==GooseGacha.cost-2,capped.balance==Self.balanceLimit,capped.recordCapReminderIfDue(now:2801),
              capped.purchase(.crown),capped.balance==0,capped.owns(.crown) else{return false}
        // Spending to zero and restoring must never give the starter grant again.
        let empty=GooseWallet(prefs:prefs)
        guard empty.balance==0,empty.owns(.crown),empty.advance(seconds:300)==1 else{return false}
        // A pre-update wallet above the new limit is preserved, but cannot earn more.
        var existing=Snapshot();existing.balance=7000;existing.owned.append(GooseHat.chef.rawValue);existing.equipped=GooseHat.chef.rawValue
        guard let data=try? JSONEncoder().encode(existing) else{return false}
        prefs.set(data,forKey:Self.key)
        let grandfathered=GooseWallet(prefs:prefs)
        return grandfathered.balance==7000 && grandfathered.equipped == .chef && grandfathered.owns(.chef) && grandfathered.hatAcquisitionDates.isEmpty && grandfathered.purchase(.chef,now:boughtAt) && grandfathered.hatAcquisitionDates.isEmpty && grandfathered.earn(10)==0 && grandfathered.advance(seconds:900)==0 && grandfathered.purchase(.crown,now:boughtAt) && grandfathered.balance==334 && grandfathered.hatAcquisitionDates == [GooseHat.crown.rawValue:boughtAt]
    }
}
