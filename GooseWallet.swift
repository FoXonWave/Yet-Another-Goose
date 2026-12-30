import Foundation

extension GooseHat {
    /// Purely in-app collectible prices. No payment or network integration.
    var price:Int { [0,0,30,45,180,120,90,80,500,110,75,35,15,20,25,65,100,350,50,250,60][rawValue] }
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

    /// Isolated tests of real persistence, purchase idempotency and time accounting.
    static func fixtureChecks()->Bool {
        let name="dev.foxonwave.goose.wallet-fixture.\(UUID().uuidString)"
        guard let prefs=UserDefaults(suiteName:name) else{return false}
        defer{prefs.removePersistentDomain(forName:name)}
        let wallet=GooseWallet(prefs:prefs)
        guard GooseHat.allCases.count==21,GooseHat.allCases.filter{$0.price==0}==[.none,.santa],
              GooseHat.allCases.filter{$0.price>0}.allSatisfy{(15...500).contains($0.price)},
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
        return final.balance==wallet.balance+1 && final.owns(.beret) && final.owns(.santa) && final.equipped == .santa
    }
}
