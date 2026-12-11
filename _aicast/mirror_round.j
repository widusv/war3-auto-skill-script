globals
    // Original roster, numbered 1..48. Store labels before corpses decay.
    integer array rosterType
    string array rosterName
    integer array deathSeq
    integer array deathsInLane
    real array deathTime
    real array deathMana
    integer array effectCount
    real array firstEffect
    unit array bFighters
    boolean bEngaged = false
    integer array bAliveSamples
    integer array bHowlSamples
    integer array bDevourStarts
    integer array bDevourWithHowl
    integer array bHowledInCircle
    rect array arena
    boolean array finished
    string array outcome
    string array survivors
    integer survivorCount = 0
    integer array spellList
    integer spellCount = 0
    hashtable book = null
    timer settle = null
    timer meter = null
    boolean engaged = false
    real startTime = 0.
    integer startFilters = 0
    integer peakFilters = 0
    real lastWindow = 0.
    string array windows
    integer windowCount = 0
    string reportPath = ""
    string array spellTrace
    integer traceCount = 0
    integer traceDropped = 0
endglobals

function MirrorLane takes unit u returns integer
    if GetUnitY(u) > 0. then
        return 1
    endif
    return 2
endfunction

function MirrorSpell takes integer lane, integer aid returns nothing
    if not HaveSavedBoolean(book, 0, aid) then
        set spellList[spellCount] = aid
        set spellCount = spellCount + 1
        call SaveBoolean(book, 0, aid, true)
    endif
    call SaveBoolean(book, lane, aid, true)
endfunction

function MirrorBegin takes nothing returns nothing
    if MirrorLane(GetTriggerUnit()) == 2 then
        set bEngaged = true
    endif
    if not engaged then
        set engaged = true
        set startTime = TimerGetElapsed(zzAIC_Clock)
        set startFilters = zzAIC_StatFilter
    endif
endfunction

// Values are read at the event itself. They are not reconstructed damage or recovery.
function MirrorTrace takes unit u, integer aid, string stage returns nothing
    local integer slot = LoadInteger(book,5,GetHandleId(u))
    local unit target
    local integer targetSlot = 0
    if slot <= 0 or finished[MirrorLane(u)] then
        return
    endif
    if traceCount >= 1024 then
        set traceDropped = traceDropped + 1
        return
    endif
    set target = GetSpellTargetUnit()
    if target != null then
        set targetSlot = LoadInteger(book,5,GetHandleId(target))
    endif
    set spellTrace[traceCount] = "t=" + R2S(TimerGetElapsed(zzAIC_Clock)) + " " + stage + " roster=" + I2S(slot) + " aid=" + I2S(aid) + " hp=" + R2S(GetWidgetLife(u)) + " mana=" + R2S(GetUnitState(u,UNIT_STATE_MANA)) + " target-roster=" + I2S(targetSlot) + " point=" + R2S(GetSpellTargetX()) + "," + R2S(GetSpellTargetY())
    set traceCount = traceCount + 1
    set target = null
endfunction

function MirrorTraceCast takes nothing returns nothing
    call MirrorTrace(GetTriggerUnit(),GetSpellAbilityId(),"cast")
endfunction

function MirrorTraceEnd takes nothing returns nothing
    call MirrorTrace(GetTriggerUnit(),GetSpellAbilityId(),"endcast")
endfunction

