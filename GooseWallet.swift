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
        switch price {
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
    static let cost=50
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
    var price:Int {
        if self == .crown{return 3333}
        let base=[0,0,30,45,180,120,90,80,500,110,75,35,15,20,25,65,100,350,50,250,60,55,95,45,85,95,180,110,140,100,120,125,150,70,350,110,95,60,35,50,120,65,100,45,40,55,60,30,85,80,25,25,105,420][rawValue]
        // Round half coins upward without introducing fractional purchase prices.
        return (base*3+1)/2
    }
}

/// One Codable snapshot keeps ownership, equipped hat, and balance together,
/// so a purchase cannot be separated from its debit across app updates.
@MainActor final class GooseWallet {
    private struct Snapshot:Codable {
        var version=1
        var balance=0
        var owned:[Int]=[GooseHat.none.rawValue,GooseHat.santa.rawValue]
        var equipped=GooseHat.none.rawValue
        var remainder:Double=0
        // Optional for backwards decoding of v0.21.0 wallet snapshots.
        var rewardThirds:Int?=nil
        var lastGachaHat:Int?=nil
    }
    static let key="gooseQuackCoinWalletV1"
    private let prefs:UserDefaults
    private var state:Snapshot
    private var secondsSinceSave:Double=0
    private static let balanceLimit=Int.max/4

    init(prefs:UserDefaults) {
        self.prefs=prefs
        if let data=prefs.data(forKey:Self.key),let decoded=try? JSONDecoder().decode(Snapshot.self,from:data) {
            var clean=decoded
            clean.balance=max(0,min(Self.balanceLimit,clean.balance))
            clean.owned=Array(Set(clean.owned.filter{GooseHat(rawValue:$0) != nil} + [GooseHat.none.rawValue,GooseHat.santa.rawValue])).sorted()
            if !clean.owned.contains(clean.equipped){clean.equipped=GooseHat.none.rawValue}
            clean.remainder=clean.remainder.isFinite ? max(0,min(59.999,clean.remainder)):0
            clean.rewardThirds=max(0,min(2,clean.rewardThirds ?? 0))
            if let id=clean.lastGachaHat,!clean.owned.contains(id) {clean.lastGachaHat=nil}
            state=clean
        } else {
            // Earlier development versions stored an outfit but no purchases.
            // Preserve the free Santa hat if selected; never invent paid ownership.
            var initial=Snapshot()
            if prefs.integer(forKey:"gooseHat")==GooseHat.santa.rawValue {initial.equipped=GooseHat.santa.rawValue}
            state=initial
        }
    }

