import AppKit
import CoreGraphics

extension GooseApp {
    func setLayerNow(under:Bool) {
        actualUnder=under
        let level=under ? NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1) : .floating
        panel.level=level
        bubble.level=NSWindow.Level(rawValue:level.rawValue+1)
        dustPanel?.level=NSWindow.Level(rawValue:level.rawValue+1)
        if !hidden{panel.orderFrontRegardless()}
    }
    func applyLayer(forceFront:Bool=false) {
        let below = !forceFront && (layerMode==1 || (layerMode==2 && autoUnder))
        guard panel != nil else{return}
        if layerTransition?.under==below{return}
        if actualUnder==below && layerTransition==nil{return}
        // A layer is changed only at the bottom of the animated dive.
        let now=Date().timeIntervalSinceReferenceDate
        layerTransition=BurrowTransition(under:below,start:now)
        bubble.orderOut(nil);bubbleUntil=0
        goose.walking=false
        if let dustPanel {
            dustView.progress=0;dustView.emerging=false;dustView.needsDisplay=true
            dustPanel.setFrameOrigin(P(position.x+petSize.width/2-dustPanel.frame.width/2,position.y-10))
            dustPanel.orderFrontRegardless()
        }
    }
    private func tickLayer(now:Double)->Bool {
        guard let transition=layerTransition else{return false}
        let p=transition.progress(now)
        goose.burrow=transition.depth(now)
        goose.burrowPhase=CGFloat(p)
        goose.walking=false
        goose.phase += 0.05
        if p>=0.5, actualUnder != transition.under {setLayerNow(under:transition.under)}
        dustView.progress=CGFloat(p<0.5 ? p*2 : (p-0.5)*2)
        dustView.emerging=p>=0.5;dustView.needsDisplay=true
        if p>=1 {
            goose.burrow=0
            goose.burrowPhase=0
            layerTransition=nil;dustPanel?.orderOut(nil)
            nextLayer=now+(actualUnder ? Double.random(in:7...11) : Double.random(in:21...33))
            nextMove=now+0.2
            if bubbleUntil>now {bubble.orderFrontRegardless()}
        }
        return true
    }
    @objc func changeLayer(_ sender:NSMenuItem) {
        layerMode=sender.tag;prefs.set(layerMode,forKey:"layerMode")
        autoUnder=false;nextLayer=Date().timeIntervalSinceReferenceDate+Double.random(in:21...33)
        applyLayer(forceFront:journey != nil || pull != nil || chaseAt != nil)
    }
    @objc func toggleInternetMemes() {
        internetMemes.toggle();prefs.set(internetMemes,forKey:"internetMemes")
        if !internetMemes {cancelDelivery()}
    }
    @objc func dismissMeme() {
        cancelDelivery()
        memePanel.orderOut(nil);memeUntil=0
        let windows=memeWindows;memeWindows=[];windows.forEach{$0.close()}
    }
    func randomInternetMeme(manual:Bool=true) {
        guard !hidden,!isNapping,journey==nil,activeTask==nil else{return}
        let r=GooseRemark(text:["Ничего не подозревал. А я уже здесь.","Я пришёл, увидел и учинил хаос.","Нормальный рабочий день. Пока не пришёл я.","Продуктивность? Это мем, а не отчёт."].randomElement()!,meme:true,source:"Случайный мем")
        beginDelivery(r,category:"general computer use",manual:manual)
    }
    func randomGIF(manual:Bool=true) {
        guard !hidden,!isNapping,journey==nil,activeTask==nil else{return}
        beginDelivery(GooseRemark(text:"Смотри, что я откопал!",meme:true,source:"Случайный мем"),category:"general computer use",preferGIF:true,manual:manual)
    }
    func beginDelivery(_ remark:GooseRemark,category:String,preferGIF:Bool=false,withNote:Bool=false,rewardContent:Bool=true,manual:Bool=false,statisticsKind:GooseContentKind?=nil) {
        guard featureEnabled(.jokes),!hidden,!isNapping,journey==nil,dragOffset==nil else{return}
        releaseCursor()
        bubble.orderOut(nil);bubbleUntil=0;goose.carrying=false
        memePanel.orderOut(nil);memeUntil=0
        let now=Date().timeIntervalSinceReferenceDate
        lastRemarkTime=now
        let display=screenFor(position)
        let others=NSScreen.screens.map(\.frame).filter{$0 != display.frame}
        journey=MemeJourney.make(screen:display.visibleFrame,position:position,goose:petSize,remark:remark,now:now,
                                 physical:display.frame,otherFrames:others)
        walkingSpeed=0
        journey?.note=withNote;journey?.coinEligible=rewardContent;journey?.coinManual=manual
        journey?.statisticsKind=rewardContent ? (statisticsKind ?? (preferGIF ? .gif:withNote ? .joke:.meme)):nil
        applyLayer(forceFront:true)
        if withNote{recordResult("Записка · "+remark.source);return}
        if !internetMemes {journey?.failed=true;recordResult("Интернет отключён");return}
        let key=now
        memeTask=Task{ [weak self] in
            guard let self else{return}
            do {
                let a=try await (preferGIF ? self.memeProvider.fetchTrending(category:category,searchTerms:remark.searchTerms) : self.memeProvider.fetch(category:category,searchTerms:remark.searchTerms))
                guard !Task.isCancelled,self.journey?.started==key else{return}
                self.journey?.asset=a
                self.recordResult(a.sourceName+" · "+a.matchSummary+" · "+String(a.name.prefix(75)),terms:a.searchTerms.isEmpty ? remark.searchTerms:a.searchTerms)
                if remark.source=="Случайный мем" {
                    if !a.isAnimated,let parody=self.gooseParody(for:a),Bool.random() {
                        self.journey?.remark=GooseRemark(text:parody,meme:true,source:"Гусиный ремикс")
                    } else {
                        self.journey?.remark=GooseRemark(text:self.randomCaption(for:a),meme:true,source:remark.source)
                    }
                }
            } catch {
                guard !Task.isCancelled,self.journey?.started==key else{return}
                self.journey?.failed=true
                self.recordResult("Медиа не найдено",terms:remark.searchTerms)
                if preferGIF {self.journey?.remark=GooseRemark(text:"GIF по контексту пока не загрузился. Попробую позже.",meme:false,source:"GIF недоступен")}
            }
        }
    }
    func gooseParody(for a:MemeAsset)->String? {
        let name=a.name.lowercased()
        let parts:(String,String)
        if name.contains("drake") {parts=("РАБОТАТЬ","СТАТЬ ГУСЁМ")}
        else if name.contains("two buttons") || name.contains("nut button") {parts=("СЪЕСТЬ ХЛЕБ","УКРАСТЬ КУРСОР")}
        else if name.contains("distracted boyfriend") {parts=("ВАЖНАЯ ЗАДАЧА","ГУСЬ С МЕМОМ")}
        else if name.contains("this is fine") {parts=("ГУСЬ ВКЛЮЧИЛ ПРОДАКШЕН","ВСЁ ГА-ГА")}
        else if name.contains("waiting") || name.contains("skeleton") {parts=("ЖДУ КРОШКИ","УЖЕ 84 ГОДА")}
        else if name.contains("pikachu") {parts=("УКРАЛ КУРСОР","ЧЕЛОВЕК ЗАМЕТИЛ")}
        else if name.contains("cat") || name.contains("dog") {parts=("КОГДА ТЕБЯ НАЗВАЛИ УТКОЙ","Я ВООБЩЕ-ТО ГУСЬ")}
        else if name.contains("change my mind") {parts=("ГУСЬ ЛУЧШИЙ МЕНЕДЖЕР","ПЕРЕУБЕДИ МЕНЯ")}
        else if name.contains("brain") {parts=("ОТКРЫТЬ ТАБЛИЦУ","НАСТУПИТЬ НА КЛАВИАТУРУ")}
        else if name.contains("gru") {parts=("НАЙТИ КУРСОР","УКРАСТЬ КУРСОР")}
        else if name.contains("uno") {parts=("ОТДАТЬ КРОШКИ","ИЛИ ПОЛУЧИТЬ ГА ×25")}
        else {parts=[("КОГДА ТЕБЕ СКАЗАЛИ РАБОТАТЬ","НО ТЫ ГУСЬ"),("ЖИЗНЬ ПОД КОНТРОЛЕМ","ПОКА НЕТ ГУСЯ"),("ПЯТЬ МИНУТ БЕЗ ХАОСА","НЕ СЕГОДНЯ")].randomElement()!}
        return parts.0+"\n"+parts.1
    }
    func randomCaption(for a:MemeAsset)->String {
        let n=a.name.lowercased()
        let picks:[String]
        if a.isAnimated {picks=["Это я, когда ты наконец сделал перерыв.","Смотри. Это очень важная гусиная информация.","Настроение дня. Официально.","Нашёл своего духовного наставника."]}
        else if n.contains("two buttons") || n.contains("nut button") {picks=["Работать или потрогать гуся? Сложный выбор.","Доделать задачу или добавить новую?"]}
        else if n.contains("skeleton") || n.contains("waiting") {picks=["Я жду, когда ты уйдёшь на обед.","Ожидание ответа от компьютера."]}
        else if n.contains("cat") || n.contains("dog") {picks=["Смотри, конкуренты пытаются быть милыми.","Не покупайся. Гусь всё равно лучше."]}
        else if n.contains("this is fine") || n.contains("disaster") {picks=["Всё под контролем. Пожалуйста, не проверяй.","Когда продакшен работает, а ты уже наполовину в отпуске."]}
        else if n.contains("brain") || n.contains("think") {picks=["Я разработал гениальный план: ничего не делать.","Когда нашёл решение после трёх часов размышлений."]}
        else {picks=["Планировал быть полезным. Вот результат.","Мой отчёт о продуктивности за сегодня.","Не спрашивай, откуда я это украл.","Когда открыл ещё одну вкладку вместо того, чтобы закончить дело.","Я не отвлекаю, я тестирую твою концентрацию.","Всё, официально пора на гусиный перерыв."]}
        return picks.randomElement()!
    }
    func cancelDelivery() {
        let wasRunning=journey != nil
        journey=nil;memeTask?.cancel();memeTask=nil;goose.carrying=false
        memePanel?.orderOut(nil);memeUntil=0
        if let w=carriedWindow {carriedWindow=nil;w.close()}
        if wasRunning,!hidden,let panel {
            let screen=screenFor(NSEvent.mouseLocation)
            position=clampGoal(position,screen:screen);goal=position;placeGoose();panel.orderFrontRegardless()
        }
        if panel != nil {applyLayer()}
    }
    private func moveSpecial(to target:CGPoint,dt:Double,speed:CGFloat,backward:Bool=false)->Bool {
        let dx=target.x-position.x,dy=target.y-position.y,d=hypot(dx,dy)
        guard d>2 else {position=target;goose.walking=false;return true}
        let desired=min(speed,max(22,d*4))
        walkingSpeed+=(desired-walkingSpeed)*(1-exp(-CGFloat(dt)*11))
        let step=min(d,walkingSpeed*dt)
        position=P(position.x+dx/d*step,position.y+dy/d*step)
        if abs(dx)>1 {goose.facing=(dx>0 ? 1 : -1)*(backward ? -1:1)}
        goose.screenHeading=atan2(dy,dx)+(backward ? CGFloat.pi : 0)
        goose.walking=true;advanceGait(distance:step,dt:dt,backward:backward)
        return d-step<=2
    }
    private func prepareMemeCard(_ a:MemeAsset?,_ r:GooseRemark,note:Bool=false) {
        internetMemeView.asset=a;internetMemeView.caption=r.text;internetMemeView.aiSource=r.source;internetMemeView.textOnly=note;internetMemeView.parody=r.source=="Гусиный ремикс"
        let size=internetMemeView.preferredSize()
        memePanel.setContentSize(size);internetMemeView.frame=CGRect(origin:.zero,size:size)
        internetMemeView.needsDisplay=true;memePanel.alphaValue=1
    }
    @discardableResult func presentNativeMeme(_ asset:MemeAsset?,_ remark:GooseRemark,frame:CGRect,show:Bool=true,note:Bool=false,carrying:Bool=false)->NSWindow {
        let view=InternetMemeView()
        view.asset=asset;view.caption=remark.text;view.nativeStyle=true;view.textOnly=note;view.parody=remark.source=="Гусиный ремикс"
        view.frame=CGRect(origin:.zero,size:view.preferredSize())
        view.autoresizingMask=[.width,.height]
        let w=CarriedMemeWindow(contentRect:CGRect(origin:frame.origin,size:view.frame.size),
                       styleMask:[.titled,.closable,.miniaturizable,.resizable],
                       backing:.buffered,defer:false)
        w.beingCarried=carrying;w.title="";w.titleVisibility = .hidden;w.isReleasedWhenClosed=false
        w.backgroundColor = NSColor.windowBackgroundColor
        w.contentMinSize=CGSize(width:220,height:note ? 100:180);w.contentView=view;w.delegate=self
        w.setFrameOrigin(frame.origin)
        if carrying {
            w.level=NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
            w.ignoresMouseEvents=true
        } else {
            w.setFrame(w.constrainFrameRect(w.frame,to:screenFor(frame.origin)),display:false);w.level = .normal
        }
        w.collectionBehavior=[.managed,.participatesInCycle]
        while memeWindows.count>=16 {let oldest=memeWindows.removeFirst();oldest.close()}
        memeWindows.append(w);if show{w.orderFrontRegardless()};return w
    }
    func windowWillClose(_ notification:Notification) {
        guard let w=notification.object as? NSWindow else{return}
        let wasDelivered=memeWindows.contains{$0===w} && carriedWindow !== w
        let userClosed=(w as? CarriedMemeWindow)?.userRequestedClose == true
        memeWindows.removeAll{$0===w}
        if carriedWindow===w {carriedWindow=nil;cancelDelivery()}
        if wasDelivered && userClosed {
            let now=Date().timeIntervalSinceReferenceDate
            _=dismissalReaction.consider(now:now,profile:temperament,userClosed:true,
                enabled:prankEnabled && hotkey.registered,awake:!hidden && !isNapping,
                roll:Double.random(in:0..<1))
        }
    }
    func processDismissalReaction(now:Double,mouse:CGPoint) {
        guard dismissalReaction.pending else{return}
        // Do not interrupt a chat, an existing antic or an explicit request.
        // Briefly wait for the closing click to finish, then abandon stale
        // reactions instead of stealing the cursor minutes later.
        let busy=actionBusy || contextThinking || actionQueue.entries.contains(where:{$0.manual})
        let safe=safeMouse(mouse)
        guard dismissalReaction.take(now:now,enabled:prankEnabled && hotkey.registered,
            awake:!hidden && !isNapping,busy:busy,safe:safe) else{return}
        cancelIdleRoutine()
        actionQueue.remove{!$0.manual && $0.action == .steal}
        recordAction(GooseActionQueue.Entry(action:.steal,manual:false))
        recordResult("Гусь обиделся — окно закрыто")
        angerStart=now
        // Same emergency stop and bounded pursuit as an ordinary prank.
        // Reward remains autonomous, not a manually commanded action.
        manualPrank=true;manualPrankExpires=now+8;cursorRewardManual=false
        captureReadyAt=0;nextPrank=now+0.15
        applyLayer(forceFront:true)
        triggerHonk(now:now,force:false)
    }
    private func placeCard(_ j:MemeJourney) {
        let beak=goose.beakAnchor
        let anchor=P(position.x+beak.x,position.y+beak.y)
        guard let window=carriedWindow else{return}
        let card=window.frame.size
        let raw=P(j.side<0 ? anchor.x-card.width+8 : anchor.x-8,anchor.y-card.height*0.19)
        // The card follows the bill throughout the run. Ease only the
        // final handoff into the screen bounds to avoid a last-frame snap.
        if j.phase == .returning {
            let t=max(0,min(1,(j.motion.progress-0.85)/0.15)),ease=t*t*(3-2*t)
            let settled=P(max(j.screen.minX+8,min(j.screen.maxX-card.width-8,raw.x)),
                          max(j.screen.minY+8,min(j.screen.maxY-card.height-8,raw.y)))
            window.setFrameOrigin(P(raw.x+(settled.x-raw.x)*ease,raw.y+(settled.y-raw.y)*ease))
        }else{window.setFrameOrigin(raw)}
    }
    /// Apply a sample of the continuous, arc-length-parametrized route.
    /// Never brake at intermediate points or change speed at a bend.
    private func advanceJourney(_ j:inout MemeJourney,dt:Double,backward:Bool=false)->Bool {
        let before=position,sample=j.motion.advance(dt:dt)
        position=sample.point
        let dx=position.x-before.x,dy=position.y-before.y
        walkingSpeed=sample.done ? 0:sample.moved/max(0.001,dt)
        if abs(dx)>0.02 {goose.facing=(dx>0 ? 1:-1)*(backward ? -1:1)}
        goose.screenHeading=sample.heading+(backward ? CGFloat.pi:0)
        goose.walking = !sample.done
        if sample.moved>0 {advanceGait(distance:hypot(dx,dy),dt:dt,backward:backward)}
        return sample.done
    }
    private func tickJourney(now:Double,dt:Double)->Bool {
        guard var j=journey else{return false}
        if now-j.started>35 && !j.hasCard {j.failed=true;memeTask?.cancel();recordResult("Тайм-аут загрузки")}
        switch j.phase {
        case .outbound:
            if advanceJourney(&j,dt:dt) {
                j.phase = .waiting;j.edgeAt=now;panel.orderOut(nil)
            }
        case .waiting:
            goose.walking=false;walkingSpeed=0
            if now-j.edgeAt>18 && !j.hasCard {j.failed=true;memeTask?.cancel();recordResult("Тайм-аут загрузки")}
            if now-j.edgeAt>0.5 && (j.hasCard || j.failed) {
                if j.hasCard {
                    let w=presentNativeMeme(j.asset,j.remark,frame:CGRect(origin:j.exit,size:CGSize(width:315,height:240)),show:false,note:j.note,carrying:true)
                    carriedWindow=w
                    j.drop=j.destination(goose:petSize,card:w.frame.size)
                    // This is already the final, native window, including its traffic lights.
                    goose.carrying=true
                    placeCard(j);w.orderFrontRegardless()
                } else {
                    j.drop=GooseScreenMotion.safeOrigin(P(j.verticalExit ? j.exit.x:(j.side<0 ? j.screen.minX+30:j.screen.maxX-petSize.width-30),j.exit.y),visible:j.screen,pet:petSize)
                }
                j.beginReturn(goose:petSize)
                // The pet is already outside the display: settle the model
                // towards the return tangent before it becomes visible.
                goose.screenHeading=j.motion.curve.heading(at:0)+(j.hasCard ? CGFloat.pi:0)
                panel.orderFrontRegardless()
            }
        case .returning:
            if advanceJourney(&j,dt:dt,backward:j.hasCard) {
                goal=position;goose.walking=false;goose.carrying=false
                if j.hasCard {
                    placeCard(j)
                    if let w=carriedWindow {
                        let s=w.frame.size,origin=w.frame.origin
                        w.setFrameOrigin(P(max(j.screen.minX+8,min(j.screen.maxX-s.width-8,origin.x)),max(j.screen.minY+8,min(j.screen.maxY-s.height-8,origin.y))))
                        (w as? CarriedMemeWindow)?.beingCarried=false;w.ignoresMouseEvents=false;w.level = .normal;carriedWindow=nil
                        w.orderFrontRegardless()
                        if j.coinEligible && w.isVisible {
                            if statisticsActive,let kind=j.statisticsKind {
                                // Classify the media actually displayed rather
                                // than just the requested action.
                                let actual=GooseContentKind.displayed(kind,hasImage:!j.note && j.asset != nil,animated:j.asset?.isAnimated == true)
                                gooseStatistics.delivered(actual,window:true)
                            }
                            awardQuackCoins(GooseWallet.contentReward,manual:j.coinManual)
                        }
                    }
                    speak(j.remark)
                    lastSource=(j.note ? "Записка":j.asset?.sourceName ?? "Интернет")+" · "+j.remark.source
                }
                journey=nil;memeTask?.cancel();memeTask=nil
                nextMove=now+3;triggerHonk(now:now,force:false);applyLayer()
                if !j.hasCard {
                    let genuineFallback=j.coinEligible && j.remark.source != "GIF недоступен" && j.remark.source != "Случайный мем" && !j.remark.text.isEmpty
                    showLocal(GooseRemark(text:j.remark.text,meme:true,source:internetMemes ? "Локальный мем · интернет недоступен" : "Локальный мем"),duration:15,rewardContent:genuineFallback,manual:j.coinManual,statisticsKind:j.statisticsKind)
                }
                return true
            }
            if j.hasCard {placeCard(j)}
        }
        journey=j
        return true
    }
    @objc func togglePrank() {
        guard featureEnabled(.cursorTheft) else{return}
        if !hotkey.registered {showLocal(GooseRemark(text:"Не могу схватить курсор без работающего ⌘G. Освободи сочетание клавиш.",meme:false,source:"Безопасность"));return}
        prankEnabled.toggle()
        if prankEnabled {
            let alert=NSAlert();alert.messageText="Разрешить гусю хватать курсор?"
            alert.informativeText="Гусь иногда хватает курсор и уносит его. Клик мыши или ⌘G сразу остановит проказу."
            alert.addButton(withTitle:"Разрешить");alert.addButton(withTitle:"Отмена")
            NSApp.activate(ignoringOtherApps:true)
            if alert.runModal() != .alertFirstButtonReturn {prankEnabled=false;prefs.set(false,forKey:"prankEnabled");return}
            nextPrank=Date().timeIntervalSinceReferenceDate+Double.random(in:temperament.prankInterval)
        } else {releaseCursor()}
        prefs.set(prankEnabled,forKey:"prankEnabled")
    }
    @objc func stealNow() {
        guard prankEnabled,!hidden,journey==nil else{return}
        enqueue(.steal)
    }
    @objc func releaseCursor() {
        dismissalReaction.cancel();angerStart=0
        let wasPrank=chaseAt != nil || pull != nil || manualPrank
        chaseAt=nil;pull=nil;cursorCoinAwarded=false;cursorRewardManual=false;lastWarp=nil;pullAnchor=nil;pullBodyOrigin=nil;captureReadyAt=0;manualPrank=false;manualPrankExpires=0;chaseMoving=false
        if wasPrank {
            if historyPreview.first?.title==GooseAction.steal.title {recordResult("Курсор отпущен")}
            let now=Date().timeIntervalSinceReferenceDate
            nextPrank=now+Double.random(in:temperament.prankInterval)
            goal=position;walkingSpeed=0;returningHome=false;nextMove=max(nextMove,now+1)
        }
        mouseIdleSince=Date().timeIntervalSinceReferenceDate
        if panel != nil {applyLayer(forceFront:journey != nil)}
    }
    private func safeMouse(_ p:CGPoint)->Bool {
        let frame=screenFor(p).visibleFrame.insetBy(dx:28,dy:28)
        return frame.contains(p) && NSEvent.pressedMouseButtons==0
    }
    static func quartzTarget(currentApp:CGPoint,currentQuartz:CGPoint,target:CGPoint)->CGPoint {
        P(currentQuartz.x+target.x-currentApp.x,currentQuartz.y-(target.y-currentApp.y))
    }
    private func warpCursor(to target:CGPoint,mouse:CGPoint)->Bool {
        guard target.x.isFinite,target.y.isFinite else{return false}
        let targetQuartz=P(target.x,CGDisplayBounds(CGMainDisplayID()).height-target.y)
        return CGWarpMouseCursorPosition(targetQuartz) == .success
    }
    private func tickCursor(now:Double,dt:Double,mouse:CGPoint)->Bool {
        if let plan=pull {
            guard prankEnabled,hotkey.registered,NSEvent.pressedMouseButtons==0,now-plan.start<plan.duration+0.15 else {
                releaseCursor();return false
            }
            // Move along a single time-based trajectory; don't feed the
            // animated bill projection back into body position every frame.
            let target=plan.point(at:now)
            let old=position
            let direction=atan2(plan.origin.y-plan.end.y,plan.origin.x-plan.end.x)
            goose.facing=cos(direction)>=0 ? 1:-1
            goose.screenHeading=direction
            let initial=pullBodyOrigin ?? position
            let oldAnchor=pullAnchor ?? goose.beakAnchor
            let actual=goose.beakAnchor
            // Filter the local bill independently of the pointer trajectory.
            // The goose never repositions from the previous warped pointer.
            let k=CGFloat(1-exp(-dt*7))
            let base=P(oldAnchor.x+(actual.x-oldAnchor.x)*k,oldAnchor.y+(actual.y-oldAnchor.y)*k)
            pullAnchor=base
            let path=P(target.x-plan.origin.x,target.y-plan.origin.y)
            let blend=CGFloat(min(1,max(0,(now-plan.start)/0.45)))
            let point=P(initial.x+path.x+(plan.origin.x-base.x-initial.x)*blend,
                        initial.y+path.y+(plan.origin.y-base.y-initial.y)*blend)
            position=point
            let distance=hypot(position.x-old.x,position.y-old.y)
            forceMudUntil=now+0.18
            advanceGait(distance:distance,dt:dt,backward:true);goose.walking=distance>0.02
            // Smoothly track the fixed path even when the pointer is moved
            // physically; skip redundant server calls if already on target.
            if hypot(mouse.x-target.x,mouse.y-target.y)>0.8 || now-plan.start>=plan.duration {
                if !warpCursor(to:target,mouse:mouse) {prankEnabled=false;releaseCursor();lastStatus="Захват курсора недоступен в системе";return false}
                if !cursorCoinAwarded && hypot(target.x-plan.origin.x,target.y-plan.origin.y)>1 {
                    cursorCoinAwarded=true;if statisticsActive {gooseStatistics.stoleCursor()};awardQuackCoins(GooseWallet.cursorReward,manual:cursorRewardManual)
                }
            }
            lastWarp=target
            if now-plan.start>=plan.duration {goal=position;releaseCursor();return true}
            return true
        }
        let moved=hypot(mouse.x-lastMouse.x,mouse.y-lastMouse.y)>2
        if moved {mouseIdleSince=now}
        lastMouse=mouse
        guard !interactionMenuVisible,!GooseUpdater.shared.isPresentingAlert,!chatInProgress,prankEnabled,hotkey.registered,journey==nil,!hidden,!isNapping,dragOffset==nil,!contextThinking,activeTask==nil else {return false}
        if let started=chaseAt {
            // Autonomous pursuit allows some motion, so the goose can
            // actually run across the screen instead of requiring an idle pointer.
            if now-started>9 || !safeMouse(mouse) {releaseCursor();return false}
            let center=P(position.x+petSize.width/2,position.y+petSize.height/2)
            let delta=P(mouse.x-center.x,mouse.y-center.y)
            let heading=atan2(delta.y,delta.x)
            // Stable approach offset, independent of animated head/bill.
            let offset=P(petSize.width/2+cos(heading)*34*sizeFactor,
                         petSize.height/2+sin(heading)*24*sizeFactor)
            let rawDest=P(mouse.x-offset.x,mouse.y-offset.y)
            let dest=GooseScreenMotion.clampPoint(rawDest,to:screenFor(mouse).frame)
            let frames=NSScreen.screens.map(\.frame)
            guard let waypoint=GooseScreenMotion.waypoint(from:position,to:dest,frames:frames) else {releaseCursor();return false}
            let beak=goose.beakAnchor
            let close=hypot(mouse.x-position.x-beak.x,mouse.y-position.y-beak.y)
            let nearBill=close<(captureReadyAt>0 ? 30:22)*sizeFactor
            let atDestination=nearBill ? false:moveSpecial(to:waypoint,dt:dt,speed:245)
            if nearBill || (atDestination && waypoint==dest && dest==rawDest) {
                if captureReadyAt==0 {captureReadyAt=now}
                goose.walking=false
                if now-captureReadyAt>0.22 {
                    let plan=PullPlan.create(at:mouse,in:screenFor(mouse).visibleFrame,time:now)
                    pull=plan;cursorCoinAwarded=false;pullBodyOrigin=position;pullAnchor=goose.beakAnchor
                    forceMudUntil=now+0.18;distanceSinceTrack=0;lastWarp=mouse;chaseAt=nil;chaseMoving=false;captureReadyAt=0
                }
            } else {captureReadyAt=0}
            return true
        }
        if manualPrank,now>=nextPrank,safeMouse(mouse) {
            chaseAt=now;captureReadyAt=0;manualPrank=false;applyLayer(forceFront:true)
            return true
        }
        return false
    }
    func specialTick(now:Double,dt:Double,mouse:CGPoint)->Bool {
        if memePanel.isVisible,journey==nil,now>memeUntil {memePanel.orderOut(nil);memeUntil=0}
        if tickLayer(now:now){return true}
        if tickJourney(now:now,dt:dt){return true}
        if layerMode==2,now>=nextLayer,pull==nil,chaseAt==nil,!contextThinking,dragOffset==nil {
            autoUnder.toggle()
            nextLayer=now+(autoUnder ? Double.random(in:7...11) : Double.random(in:21...33))
            applyLayer()
            if layerTransition != nil{return true}
        }
        return tickCursor(now:now,dt:dt,mouse:mouse)
    }
}