function MirrorEffect takes nothing returns nothing
    local unit u = GetTriggerUnit()
    local integer lane = MirrorLane(u)
    local integer aid = GetSpellAbilityId()
    local integer key = 10 + 2 * lane + GetPlayerId(GetOwningPlayer(u))
    local integer i = LoadInteger(book,3,aid)
    local real now
    local real x
    local real y
    local real dx
    local real dy
    local real radius
    local integer slot
    local unit primary
    if not finished[lane] then
        call MirrorTrace(u,aid,"effect")
        call MirrorBegin()
        call MirrorSpell(lane, aid)
        set slot = LoadInteger(book,5,GetHandleId(u))
        if slot > 0 then
            if effectCount[slot] == 0 then
                set firstEffect[slot] = TimerGetElapsed(zzAIC_Clock)
            endif
            set effectCount[slot] = effectCount[slot] + 1
            call SaveInteger(book,200+slot,aid,LoadInteger(book,200+slot,aid)+1)
        endif
        if HaveSavedInteger(book,3,aid) and zzAIC_AbilKind[i] == 0 then
            set primary = GetSpellTargetUnit()
            if primary != null then
                set slot = LoadInteger(book,5,GetHandleId(primary))
                if slot > 0 then
                    call SaveInteger(book,300+slot,aid,LoadInteger(book,300+slot,aid)+1)
                endif
                set primary = null
            endif
        endif
        call SaveInteger(book, key, aid, LoadInteger(book, key, aid) + 1)
        // Compare consecutive effects of the same skill, side and arena without a spatial scan.
        if HaveSavedInteger(book,3,aid) and (zzAIC_AbilDevour[i] == 1 or zzAIC_AbilRole[i] == 8) then
            set x = GetUnitX(u)
            set y = GetUnitY(u)
            if zzAIC_AbilDevour[i] == 1 then
                set x = GetSpellTargetX()
                set y = GetSpellTargetY()
            endif
            set now = TimerGetElapsed(zzAIC_Clock)
            set dx = x - LoadReal(book,100+key,aid)
            set dy = y - LoadReal(book,120+key,aid)
            set radius = 0.5 * zzAIC_AbilArea[i]
            if HaveSavedReal(book,140+key,aid) and now - LoadReal(book,140+key,aid) <= 0.75 and dx*dx + dy*dy <= radius*radius then
                call SaveInteger(book,160+key,aid,LoadInteger(book,160+key,aid)+1)
            endif
            call SaveReal(book,100+key,aid,x)
            call SaveReal(book,120+key,aid,y)
            call SaveReal(book,140+key,aid,now)
        endif
    endif
    set u = null
endfunction

// Only on the mirror map. Sample the original B roster, never enumerate the world.
function MirrorHowlCoverage takes nothing returns nothing
    local integer k = 0
    local integer side
    local unit u
    loop
        exitwhen k >= 24
        set u = bFighters[k]
        if GetWidgetLife(u) > 0.405 and not IsUnitType(u,UNIT_TYPE_DEAD) then
            set side = GetPlayerId(GetOwningPlayer(u))
            set bAliveSamples[side] = bAliveSamples[side] + 1
            if GetUnitAbilityLevel(u,'BNht') > 0 then
                set bHowlSamples[side] = bHowlSamples[side] + 1
            endif
        endif
        set k = k + 1
    endloop
    set u = null
endfunction

function MirrorDevourStart takes nothing returns nothing
    local integer aid = GetSpellAbilityId()
    local integer i = LoadInteger(book,3,aid)
    local integer side = GetPlayerId(GetTriggerPlayer())
    local integer k = 0
    local integer covered = 0
    local real x
    local real y
    local real dx
    local real dy
    local unit u
    if finished[2] or MirrorLane(GetTriggerUnit()) != 2 or not HaveSavedInteger(book,3,aid) or zzAIC_AbilDevour[i] != 1 then
        return
    endif
    set x = GetSpellTargetX()
    set y = GetSpellTargetY()
    loop
        exitwhen k >= 24
        set u = bFighters[k]
        if IsUnitAlly(u,Player(side)) and GetWidgetLife(u) > 0.405 and not IsUnitType(u,UNIT_TYPE_DEAD) and GetUnitAbilityLevel(u,'BNht') > 0 then
            set dx = GetUnitX(u) - x
            set dy = GetUnitY(u) - y
            if dx*dx + dy*dy <= zzAIC_AbilArea[i]*zzAIC_AbilArea[i] then
                set covered = covered + 1
            endif
        endif
        set k = k + 1
    endloop
    set bDevourStarts[side] = bDevourStarts[side] + 1
    if covered > 0 then
        set bDevourWithHowl[side] = bDevourWithHowl[side] + 1
        set bHowledInCircle[side] = bHowledInCircle[side] + covered
    endif
    set u = null