    var balance:Int {state.balance}
    var ownedHatIDs:[Int] {state.owned}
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
        let credited=min(Self.balanceLimit-state.balance,amount)
        guard credited>0 else{return 0}
        state.balance+=credited;flush();return credited
    }
    /// User-commanded antics earn exactly one third over time; preserve
    /// fractional thirds without changing existing integer prices/balances.
    @discardableResult func reward(_ base:Int,manual:Bool)->Int {
        guard base==5 || base==15 else{return 0}
        if !manual{return earn(base)}
        let total=base+(state.rewardThirds ?? 0)
        state.rewardThirds=total%3
        let earned=earn(total/3)
        if earned==0{flush()}
        return earned
    }
    @discardableResult func advance(seconds:Double)->Int {
        guard seconds.isFinite,seconds>0 else{return 0}
        // The caller supplies monotonic elapsed running time, not calendar time.
        let elapsed=min(86400,seconds)
        state.remainder+=elapsed;secondsSinceSave+=elapsed
        let coins=Int(state.remainder/60)
        state.remainder-=Double(coins)*60
        if coins>0 {let n=earn(coins);if n==0{flush()};return n}
        if secondsSinceSave>=15{flush()}
        return 0
    }
    @discardableResult func equip(_ hat:GooseHat)->Bool {
        guard owns(hat) else{return false}
        state.equipped=hat.rawValue;flush();return true
    }
    @discardableResult func purchase(_ hat:GooseHat)->Bool {
        if owns(hat){return equip(hat)}
        guard hat.price>0,balance>=hat.price else{return false}
        state.balance-=hat.price;state.owned.append(hat.rawValue);state.owned.sort()
        state.equipped=hat.rawValue;flush();return true
    }

    /// One atomic wallet transaction: the reward is saved with its debit
    /// before any animation starts, so a closed window cannot lose a prize.
    func spin(rarityRoll:Double=Double.random(in:0..<1),hatRoll:Double=Double.random(in:0..<1))->GooseGachaReceipt? {
        guard state.balance>=GooseGacha.cost,let hat=GooseGacha.pick(owned:state.owned,rarityRoll:rarityRoll,hatRoll:hatRoll) else{return nil}
        state.balance-=GooseGacha.cost;state.owned.append(hat.rawValue);state.owned.sort();state.lastGachaHat=hat.rawValue
        flush()
        return GooseGachaReceipt(hat:hat,balance:state.balance,owned:state.owned)
    }
    static func gachaFixtureChecks()->Bool {
        let name="dev.foxonwave.goose.gacha-fixture.\(UUID().uuidString)"
        guard let prefs=UserDefaults(suiteName:name) else{return false}
        defer{prefs.removePersistentDomain(forName:name)}
        let w=GooseWallet(prefs:prefs)
        guard w.spin()==nil,w.balance==0,GooseGacha.candidates(owned:w.ownedHatIDs).count==52 else{return false}
        let odds=GooseGacha.odds(owned:w.ownedHatIDs)
        guard abs(odds.reduce(0,+)-1)<0.000001,odds==[0.48,0.28,0.16,0.07,0.01] else{return false}
        w.earn(150)
        guard let first=w.spin(rarityRoll:0,hatRoll:0),first.hat.rarity == .common,first.balance==100,w.owns(first.hat),
              let second=w.spin(rarityRoll:0.999,hatRoll:0.999),second.hat.rarity == .legendary,second.balance==50,
              let third=w.spin(rarityRoll:0,hatRoll:0),third.hat != first.hat,third.balance==0,w.spin()==nil else{return false}
        let restored=GooseWallet(prefs:prefs)
        guard restored.balance==0,restored.owns(first.hat),restored.owns(second.hat),restored.owns(third.hat),restored.lastGachaHat==third.hat,restored.equipped == .none else{return false}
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
        guard GooseHat.allCases.count==54,GooseHat.allCases.filter{$0.price==0}==[.none,.santa],
              GooseHat.allCases.filter{$0.price>0}.allSatisfy{(23...3333).contains($0.price)},GooseHat.crown.price==3333,GooseHat.devil.price==45,GooseHat.teemo.price==180,
              wallet.balance==0,wallet.equipped == .none,wallet.owns(.santa),!wallet.owns(.teemo),
              !wallet.purchase(.teemo),!wallet.equip(.teemo) else{return false}
        guard wallet.advance(seconds:59.5)==0,wallet.advance(seconds:0.5)==1,wallet.balance==1,
              wallet.advance(seconds:150)==2,wallet.remainderSeconds==30,wallet.earn(30)==30,wallet.earn(5)==5,wallet.balance==38 else{return false}
        guard wallet.purchase(.beret),wallet.balance==38-GooseHat.beret.price,wallet.owns(.beret),wallet.equipped == .beret,
              wallet.purchase(.beret),wallet.balance==38-GooseHat.beret.price else{return false}
        wallet.flush()
        let restored=GooseWallet(prefs:prefs)
        guard restored.balance==wallet.balance,restored.ownedHatIDs==wallet.ownedHatIDs,restored.equipped == .beret,
              restored.advance(seconds:30)==1,restored.remainderSeconds==0,restored.equip(.santa),restored.earn(-2)==0,
              !restored.purchase(.crown) else{return false}
        let final=GooseWallet(prefs:prefs)
        guard final.balance==wallet.balance+1 && final.owns(.beret) && final.owns(.santa) && final.equipped == .santa else{return false}
        let baseline=final.balance
        guard final.reward(15,manual:false)==15,final.reward(15,manual:true)==5,
              final.reward(5,manual:false)==5,final.reward(5,manual:true)==1 else{return false}
        let resumed=GooseWallet(prefs:prefs)
        return resumed.reward(5,manual:true)==2 && resumed.reward(5,manual:true)==2 && resumed.balance==baseline+30
    }
}