endfunction

function MirrorPerf takes nothing returns nothing
    local integer i = 0
    local integer key
    local integer picks
    if not engaged or zzAIC_StatTime <= lastWindow then
        return
    endif
    set lastWindow = zzAIC_StatTime
    if lastWindow <= startTime then
        return
    endif
    if zzAIC_RateFilter > peakFilters then
        set peakFilters = zzAIC_RateFilter
    endif
    // Keep the latest 120 five-second windows; the peak covers the whole fight.
    set key = ModuloInteger(windowCount,120)
    set windows[key] = "t=" + R2S(lastWindow) + " window=" + R2S(zzAIC_StatWindow) + " filter/s=" + I2S(zzAIC_RateFilter) + " eval/s=" + I2S(zzAIC_RateEval) + " issued/s=" + I2S(zzAIC_RateCast) + " tracked=" + I2S(zzAIC_Seen) + " combat=" + I2S(zzAIC_SeenCombat)
    set windows[120+key] = "enum/s=" + I2S(zzAIC_RateEnum) + " scans/s=" + I2S(zzAIC_RateScan) + " no-target/s=" + I2S(zzAIC_RateNoTarget) + " states=" + I2S(zzAIC_StateCount) + " process/s=" + I2S(zzAIC_RateProcess) + " try/s=" + I2S(zzAIC_RateTry) + " miss/s=" + I2S(zzAIC_RateMiss)
    set windows[240+key] = "dispel/s=" + I2S(zzAIC_RateDispel) + " devour/s=" + I2S(zzAIC_RateDevour) + " last-tick=" + I2S(zzAIC_LastProcess)
    set windows[360+key] = ""
    // Enumerate only the skills in this match, once per profiling window.
    loop
        exitwhen i >= spellCount
        if HaveSavedInteger(book, 3, spellList[i]) then
            set picks = zzAIC_LastAoe[LoadInteger(book,3,spellList[i])]
            if picks > 0 then
                set windows[360+key] = windows[360+key] + " " + I2S(spellList[i]) + "=" + I2S(picks)
            endif
        endif
        set i = i + 1
    endloop
    set windowCount = windowCount + 1
endfunction

function MirrorTick takes nothing returns nothing
    if bEngaged and not finished[2] then
        call MirrorHowlCoverage()
    endif
    call MirrorPerf()
endfunction

function MirrorLine takes string line, boolean export returns nothing
    if export then
        call Preload(line)
    else
        call DisplayTextToPlayer(Player(0),0.,0.,line)
    endif
endfunction

function MirrorSkills takes boolean export returns nothing
    local integer lane = 1
    local integer i
    local integer aid
    local integer k
    local string label
    local string counts
    loop
        exitwhen lane > 2
        set i = 0
        loop
            exitwhen i >= spellCount
            set aid = spellList[i]
            if LoadBoolean(book,lane,aid) then
                set label = "arena=" + SubString("AB",lane-1,lane) + " " + GetObjectName(aid) + " #" + I2S(aid)
                call MirrorLine(label + " effect(user,cpu)=" + I2S(LoadInteger(book,10+2*lane,aid)) + "," + I2S(LoadInteger(book,11+2*lane,aid)),export)
                if HaveSavedReal(book,150+2*lane,aid) or HaveSavedReal(book,151+2*lane,aid) then
                    call MirrorLine("  nearby consecutive effects within 0.75s (user,cpu)=" + I2S(LoadInteger(book,170+2*lane,aid)) + "," + I2S(LoadInteger(book,171+2*lane,aid)),export)
                endif
                set counts = ""
                set k = 0
                loop
                    exitwhen k > 6
                    set counts = counts + " " + I2S(LoadInteger(zzAIC_MatchStats,8*lane+k,aid))
                    set k = k + 1
                endloop
                call MirrorLine("  mod: accepted rejected no-target-or-policy pending cooldown backoff mana =" + counts,export)
            endif
            set i = i + 1
        endloop
        set lane = lane + 1
    endloop
endfunction

function MirrorChat takes nothing returns nothing
    call MirrorSkills(false)
endfunction

function MirrorRosterReport takes nothing returns nothing
    local integer slot = 1
    local integer lane
    local integer side
    local integer k
    local integer casts
    local integer received
    local string targets
    local string label
    local string result
    local string name
    call Preload("Roster: original side 0=user/1=cpu; times use the match clock; #ability=count is SPELL_EFFECT, not hits.")
    loop
        exitwhen slot > 48
        set lane = (slot-1)/24
        set side = ModuloInteger((slot-1)/12,2)
        set name = rosterName[slot]
        if name == null or name == "" then
            set name = LoadStr(book,4,rosterType[slot])
        endif
        set label = SubString("AB",lane,lane+1) + " side=" + I2S(side) + " slot=" + I2S(ModuloInteger(slot-1,12)+1) + " " + name
        set result = " survived"
        if deathSeq[slot] > 0 then
            set result = " death=" + I2S(deathSeq[slot]) + " t=" + R2S(deathTime[slot]) + " mana=" + R2S(deathMana[slot])
        endif
        call Preload(label + result + " effects=" + I2S(effectCount[slot]))
        set result = "  first-effect-t=" + R2S(firstEffect[slot])
        set targets = ""
        set k = 0
        loop
            exitwhen k >= spellCount
            set casts = LoadInteger(book,200+slot,spellList[k])
            if casts > 0 then
                set result = result + " #" + I2S(spellList[k]) + "=" + I2S(casts)
            endif
            set received = LoadInteger(book,300+slot,spellList[k])
            if received > 0 then
                set targets = targets + " #" + I2S(spellList[k]) + "=" + I2S(received)
            endif
            set k = k + 1
        endloop
        if effectCount[slot] > 0 then
            call Preload(result)
        endif
        if targets != "" then
            call Preload("  primary-target at effect (listed unit-target spells only):" + targets)
        endif
        set slot = slot + 1
    endloop
endfunction

function MirrorReport takes nothing returns nothing
    local integer i = 0
    local real duration = TimerGetElapsed(zzAIC_Clock) - startTime
    call MirrorPerf()
    call PauseTimer(meter)
    call PreloadGenClear()
    call PreloadGenStart()
    call Preload("Round 13. CPU=INSANE human.ai. User Bloodfiend n603 has +1 armor, +2 attack and level-1 ANca cleave (30%, radius 200); user Voidwalker n606 +2 attack; user Fel Stalker nfel +3 attack. CPU Doom Guard has no added attack/armor/pulverize. Effects=SPELL_EFFECT; decision counters=user mod only. CPU rejects/skips unavailable.")
    call Preload(outcome[1])
    call Preload(outcome[2])
    loop
        exitwhen i >= survivorCount
        call Preload(survivors[i])
        set i = i + 1
    endloop
    set i = 0
    loop
        exitwhen i > 1
        call Preload("B target side=" + I2S(i) + " howled/live one-second unit samples=" + I2S(bHowlSamples[i]) + "/" + I2S(bAliveSamples[i]))
        call Preload("B caster side=" + I2S(i) + " devour starts / starts near howled allies / total howled allies in circles=" + I2S(bDevourStarts[i]) + "/" + I2S(bDevourWithHowl[i]) + "/" + I2S(bHowledInCircle[i]))
        set i = i + 1
    endloop
    call MirrorRosterReport()
    call MirrorSkills(true)
    if engaged and duration > 0. then
        call Preload("combat-seconds=" + R2S(duration) + " filter/s mean=" + R2S(I2R(zzAIC_StatFilter-startFilters)/duration) + " peak-window=" + I2S(peakFilters) + " windows=" + I2S(windowCount))
    endif
    set i = IMaxBJ(0,windowCount-120)
    loop
        exitwhen i >= windowCount
        call Preload(windows[ModuloInteger(i,120)])
        call Preload(windows[120+ModuloInteger(i,120)])
        call Preload(windows[240+ModuloInteger(i,120)])
        if windows[360+ModuloInteger(i,120)] != "" then
            call Preload("point-picker rawcode=calls:" + windows[360+ModuloInteger(i,120)])
        endif
        set i = i + 1
    endloop
    call Preload("Spell trace roster=1..48 as listed above; cast/effect/endcast; event mana/HP only. dropped=" + I2S(traceDropped))
    set i = 0
    loop
        exitwhen i >= traceCount
        call Preload(spellTrace[i])
        set i = i + 1
    endloop
    call Preload("END")
    call PreloadGenEnd(reportPath)
    call DisplayTimedTextToPlayer(Player(0),0.,0.,3600.,"测试结束，可退游戏。战报：" + reportPath)
endfunction

function MirrorCheck takes integer lane returns nothing
    local group g = CreateGroup()
    local group alive = CreateGroup()
    local integer users = 0
    local integer cpus = 0
    local unit u
    local string label = "arena=" + SubString("AB",lane-1,lane)
    local string side
    local string name
    call GroupEnumUnitsInRect(g,arena[lane],null)
    loop
        set u = FirstOfGroup(g)
        exitwhen u == null
        call GroupRemoveUnit(g,u)
        if GetWidgetLife(u) > 0.405 and not IsUnitType(u,UNIT_TYPE_DEAD) then
            if GetOwningPlayer(u) == Player(0) then
                set users = users + 1
                call GroupAddUnit(alive,u)
            elseif GetOwningPlayer(u) == Player(1) then
                set cpus = cpus + 1
                call GroupAddUnit(alive,u)
            endif
        endif
    endloop
    if users == 0 or cpus == 0 then
        set finished[lane] = true
        set side = "draw"
        if users > 0 then
            set side = "user"
        elseif cpus > 0 then
            set side = "cpu"
        endif
        set outcome[lane] = label + " winner=" + side + " user=" + I2S(users) + " cpu=" + I2S(cpus) + " t=" + R2S(TimerGetElapsed(zzAIC_Clock))
        loop
            set u = FirstOfGroup(alive)
            exitwhen u == null
            call GroupRemoveUnit(alive,u)
            set side = "user"
            if GetOwningPlayer(u) == Player(1) then
                set side = "cpu"
            endif
            set name = GetUnitName(u)
            if name == "" or name == null then
                set name = LoadStr(book,4,GetUnitTypeId(u))
            endif
            set survivors[survivorCount] = label + " " + side + " " + name + " type=" + I2S(GetUnitTypeId(u)) + " hp=" + R2S(GetWidgetLife(u)) + "/" + R2S(GetUnitState(u,UNIT_STATE_MAX_LIFE)) + " mana=" + R2S(GetUnitState(u,UNIT_STATE_MANA)) + "/" + R2S(GetUnitState(u,UNIT_STATE_MAX_MANA))
            set survivorCount = survivorCount + 1
            call RemoveSavedInteger(zzAIC_MatchStats,0,GetHandleId(u))
            call PauseUnit(u,true)
            call ShowUnit(u,false)
        endloop
    endif
    call DestroyGroup(alive)
    call DestroyGroup(g)
    set alive = null
    set g = null
endfunction

function MirrorSettle takes nothing returns nothing
    if not finished[1] then
        call MirrorCheck(1)
    endif
    if not finished[2] then
        call MirrorCheck(2)
    endif
    if finished[1] and finished[2] then
        call MirrorReport()
    endif
endfunction

function MirrorChanged takes nothing returns nothing
    local unit u = GetTriggerUnit()
    local integer lane = MirrorLane(u)
    local integer slot = LoadInteger(book,5,GetHandleId(u))
    if not finished[lane] then
        if GetTriggerEventId() == EVENT_PLAYER_UNIT_DEATH and slot > 0 then
            set deathsInLane[lane] = deathsInLane[lane] + 1
            set deathSeq[slot] = deathsInLane[lane]
            set deathTime[slot] = TimerGetElapsed(zzAIC_Clock)
            set deathMana[slot] = GetUnitState(u,UNIT_STATE_MANA)
            call RemoveSavedInteger(book,5,GetHandleId(u))
        endif
        call TimerStart(settle,0.,false,function MirrorSettle)
    endif
    set u = null
endfunction

function MirrorSpawn takes integer lane, integer slot, integer aid returns nothing
    local integer side = 0
    local integer index
    local real x = 1400. + 180. * I2R(slot/4)
    local real y = 2048. + 160. * (I2R(ModuloInteger(slot,4))-1.5)
    local unit u
    if lane == 2 then
        set y = y - 4096.
    endif
    loop
        exitwhen side > 1
        set u = CreateUnit(Player(side),aid,(2.*I2R(side)-1.)*x,y,180.*I2R(side))
        set index = (lane-1)*24 + side*12 + slot + 1
        set rosterName[index] = GetUnitName(u)
        set rosterType[index] = aid
        call SaveInteger(book,5,GetHandleId(u),index)
        call SaveInteger(zzAIC_MatchStats,0,GetHandleId(u),lane)
        if lane == 2 then
            set bFighters[side*12+slot] = u
        endif
        if side == 0 then
            call zzAIC_DoomBuff(u)
        endif
        set side = side + 1
    endloop
    set u = null
endfunction

function main takes nothing returns nothing
    local trigger change = CreateTrigger()
    local trigger castStart = CreateTrigger()
    local trigger spellEvent = CreateTrigger()
    local trigger spellEnd = CreateTrigger()
    local trigger attack = CreateTrigger()
    local trigger chat = CreateTrigger()
    local integer i = 0
    local gamecache cache
    local integer run
    call SetCameraBounds(-3584.,-3584.,3584.,3584.,-3584.,3584.,3584.,-3584.)
    call SetDayNightModels("Environment\\DNC\\DNCLordaeron\\DNCLordaeronTerrain\\DNCLordaeronTerrain.mdl","Environment\\DNC\\DNCLordaeron\\DNCLordaeronUnit\\DNCLordaeronUnit.mdl")
    call InitBlizzard()
    if zzAIC_Online or GetPlayerController(Player(0)) != MAP_CONTROL_USER or GetPlayerController(Player(1)) != MAP_CONTROL_COMPUTER or GetPlayerSlotState(Player(1)) != PLAYER_SLOT_STATE_PLAYING or GetAIDifficulty(Player(1)) != AI_DIFFICULTY_INSANE then
        call DisplayTimedTextToPlayer(Player(0),0.,0.,3600.,"本局未开始。请从单人自定义游戏大厅进入，玩家 2 选择电脑（疯狂）。")
        return
    endif
    if LoadInteger(zzAIC_TypeHT,0,-1) != 13 then
        call DisplayTimedTextToPlayer(Player(0),0.,0.,3600.,"请退出游戏并安装第 13 轮补丁，再重开本图。本场不计入。")
        return
    endif
    set book = InitHashtable()
    set zzAIC_MatchStats = InitHashtable()
    set settle = CreateTimer()
    set meter = CreateTimer()
    set arena[1] = Rect(-4096.,0.,4096.,4096.)
    set arena[2] = Rect(-4096.,-4096.,4096.,0.)
    call ReloadGameCachesFromDisk()
    set cache = InitGameCache("AICMirrorRound13.w3v")
    set run = GetStoredInteger(cache,"reports","sequence") + 1
    call StoreInteger(cache,"reports","sequence",run)
    if SaveGameCache(cache) then
        set reportPath = "AICMirror-R13-" + I2S(run) + ".pld"
    else
        set reportPath = "AICMirror-R13-fallback-" + I2S(GetRandomInt(1,2000000000)) + ".pld"
    endif
    call SetPlayerHandicap(Player(0),1.)
    call SetPlayerHandicap(Player(1),1.)
    call FogEnable(false)
    call FogMaskEnable(false)
    loop
        exitwhen i >= zzAIC_AbilCount
        call SaveInteger(book,3,zzAIC_AbilId[i],i)
        set i = i + 1
    endloop
    set i = 0
    //__MIRROR_ROSTER__
    loop
        exitwhen i >= 2
        call TriggerRegisterPlayerUnitEvent(change,Player(i),EVENT_PLAYER_UNIT_DEATH,null)
        call TriggerRegisterPlayerUnitEvent(change,Player(i),EVENT_PLAYER_UNIT_CHANGE_OWNER,null)
        call TriggerRegisterPlayerUnitEvent(castStart,Player(i),EVENT_PLAYER_UNIT_SPELL_CAST,null)
        call TriggerRegisterPlayerUnitEvent(spellEvent,Player(i),EVENT_PLAYER_UNIT_SPELL_EFFECT,null)
        call TriggerRegisterPlayerUnitEvent(spellEnd,Player(i),EVENT_PLAYER_UNIT_SPELL_ENDCAST,null)
        call TriggerRegisterPlayerUnitEvent(attack,Player(i),EVENT_PLAYER_UNIT_ATTACKED,null)
        set i = i + 1
    endloop
    call TriggerAddAction(change,function MirrorChanged)
    call TriggerAddAction(castStart,function MirrorDevourStart)
    call TriggerAddAction(castStart,function MirrorTraceCast)
    call TriggerAddAction(spellEnd,function MirrorTraceEnd)
    call TriggerAddAction(spellEvent,function MirrorEffect)
    call TriggerAddAction(attack,function MirrorBegin)
    call TriggerRegisterPlayerChatEvent(chat,Player(0),"!stat",true)
    call TriggerAddAction(chat,function MirrorChat)
    call TimerStart(meter,1.,true,function MirrorTick)
    call StartMeleeAI(Player(1),"human.ai")
    call SetCameraPosition(-1400.,2048.)
    call DisplayTimedTextToPlayer(Player(0),0.,0.,30.,"上方 A、下方 B。各选己方 12 个单位，分别 A 到同区敌阵后放手。两场结束自动导出战报。")
endfunction

function config takes nothing returns nothing
    call SetMapName("恶魔镜像 第10轮")
    call SetMapDescription("上 A 下 B，各 12 对 12。玩家 2 请选择电脑（疯狂）。")
    call SetPlayers(2)
    call SetTeams(2)
    call SetGamePlacement(MAP_PLACEMENT_USE_MAP_SETTINGS)
    call DefineStartLocation(0,-1400.,2048.)
    call DefineStartLocation(1,1400.,2048.)
    call SetPlayerStartLocation(Player(0),0)
    call SetPlayerStartLocation(Player(1),1)
    call ForcePlayerStartLocation(Player(0),0)
    call ForcePlayerStartLocation(Player(1),1)
    call SetPlayerTeam(Player(0),0)
    call SetPlayerTeam(Player(1),1)
    call SetPlayerController(Player(0),MAP_CONTROL_USER)
    // Leave the second lobby slot editable so the user can select Insane.
    call SetPlayerController(Player(1),MAP_CONTROL_USER)
    call SetPlayerRacePreference(Player(0),RACE_PREF_HUMAN)
    call SetPlayerRacePreference(Player(1),RACE_PREF_HUMAN)
    call SetPlayerRaceSelectable(Player(0),false)
    call SetPlayerRaceSelectable(Player(1),false)
endfunction
