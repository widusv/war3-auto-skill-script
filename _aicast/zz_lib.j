//===========================================================================
// zzAICast - combat ability automation for human controlled units (1.27)
// Handles: target/point/immediate abilities, cooldown bookkeeping,
//          player order recording and order restoration after casting.
//===========================================================================

function zzAIC_EnemyEligible takes unit t, player p, integer allowstruct, integer groundonly, integer skipimmune returns boolean
    if GetWidgetLife(t) < 0.405 then
        return false
    endif
    if IsUnitType(t, UNIT_TYPE_STRUCTURE) and (allowstruct == 0) then
        return false
    endif
    if not IsUnitEnemy(t, p) then
        return false
    endif
    if not IsUnitVisible(t, p) then
        return false
    endif
    if UnitIsSleeping(t) then
        return false
    endif
    if GetUnitAbilityLevel(t, 'BNwm') > 0 then
        return false
    endif
    if (groundonly == 1) and IsUnitType(t, UNIT_TYPE_FLYING) then
        return false
    endif
    if (skipimmune == 1) and IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) then
        return false
    endif
    return true
endfunction

function zzAIC_FilterEnemy takes nothing returns boolean
    local unit t = GetFilterUnit()
    set zzAIC_StatFilter = zzAIC_StatFilter + 1
    if GetWidgetLife(t) < 0.405 then
        return false
    endif
    if IsUnitType(t, UNIT_TYPE_STRUCTURE) and (zzAIC_EnumStruct == 0) then
        return false
    endif
    if not IsUnitEnemy(t, zzAIC_Player) then
        return false
    endif
    if not IsUnitVisible(t, zzAIC_Player) then
        return false
    endif
    if UnitIsSleeping(t) then
        return false
    endif
    if GetUnitAbilityLevel(t, 'BNwm') > 0 then
        return false
    endif
    if (zzAIC_EnumGround == 1) and IsUnitType(t, UNIT_TYPE_FLYING) then
        return false
    endif
    if (zzAIC_SkipImmune == 1) and IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) then
        return false
    endif
    return true
endfunction

function zzAIC_FilterAlly takes nothing returns boolean
    local unit t = GetFilterUnit()
    set zzAIC_StatFilter = zzAIC_StatFilter + 1
    if GetWidgetLife(t) < 0.405 then
        return false
    endif
    if IsUnitType(t, UNIT_TYPE_STRUCTURE) then
        return false
    endif
    if not IsUnitAlly(t, zzAIC_Player) then
        return false
    endif
    return true
endfunction

function zzAIC_HpPct takes unit u returns real
    local real mx = GetUnitState(u, UNIT_STATE_MAX_LIFE)
    if mx <= 0.0 then
        return 1.0
    endif
    return GetUnitState(u, UNIT_STATE_LIFE) / mx
endfunction

function zzAIC_Mod takes integer a, integer b returns integer
    return a - (a / b) * b
endfunction

// how many slots are occupied by a human right now
function zzAIC_CountUserPlayers takes nothing returns integer
    local integer i = 0
    local integer c = 0
    loop
        exitwhen i > 11
        if GetPlayerSlotState(Player(i)) == PLAYER_SLOT_STATE_PLAYING then
            if GetPlayerController(Player(i)) == MAP_CONTROL_USER then
                set c = c + 1
            endif
        endif
        set i = i + 1
    endloop
    return c
endfunction

// State owners include ordered units and reserved enemy targets.
// Keys 96/97 are next/previous links. Keep corpses for resurrection.
function zzAIC_TrackState takes unit u returns nothing
    local integer id = GetHandleId(u)
    local integer prev
    local integer next
    if LoadUnitHandle(zzAIC_HT, id, 99) == u then
        return
    endif
    // If an engine handle was reused, retain its list position only.
    if HaveSavedHandle(zzAIC_HT, id, 99) then
        set prev = LoadInteger(zzAIC_HT, id, 97)
        set next = LoadInteger(zzAIC_HT, id, 96)
        call FlushChildHashtable(zzAIC_HT, id)
        call SaveUnitHandle(zzAIC_HT, id, 99, u)
        call SaveInteger(zzAIC_HT, id, 97, prev)
        call SaveInteger(zzAIC_HT, id, 96, next)
        return
    endif
    call FlushChildHashtable(zzAIC_HT, id)
    call SaveUnitHandle(zzAIC_HT, id, 99, u)
    call SaveInteger(zzAIC_HT, id, 96, zzAIC_StateHead)
    if zzAIC_StateHead != 0 then
        call SaveInteger(zzAIC_HT, zzAIC_StateHead, 97, id)
    endif
    set zzAIC_StateHead = id
    set zzAIC_StateCount = zzAIC_StateCount + 1
endfunction

function zzAIC_CleanupState takes nothing returns nothing
    local integer budget = 16
    local integer id
    local integer prev
    local integer next
    local unit u
    local boolean discard
    loop
        exitwhen (budget <= 0) or (zzAIC_StateHead == 0)
        if zzAIC_StateCursor == 0 then
            set zzAIC_StateCursor = zzAIC_StateHead
        endif
        set id = zzAIC_StateCursor
        set u = LoadUnitHandle(zzAIC_HT, id, 99)
        set next = LoadInteger(zzAIC_HT, id, 96)
        set discard = GetUnitTypeId(u) == 0
        if discard then
            set prev = LoadInteger(zzAIC_HT, id, 97)
            if prev == 0 then
                set zzAIC_StateHead = next
            else
                call SaveInteger(zzAIC_HT, prev, 96, next)
            endif
            if next != 0 then
                call SaveInteger(zzAIC_HT, next, 97, prev)
            endif
            call FlushChildHashtable(zzAIC_HT, id)
            set zzAIC_StateCount = zzAIC_StateCount - 1
        endif
        set zzAIC_StateCursor = next
        set budget = budget - 1
        exitwhen next == 0
    endloop
    set u = null
endfunction

function zzAIC_Expired takes unit t, real now returns boolean
    local integer tid = GetHandleId(t)
    if HaveSavedReal(zzAIC_HT, tid, 200) then
        return LoadReal(zzAIC_HT, tid, 200) <= now
    endif
    return true
endfunction

function zzAIC_Reserve takes unit t, real now returns nothing
    call zzAIC_TrackState(t)
    call SaveReal(zzAIC_HT, GetHandleId(t), 200, now + zzAIC_RESERVE)
endfunction

function zzAIC_CountBuffsOn takes unit t returns integer
    local integer n = 0
    if GetUnitAbilityLevel(t, 'Binf') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bblo') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Binv') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bspl') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Blsh') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'BUfa') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bams') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bam2') > 0 then
        set n = n + 1
    endif
    return n
endfunction

function zzAIC_CountDebuffsOn takes unit t returns integer
    local integer n = 0
    if GetUnitAbilityLevel(t, 'Bslo') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bcrs') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bply') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bcri') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'BUsl') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'BOhx') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bena') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bprg') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bfae') > 0 then
        set n = n + 1
    endif
    if GetUnitAbilityLevel(t, 'Bcyc') > 0 then
        set n = n + 1
    endif
    return n
endfunction

function zzAIC_HasResistSkin takes unit t returns boolean
    if GetUnitAbilityLevel(t, 'Arsk') > 0 then
        return true
    endif
    if GetUnitAbilityLevel(t, 'ACrk') > 0 then
        return true
    endif
    if GetUnitAbilityLevel(t, 'ACsk') > 0 then
        return true
    endif
    return false
endfunction

function zzAIC_IsSpellImmune takes unit t returns boolean
    if IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) then
        return true
    endif
    if GetUnitAbilityLevel(t, 'Arsk') > 0 then
        return true
    endif
    if GetUnitAbilityLevel(t, 'ACrk') > 0 then
        return true
    endif
    if GetUnitAbilityLevel(t, 'ACsk') > 0 then
        return true
    endif
    return false
endfunction

// Read dispellable magic from the engine, including map-specific buff IDs.
function zzAIC_DevourValueRaw takes unit t, player p, integer recovery returns integer
    local boolean enemy = IsUnitEnemy(t, p)
    local integer gain
    local integer risk
    local integer value = 0
    if (GetWidgetLife(t) <= 0.405) or IsUnitType(t, UNIT_TYPE_DEAD) or IsUnitHidden(t) or IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) then
        return 0
    endif
    if enemy then
        if not IsUnitVisible(t, p) then
            return 0
        endif
        if IsUnitType(t, UNIT_TYPE_SUMMONED) and not zzAIC_IsSpellImmune(t) then
            set value = 16
        endif
    elseif not IsUnitAlly(t, p) then
        return 0
    endif
    set gain = UnitCountBuffsEx(t, enemy, not enemy, true, false, false, false, false)
    set risk = UnitCountBuffsEx(t, not enemy, enemy, true, false, false, false, false)
    if gain > 0 then
        set value = value + gain * 4 + recovery
        // Prefer freeing a disabled ally when removable negative magic is present.
        if not enemy and (GetUnitAbilityLevel(t, 'BUsl') > 0 or GetUnitAbilityLevel(t, 'BOhx') > 0 or GetUnitAbilityLevel(t, 'Bply') > 0 or GetUnitAbilityLevel(t, 'BNso') > 0 or GetUnitAbilityLevel(t, 'BNsi') > 0) then
            set value = value + 8
        elseif not enemy and GetUnitAbilityLevel(t, 'BNht') > 0 and (IsUnitType(t, UNIT_TYPE_MELEE_ATTACKER) or IsUnitType(t, UNIT_TYPE_RANGED_ATTACKER)) then
            // A single restored attack is worth less than a second dispellable target.
            set value = value + 2
        endif
    endif
    return value - 3 * risk
endfunction

// The same units are scored in several overlapping Devour circles. Cache their
// dispel value only for this one point-selection pass; no result survives it.
function zzAIC_DevourValue takes unit t, player p, integer recovery returns integer
    local integer id
    local integer value
    if zzAIC_DevourStamp <= 0 then
        return zzAIC_DevourValueRaw(t, p, recovery)
    endif
    set id = GetHandleId(t)
    if HaveSavedInteger(zzAIC_DevourCache, zzAIC_DevourStamp, id) then
        return LoadInteger(zzAIC_DevourCache, zzAIC_DevourStamp, id)
    endif
    set value = zzAIC_DevourValueRaw(t, p, recovery)
    call SaveInteger(zzAIC_DevourCache, zzAIC_DevourStamp, id, value)
    return value
endfunction

function zzAIC_PickDevourPoint takes unit caster, real rng, real area returns boolean
    local player p = GetOwningPlayer(caster)
    local group anchors = zzAIC_G2
    local group affected = zzAIC_G3
    local unit anchor
    local unit t
    local integer recovery = 0
    local integer best = 0
    local integer score
    local integer tried = 0
    local integer owner = GetPlayerId(p)
    local boolean recent = zzAIC_DevourUntil[owner] > TimerGetElapsed(zzAIC_Clock)
    local real dx
    local real dy
    local real overlap = RMinBJ(area, zzAIC_DevourRadius[owner]) * 0.5
    set zzAIC_DevourStamp = zzAIC_DevourStamp + 1
    if zzAIC_DevourStamp <= 0 then
        set zzAIC_DevourStamp = 1
    endif
    if zzAIC_HpPct(caster) < 0.85 then
        set recovery = 3
    endif
    if GetUnitState(caster, UNIT_STATE_MAX_MANA) - GetUnitState(caster, UNIT_STATE_MANA) >= 50.0 then
        set recovery = recovery + 2
    endif
    call GroupClear(anchors)
    set zzAIC_StatDevour = zzAIC_StatDevour + 1
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(anchors, GetUnitX(caster), GetUnitY(caster), rng, null)
    loop
        set anchor = FirstOfGroup(anchors)
        exitwhen anchor == null
        call GroupRemoveUnit(anchors, anchor)
        set dx = GetUnitX(anchor) - zzAIC_DevourX[owner]
        set dy = GetUnitY(anchor) - zzAIC_DevourY[owner]
        if ((not recent) or (dx * dx + dy * dy > overlap * overlap)) and zzAIC_DevourValue(anchor, p, recovery) > 0 then
            call GroupClear(affected)
            set zzAIC_StatDevour = zzAIC_StatDevour + 1
            set zzAIC_StatScan = zzAIC_StatScan + 1
            call GroupEnumUnitsInRange(affected, GetUnitX(anchor), GetUnitY(anchor), area, null)
            set score = 0
            loop
                set t = FirstOfGroup(affected)
                exitwhen t == null
                call GroupRemoveUnit(affected, t)
                set score = score + zzAIC_DevourValue(t, p, recovery)
            endloop
            if score > best then
                set best = score
                set zzAIC_TargetX = GetUnitX(anchor)
                set zzAIC_TargetY = GetUnitY(anchor)
            endif
            set tried = tried + 1
            exitwhen tried >= 6
        endif
    endloop
    call GroupClear(anchors)
    call FlushChildHashtable(zzAIC_DevourCache, zzAIC_DevourStamp)
    set anchor = null
    return best > 0
endfunction

function zzAIC_FilterRangedEnemy takes nothing returns boolean
    local unit t = GetFilterUnit()
    if GetWidgetLife(t) < 0.405 then
        return false
    endif
    if IsUnitType(t, UNIT_TYPE_STRUCTURE) then
        return false
    endif
    if not IsUnitEnemy(t, zzAIC_Player) then
        return false
    endif
    if not IsUnitVisible(t, zzAIC_Player) then
        return false
    endif
    if not IsUnitType(t, UNIT_TYPE_RANGED_ATTACKER) then
        return false
    endif
    if UnitIsSleeping(t) then
        return false
    endif
    if GetUnitAbilityLevel(t, 'BNwm') > 0 then
        return false
    endif
    return true
endfunction

function zzAIC_CountRangedEnemies takes player p, real x, real y, real r returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, zzAIC_FR)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        set n = n + 1
    endloop
    return n
endfunction

function zzAIC_ReissueRecord takes unit u, integer id returns nothing
    local integer rt = LoadInteger(zzAIC_HT, id, 1)
    local integer oid = LoadInteger(zzAIC_HT, id, 2)
    local widget w
    if (oid == 0) or ((oid != zzAIC_OID_ATTACK) and (oid != zzAIC_OID_ATTACKGROUND) and (oid != zzAIC_OID_MOVE) and (oid != zzAIC_OID_SMART) and (oid != zzAIC_OID_PATROL) and (oid != zzAIC_OID_HOLD)) then
        return
    endif
    if GetUnitCurrentOrder(u) == oid then
        return
    endif
    if rt == 1 then
        call IssuePointOrderById(u, oid, LoadReal(zzAIC_HT, id, 3), LoadReal(zzAIC_HT, id, 4))
    elseif rt == 2 then
        set w = LoadWidgetHandle(zzAIC_HT, id, 5)
        if w != null then
            if GetWidgetLife(w) > 0.405 then
                call IssueTargetOrderById(u, oid, w)
            endif
        endif
    elseif rt == 3 then
        call IssueImmediateOrderById(u, oid)
    endif
endfunction

function zzAIC_DefendUpdate takes unit u, integer id returns nothing
    local boolean has
    local integer state
    if GetUnitAbilityLevel(u, 'Adef') <= 0 then
        return
    endif
    set has = zzAIC_CountRangedEnemies(GetOwningPlayer(u), GetUnitX(u), GetUnitY(u), 600.0) > 0
    set state = LoadInteger(zzAIC_HT, id, 90)
    if has and (state == 0) then
        set zzAIC_SelfIssue = true
        call IssueImmediateOrder(u, "defend")
        call zzAIC_ReissueRecord(u, id)
        set zzAIC_SelfIssue = false
        call SaveInteger(zzAIC_HT, id, 90, 1)
    elseif (not has) and (state == 1) then
        set zzAIC_SelfIssue = true
        call IssueImmediateOrder(u, "undefend")
        call zzAIC_ReissueRecord(u, id)
        set zzAIC_SelfIssue = false
        call SaveInteger(zzAIC_HT, id, 90, 0)
    endif
endfunction

function zzAIC_PickInvisAlly takes unit caster, real rng, integer selfok returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real sc
    local boolean ok
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if ((t != caster) or (selfok == 1)) and (not UnitIsSleeping(t)) and (GetUnitAbilityLevel(t, 'BNwm') == 0) then
            if GetUnitAbilityLevel(t, 'Binv') <= 0 then
                set ok = false
                if IsUnitType(t, UNIT_TYPE_HERO) then
                    if zzAIC_HpPct(t) <= 0.25 then
                        set ok = true
                    endif
                else
                    if (GetUnitState(t, UNIT_STATE_MAX_LIFE) >= 600.0) and (zzAIC_HpPct(t) <= 0.35) then
                        set ok = true
                    endif
                endif
                if ok then
                    set sc = GetUnitState(t, UNIT_STATE_MAX_LIFE) * 0.1
                    if IsUnitType(t, UNIT_TYPE_HERO) then
                        set sc = sc + 500.0
                    endif
                    if sc > bestScore then
                        set bestScore = sc
                        set best = t
                    endif
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_PickCloudPoint takes unit caster, real rng returns boolean
    local group g = zzAIC_G2
    local unit t
    local real bx = 0.0
    local real by = 0.0
    local integer bn = -1
    local integer sc
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_EnumStruct = 1
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    set zzAIC_EnumStruct = 0
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if IsUnitType(t, UNIT_TYPE_STRUCTURE) then
            if not IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) then
                set sc = 0
                if GetUnitAbilityLevel(t, 'Aatk') > 0 then
                    set sc = 1000
                endif
                set sc = sc + R2I(GetUnitState(t, UNIT_STATE_MAX_LIFE) * 0.01)
                if sc > bn then
                    set bn = sc
                    set bx = GetUnitX(t)
                    set by = GetUnitY(t)
                endif
            endif
        endif
    endloop
    set zzAIC_TargetX = bx
    set zzAIC_TargetY = by
    return bn >= 0
endfunction

function zzAIC_PickShackleTarget takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real sc
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if IsUnitType(t, UNIT_TYPE_FLYING) then
            set sc = I2R(GetUnitLevel(t)) * 100.0
            set sc = sc + GetUnitState(t, UNIT_STATE_MAX_LIFE) * 0.1
            if sc > bestScore then
                set bestScore = sc
                set best = t
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_CountAlliesNoBuff takes player p, real x, real y, real r, integer b returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if GetUnitAbilityLevel(t, b) <= 0 then
            set n = n + 1
        endif
    endloop
    return n
endfunction

function zzAIC_CountWoundedAllies takes player p, real x, real y, real r, real pct returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if zzAIC_HpPct(t) < pct then
            set n = n + 1
        endif
    endloop
    return n
endfunction

function zzAIC_PickCorpse takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bd = 1000000.0
    local real dx
    local real dy
    local real d
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng, null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if GetWidgetLife(t) < 0.405 then
            if IsUnitAlly(t, zzAIC_Player) then
                if IsUnitType(t, UNIT_TYPE_DEAD) then
                    set dx = GetUnitX(t) - GetUnitX(caster)
                    set dy = GetUnitY(t) - GetUnitY(caster)
                    set d = dx * dx + dy * dy
                    if d < bd then
                        set bd = d
                        set best = t
                    endif
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_PickPurgeTarget takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local integer bn = 0
    local integer nb
    local integer nd
    local integer sc
    local real hp
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        set nb = zzAIC_CountBuffsOn(t)
        if (nb >= 2) and (zzAIC_HpPct(t) >= 0.20) then
            set sc = nb * 100 + GetUnitLevel(t)
            if sc > bn then
                set bn = sc
                set best = t
            endif
        endif
    endloop
    if best != null then
        return best
    endif
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if (t != caster) then
            set nb = zzAIC_CountBuffsOn(t)
            set nd = zzAIC_CountDebuffsOn(t)
            if nd > nb then
                if GetUnitAbilityLevel(t, 'Bprg') <= 0 then
                    set hp = zzAIC_HpPct(t)
                    if hp > 0.45 then
                        if IsUnitType(t, UNIT_TYPE_HERO) or (GetUnitLevel(t) >= 3) then
                            set sc = nd * 100 + GetUnitLevel(t)
                            if sc > bn then
                                set bn = sc
                                set best = t
                            endif
                        endif
                    endif
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_CountOwnUnits takes player p, real x, real y, real r returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if IsUnitAlly(t, p) then
            if GetWidgetLife(t) > 0.405 then
                set n = n + 1
            endif
        endif
    endloop
    return n
endfunction

function zzAIC_ScoreDispel takes player p, real x, real y, real r returns integer
    local group g = zzAIC_G3
    local unit t
    local integer sc = 0
    local integer nd
    set zzAIC_DispelRisk = 0
    set zzAIC_DispelSleeper = false
    call GroupClear(g)
    set zzAIC_StatDispel = zzAIC_StatDispel + 1
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if (GetWidgetLife(t) > 0.405) and not IsUnitType(t, UNIT_TYPE_DEAD) and not IsUnitHidden(t) and not IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) then
            if IsUnitEnemy(t, p) and IsUnitVisible(t, p) then
                if IsUnitType(t, UNIT_TYPE_SUMMONED) then
                    set sc = sc + 1000
                endif
                set sc = sc + 100 * UnitCountBuffsEx(t, true, false, true, false, false, false, false)
            elseif IsUnitAlly(t, p) and not IsUnitType(t, UNIT_TYPE_STRUCTURE) then
                if UnitCountBuffsEx(t, true, false, true, false, false, false, false) > 0 then
                    set zzAIC_DispelRisk = zzAIC_DispelRisk + 1
                else
                    set nd = UnitCountBuffsEx(t, false, true, true, false, false, false, false)
                    set sc = sc + nd * 100
                    if nd > 0 then
                        if GetUnitAbilityLevel(t, 'BUsl') > 0 then
                            set sc = sc + 100
                            if IsUnitVisible(t, p) then
                                set zzAIC_DispelSleeper = true
                                set zzAIC_TargetX = GetUnitX(t)
                                set zzAIC_TargetY = GetUnitY(t)
                            endif
                        elseif GetUnitAbilityLevel(t, 'Bcri') > 0 or GetUnitAbilityLevel(t, 'BNso') > 0 or GetUnitAbilityLevel(t, 'Bply') > 0 or GetUnitAbilityLevel(t, 'BOhx') > 0 then
                            set sc = sc + 100
                        endif
                    endif
                endif
            endif
        endif
    endloop
    return sc
endfunction

function zzAIC_PickDispelPoint takes unit caster, real rng, real area returns boolean
    local group g = zzAIC_G2
    local unit t
    local real bx = 0.0
    local real by = 0.0
    local integer bn = 0
    local integer sc
    local integer upper
    local real dx
    local real dy
    set zzAIC_Player = GetOwningPlayer(caster)
    // Non-negative scores summed over a superset; ignore its risk, which is point-specific.
    set upper = zzAIC_ScoreDispel(zzAIC_Player, GetUnitX(caster), GetUnitY(caster), rng + area + 128.0)
    // A lone removable Sleep accounts for the entire bound. Its center is optimal
    // if in cast range and the whole search region contains no protected ally.
    if upper == 200 and zzAIC_DispelSleeper and zzAIC_DispelRisk == 0 then
        set dx = zzAIC_TargetX - GetUnitX(caster)
        set dy = zzAIC_TargetY - GetUnitY(caster)
        if dx * dx + dy * dy <= rng * rng then
            return true
        endif
    endif
    if upper < 200 then
        set zzAIC_TargetX = 0.0
        set zzAIC_TargetY = 0.0
        return false
    endif
    call GroupClear(g)
    set zzAIC_StatDispel = zzAIC_StatDispel + 1
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng, null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if GetWidgetLife(t) > 0.405 and not IsUnitHidden(t) and not IsUnitType(t, UNIT_TYPE_DEAD) then
            if IsUnitVisible(t, zzAIC_Player) and (IsUnitEnemy(t, zzAIC_Player) or IsUnitAlly(t, zzAIC_Player)) then
                set sc = zzAIC_ScoreDispel(zzAIC_Player, GetUnitX(t), GetUnitY(t), area)
                if zzAIC_DispelRisk > 0 then
                    set sc = 0
                endif
                if sc > bn then
                    set bn = sc
                    set bx = GetUnitX(t)
                    set by = GetUnitY(t)
                    exitwhen bn >= upper
                endif
            endif
        endif
    endloop
    set zzAIC_TargetX = bx
    set zzAIC_TargetY = by
    return bn >= 200
endfunction

function zzAIC_CountEnemies takes player p, real x, real y, real r returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        set n = n + 1
    endloop
    return n
endfunction

// Cache identical queries only within one ProcessUnit call. Sleep keeps
// its original fresh query. Flags, owner and exact origin must all match.
function zzAIC_NearbyEnemies takes unit u, real r returns integer
    local integer i = 0
    local integer flags = zzAIC_EnumStruct + 2 * zzAIC_EnumGround + 4 * zzAIC_SkipImmune
    local player p = GetOwningPlayer(u)
    local real x = GetUnitX(u)
    local real y = GetUnitY(u)
    local integer n
    set zzAIC_Player = p
    loop
        exitwhen i >= zzAIC_NearCount
        if (zzAIC_NearRadius[i] == r) and (zzAIC_NearFlags[i] == flags) and (zzAIC_NearX[i] == x) and (zzAIC_NearY[i] == y) and (zzAIC_NearPlayer[i] == p) then
            return zzAIC_NearValue[i]
        endif
        set i = i + 1
    endloop
    set n = zzAIC_CountEnemies(p, x, y, r)
    if i < 16 then
        set zzAIC_NearRadius[i] = r
        set zzAIC_NearFlags[i] = flags
        set zzAIC_NearX[i] = x
        set zzAIC_NearY[i] = y
        set zzAIC_NearPlayer[i] = p
        set zzAIC_NearValue[i] = n
        set zzAIC_NearCount = i + 1
    endif
    return n
endfunction

function zzAIC_HasEnemyNear takes player p, real x, real y, real r returns boolean
    local group g = zzAIC_G3
    local unit t
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, zzAIC_FE)
    set t = FirstOfGroup(g)
    if t != null then
        return true
    endif
    return false
endfunction

function zzAIC_HasBuff takes unit t, integer b1, integer b2, integer b3 returns boolean
    if (b1 != 0) and (GetUnitAbilityLevel(t, b1) > 0) then
        return true
    endif
    if (b2 != 0) and (GetUnitAbilityLevel(t, b2) > 0) then
        return true
    endif
    if (b3 != 0) and (GetUnitAbilityLevel(t, b3) > 0) then
        return true
    endif
    return false
endfunction

function zzAIC_ShieldTargetEngaged takes player p, real x, real y returns boolean
    local group g = zzAIC_G3
    local unit t
    local integer allies = 0
    local boolean enemy = false
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, 180.0, null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if IsUnitAlly(t, p) then
            if GetWidgetLife(t) > 0.405 then
                set allies = allies + 1
                if allies > 1 then
                    call GroupClear(g)
                    return false
                endif
            endif
        elseif zzAIC_EnemyEligible(t, p, zzAIC_EnumStruct, zzAIC_EnumGround, zzAIC_SkipImmune) then
            set enemy = true
        endif
    endloop
    return allies <= 1 and enemy
endfunction

function zzAIC_PickShieldTarget takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local integer bn = 0
    local integer sc
    local real now = TimerGetElapsed(zzAIC_Clock)
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if (not IsUnitType(t, UNIT_TYPE_FLYING)) and (t != caster) and (not UnitIsSleeping(t)) and (GetUnitAbilityLevel(t, 'BNwm') == 0) and (GetUnitAbilityLevel(t, 'Blsh') == 0) and zzAIC_Expired(t, now) then
            if zzAIC_ShieldTargetEngaged(zzAIC_Player, GetUnitX(t), GetUnitY(t)) then
                set sc = 1000 + R2I(GetUnitState(t, UNIT_STATE_MAX_LIFE) * 0.01)
                if sc > bn then
                    set bn = sc
                    set best = t
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_BerserkUpdate takes unit u, integer id, real now returns nothing
    local real hp = GetWidgetLife(u)
    local real last = LoadReal(zzAIC_HT, id, 84)
    if GetUnitAbilityLevel(u, 'Absk') <= 0 then
        return
    endif
    if (last > 0.0) and (hp < last - 1.0) then
        call SaveReal(zzAIC_HT, id, 85, now)
    endif
    call SaveReal(zzAIC_HT, id, 84, hp)
    if GetUnitAbilityLevel(u, 'Bbsk') > 0 then
        return
    endif
    if (now - LoadReal(zzAIC_HT, id, 86)) < 5.0 then
        return
    endif
    if (now - LoadReal(zzAIC_HT, id, 85)) < 1.5 then
        return
    endif
    if not (zzAIC_NearbyEnemies(u, 900.0) > 0) then
        return
    endif
    set zzAIC_SelfIssue = true
    call IssueImmediateOrderById(u, 852100)
    call zzAIC_ReissueRecord(u, id)
    set zzAIC_SelfIssue = false
    call SaveReal(zzAIC_HT, id, 86, now)
endfunction

function zzAIC_EtherealUpdate takes unit u, integer id returns nothing
    local integer state
    local real pct
    if GetUnitAbilityLevel(u, 'Acpf') <= 0 then
        return
    endif
    set state = LoadInteger(zzAIC_HT, id, 91)
    set pct = zzAIC_HpPct(u)
    if state == 0 then
        if (pct <= 0.25) and (zzAIC_NearbyEnemies(u, 900.0) > 0) then
            set zzAIC_SelfIssue = true
            call IssueImmediateOrderById(u, 852494)
            call zzAIC_ReissueRecord(u, id)
            set zzAIC_SelfIssue = false
            call SaveInteger(zzAIC_HT, id, 91, 1)
        endif
    else
        if (pct >= 0.60) or not (zzAIC_NearbyEnemies(u, 900.0) > 0) then
            set zzAIC_SelfIssue = true
            call IssueImmediateOrderById(u, 852493)
            call zzAIC_ReissueRecord(u, id)
            set zzAIC_SelfIssue = false
            call SaveInteger(zzAIC_HT, id, 91, 0)
        endif
    endif
endfunction


// Death Coil has two opposite target masks. Evaluate both in one spatial query.
// Prefer a genuinely wounded undead ally, but keep attacking when healing adds little.
function zzAIC_PickCoil takes unit caster, integer i, real now returns unit
    local group g = zzAIC_G2
    local player p = GetOwningPlayer(caster)
    local unit t
    local unit patient = null
    local unit enemy = null
    local real lowest = 1.0
    local real best = -1000000.0
    local real pct
    local real sc
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), zzAIC_AbilRange[i], null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if (t != caster) and (GetWidgetLife(t) >= 0.405) and IsUnitVisible(t, p) and (not IsUnitType(t, UNIT_TYPE_STRUCTURE)) and (not IsUnitType(t, UNIT_TYPE_MECHANICAL)) and (not IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE)) and (not UnitIsSleeping(t)) and (GetUnitAbilityLevel(t, 'BNwm') == 0) then
            if (zzAIC_AbilId[i] != 'AUdc') or (not IsUnitType(t, UNIT_TYPE_ANCIENT)) then
                if IsUnitAlly(t, p) and IsUnitType(t, UNIT_TYPE_UNDEAD) then
                    if LoadReal(zzAIC_HT, GetHandleId(t), 201) <= now then
                        set pct = zzAIC_HpPct(t)
                        if (pct <= 0.55) and (pct < lowest) then
                            set lowest = pct
                            set patient = t
                        endif
                    endif
                elseif IsUnitEnemy(t, p) and (not IsUnitType(t, UNIT_TYPE_UNDEAD)) and zzAIC_Expired(t, now) then
                    set sc = -GetWidgetLife(t) * 0.25
                    if IsUnitType(t, UNIT_TYPE_HERO) then
                        set sc = sc + 400.0
                    endif
                    if GetUnitState(t, UNIT_STATE_MANA) > 0.0 then
                        set sc = sc + 60.0
                    endif
                    if sc > best then
                        set best = sc
                        set enemy = t
                    endif
                endif
            endif
        endif
    endloop
    if patient != null then
        return patient
    endif
    return enemy
endfunction

function zzAIC_ReserveHeal takes unit target, real now returns nothing
    call zzAIC_TrackState(target)
    call SaveReal(zzAIC_HT, GetHandleId(target), 201, now + 0.60)
endfunction

function zzAIC_PickEnemy takes unit caster, real rng, integer nohero, real burnCap, real minhp, integer minlevel, integer allowstruct, real exechp, integer execlvl, boolean summonOnly, integer primaryKey returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real sc
    local real life
    local real mana
    local real now = TimerGetElapsed(zzAIC_Clock)
    local boolean okv
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_EnumStruct = allowstruct
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    set zzAIC_EnumStruct = 0
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if (zzAIC_NoImmune == 0) or not zzAIC_IsSpellImmune(t) then
        if ((not summonOnly) or IsUnitType(t, UNIT_TYPE_SUMMONED)) and zzAIC_Expired(t, now) and ((primaryKey == 0) or LoadReal(zzAIC_HT, GetHandleId(t), primaryKey) <= now) then
            if (nohero == 0) or (not IsUnitType(t, UNIT_TYPE_HERO)) then
                set life = GetUnitState(t, UNIT_STATE_LIFE)
                set okv = false
                if IsUnitType(t, UNIT_TYPE_HERO) then
                    set okv = true
                else
                    if (minhp <= 0.0) or (life > minhp) then
                        set okv = true
                    endif
                    if (not okv) and (exechp > 0.0) then
                        if (life <= exechp) and ((execlvl <= 0) or (GetUnitLevel(t) >= execlvl)) then
                            set okv = true
                        endif
                    endif
                endif
                if okv then
                    if (minlevel <= 0) or IsUnitType(t, UNIT_TYPE_HERO) or (GetUnitLevel(t) >= minlevel) then
                        set mana = GetUnitState(t, UNIT_STATE_MANA)
                        if burnCap > 0.0 then
                            set mana = RMinBJ(mana, burnCap)
                        endif
                        if (burnCap == 0.0) or (mana >= zzAIC_BURN_MIN_MANA) or (life <= 0.70 * mana) then
                            set sc = 0.0 - life * 0.25
                            if IsUnitType(t, UNIT_TYPE_HERO) then
                                set sc = sc + 400.0
                            endif
                            if burnCap > 0.0 then
                                // A free Devour can recover mana. Keep the damage score and possible finishers.
                                if life <= mana or (GetUnitAbilityLevel(t, 'Advm') == 0 and GetUnitAbilityLevel(t, 'ACde') == 0) then
                                    set sc = sc + mana * 0.8
                                endif
                            elseif mana > 0.0 then
                                set sc = sc + 60.0
                            endif
                            if sc > bestScore then
                                set bestScore = sc
                                set best = t
                            endif
                        endif
                    endif
                endif
            endif
        endif
        endif
    endloop
    return best
endfunction

function zzAIC_PickStunTarget takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit hero = null
    local unit big = null
    local real bestHp = -1.0
    local real now = TimerGetElapsed(zzAIC_Clock)
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if zzAIC_Expired(t, now) then
            if IsUnitType(t, UNIT_TYPE_HERO) then
                if hero == null then
                    set hero = t
                endif
            else
                if GetUnitState(t, UNIT_STATE_MAX_LIFE) > bestHp then
                    set bestHp = GetUnitState(t, UNIT_STATE_MAX_LIFE)
                    set big = t
                endif
            endif
        endif
    endloop
    if hero != null then
        return hero
    endif
    return big
endfunction

function zzAIC_PickSilencePoint takes unit caster, real rng returns boolean
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1.0
    local real sc
    local real mm
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        set mm = GetUnitState(t, UNIT_STATE_MAX_MANA)
        if mm > 0.0 then
            if GetUnitState(t, UNIT_STATE_MANA) >= 30.0 then
                set sc = GetUnitState(t, UNIT_STATE_MANA) + I2R(GetUnitLevel(t)) * 20.0
                if IsUnitType(t, UNIT_TYPE_HERO) then
                    set sc = sc + 100000.0
                endif
                if sc > bestScore then
                    set bestScore = sc
                    set best = t
                endif
            endif
        endif
    endloop
    if best == null then
        return false
    endif
    set zzAIC_TargetX = GetUnitX(best)
    set zzAIC_TargetY = GetUnitY(best)
    return true
endfunction

function zzAIC_PickCharmTarget takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1.0
    local real sc
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if not IsUnitType(t, UNIT_TYPE_HERO) then
            if GetUnitLevel(t) >= 2 then
                if not zzAIC_HasResistSkin(t) then
                if zzAIC_HpPct(t) >= 0.35 then
                    set sc = GetUnitState(t, UNIT_STATE_LIFE) + I2R(GetUnitLevel(t)) * 100.0
                    if zzAIC_HpPct(t) >= 0.999 then
                        set sc = sc + 1000000000.0
                    endif
                    if sc > bestScore then
                        set bestScore = sc
                        set best = t
                    endif
                endif
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_PickNovaTarget takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit hero = null
    local unit big = null
    local real bestHp = -1.0
    local real sc
    local real now = TimerGetElapsed(zzAIC_Clock)
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if (not IsUnitType(t, UNIT_TYPE_MECHANICAL)) and zzAIC_Expired(t, now) then
            if IsUnitType(t, UNIT_TYPE_HERO) then
                if hero == null then
                    set hero = t
                endif
            else
                if GetUnitLevel(t) >= 2 then
                    set sc = I2R(GetUnitLevel(t)) * 1000000.0
                    if zzAIC_HpPct(t) < 0.999 then
                        set sc = sc + 500000.0
                    endif
                    set sc = sc - GetUnitState(t, UNIT_STATE_LIFE) * 0.01
                    if sc > bestHp then
                        set bestHp = sc
                        set big = t
                    endif
                endif
            endif
        endif
    endloop
    if hero != null then
        return hero
    endif
    return big
endfunction

function zzAIC_PickHeal takes unit caster, integer i returns unit
    local real rng = zzAIC_AbilRange[i]
    local integer selfok = zzAIC_AbilSelf[i]
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real pct
    local real sc
    local real now = TimerGetElapsed(zzAIC_Clock)
    local real missing
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if (not IsUnitType(t, UNIT_TYPE_MECHANICAL)) and (LoadReal(zzAIC_HT, GetHandleId(t), 201) <= now) and ((t != caster) or (selfok == 1)) and (not zzAIC_HasBuff(t, zzAIC_AbilBuff[i], zzAIC_AbilBuff2[i], zzAIC_AbilBuff3[i])) and ((zzAIC_AbilHoly[i] == 0) or ((not IsUnitType(t, UNIT_TYPE_UNDEAD)) and (not IsUnitType(t, UNIT_TYPE_ANCIENT)))) then
            set pct = zzAIC_HpPct(t)
            if pct < 0.90 then
                set missing = GetUnitState(t, UNIT_STATE_MAX_LIFE) - GetUnitState(t, UNIT_STATE_LIFE)
                set sc = (100.0 - pct * 100.0) * 1.5
                if missing > 600.0 then
                    set missing = 600.0
                endif
                set sc = sc + missing * 0.025
                if IsUnitType(t, UNIT_TYPE_HERO) then
                    set sc = sc + 25.0
                endif
                set sc = sc + I2R(GetUnitLevel(t)) * 2.0
                if sc > bestScore then
                    set bestScore = sc
                    set best = t
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_PickShellAlly takes unit caster, real rng, integer selfok returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local integer bestScore = -1
    local integer pos
    local integer deb
    local integer sc
    local boolean ok
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if ((t != caster) or (selfok == 1)) and (not UnitIsSleeping(t)) and (GetUnitAbilityLevel(t, 'BNwm') == 0) then
            set ok = true
            set pos = 0
            if GetUnitAbilityLevel(t, 'Bams') > 0 then
                set ok = false
            endif
            if GetUnitAbilityLevel(t, 'Bam2') > 0 then
                set ok = false
            endif
            if GetUnitAbilityLevel(t, 'Binf') > 0 then
                set pos = pos + 1
            endif
            if GetUnitAbilityLevel(t, 'Bblo') > 0 then
                set pos = pos + 1
            endif
            if GetUnitAbilityLevel(t, 'Binv') > 0 then
                set pos = pos + 1
            endif
            if GetUnitAbilityLevel(t, 'Bspl') > 0 then
                set pos = pos + 1
            endif
            if GetUnitAbilityLevel(t, 'Blsh') > 0 then
                set pos = pos + 1
            endif
            if GetUnitAbilityLevel(t, 'BUfa') > 0 then
                set pos = pos + 1
            endif
            set deb = 0
            if GetUnitAbilityLevel(t, 'Bslo') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'Bcrs') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'Bply') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'Bcri') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'BUsl') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'BOhx') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'Bena') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'Bprg') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'Bfae') > 0 then
                set deb = deb + 1
            endif
            if GetUnitAbilityLevel(t, 'Bcyc') > 0 then
                set deb = deb + 1
            endif
            if pos > 0 then
                set ok = false
            endif
            if deb < 2 then
                set ok = false
            endif
            if zzAIC_HpPct(t) < 0.10 then
                set ok = false
            endif
            if ok then
                set sc = deb * 100
                if IsUnitType(t, UNIT_TYPE_HERO) then
                    set sc = sc + 50
                endif
                if sc > bestScore then
                    set bestScore = sc
                    set best = t
                endif
            endif
        endif
    endloop
    return best
endfunction

// Key 87 stores attack intent. Keys 84-86 belong to Berserk health tracking.
// An attack event records intent, not damage. No world enumeration is needed.
function zzAIC_OnAttacked takes nothing returns nothing
    local unit u = GetTriggerUnit()
    if not zzAIC_Online and zzAIC_ThreatPlayer != null and IsUnitAlly(u, zzAIC_ThreatPlayer) and IsUnitEnemy(GetAttacker(), GetOwningPlayer(u)) and not IsUnitType(u, UNIT_TYPE_STRUCTURE) then
        call zzAIC_TrackState(u)
        call SaveReal(zzAIC_HT, GetHandleId(u), 87, TimerGetElapsed(zzAIC_Clock))
    endif
    set u = null
endfunction

function zzAIC_PickBuffAlly takes unit caster, real rng, integer buff1, integer buff2, integer buff3, integer selfok, boolean emergencyOnly returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real sc
    local boolean armor = buff1 == 'BUfa'
    local real now = TimerGetElapsed(zzAIC_Clock)
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if ((t != caster) or (selfok == 1)) and (not UnitIsSleeping(t)) and (GetUnitAbilityLevel(t, 'BNwm') == 0) then
            if not zzAIC_HasBuff(t, buff1, buff2, buff3) then
                if (armor and (not emergencyOnly or zzAIC_HpPct(t) < zzAIC_PANIC_HP) and not IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) and LoadReal(zzAIC_HT, GetHandleId(t), 202) <= now and HaveSavedReal(zzAIC_HT, GetHandleId(t), 87) and LoadReal(zzAIC_HT, GetHandleId(t), 87) > now - 4.0) or (not armor and zzAIC_HpPct(t) >= 0.30) then
                    set sc = 0.0
                    if IsUnitType(t, UNIT_TYPE_HERO) then
                        set sc = sc + 200.0
                    endif
                    set sc = sc + GetUnitState(t, UNIT_STATE_MAX_LIFE) * 0.01
                    set sc = sc + I2R(GetUnitLevel(t)) * 50.0
                    if armor then
                        set sc = sc + (1.0 - zzAIC_HpPct(t)) * 250.0
                        if IsUnitType(t, UNIT_TYPE_MELEE_ATTACKER) then
                            set sc = sc + 200.0
                        endif
                    endif
                    if sc > bestScore then
                        set bestScore = sc
                        set best = t
                    endif
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_PickDebuff takes unit caster, real rng, integer buff1, integer buff2, integer buff3, integer nohero, real minhp, integer minlevel, integer airpref returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real sc
    local real now = TimerGetElapsed(zzAIC_Clock)
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if zzAIC_Expired(t, now) then
            if (nohero == 0) or (not IsUnitType(t, UNIT_TYPE_HERO)) then
                if not zzAIC_HasBuff(t, buff1, buff2, buff3) then
                    if (minlevel <= 0) or IsUnitType(t, UNIT_TYPE_HERO) or (GetUnitLevel(t) >= minlevel) then
                        if (minhp <= 0.0) or IsUnitType(t, UNIT_TYPE_HERO) or (GetUnitState(t, UNIT_STATE_MAX_LIFE) >= minhp) then
                        if zzAIC_HpPct(t) >= 0.20 then
                            set sc = GetUnitState(t, UNIT_STATE_MAX_LIFE) * 0.01
                            if IsUnitType(t, UNIT_TYPE_HERO) then
                                set sc = sc + 300.0
                            endif
                            set sc = sc + I2R(GetUnitLevel(t)) * 50.0
                            if (airpref == 1) and IsUnitType(t, UNIT_TYPE_FLYING) then
                                set sc = sc + 500.0
                            endif
                                if sc > bestScore then
                                    set bestScore = sc
                                    set best = t
                                endif
                            endif
                        endif
                    endif
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_CountSleepers takes player p, real x, real y, real r returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if UnitIsSleeping(t) then
            set n = n + 1
        endif
        if GetUnitAbilityLevel(t, 'BNwm') > 0 then
            set n = n + 1
        endif
    endloop
    return n
endfunction

function zzAIC_CountVulnAllies takes player p, real x, real y, real r returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if not IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) then
            set n = n + 1
        endif
    endloop
    return n
endfunction

function zzAIC_CountTargets takes player p, real x, real y, real r, integer allowstruct returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_EnumStruct = allowstruct
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, zzAIC_FE)
    set zzAIC_EnumStruct = 0
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        set n = n + 1
    endloop
    return n
endfunction

function zzAIC_ImmolationUpdate takes unit u, integer id returns nothing
    local real radius = 220.0
    local group g = zzAIC_G3
    local unit t
    local boolean active
    local boolean wanted = false
    local string order = "unimmolation"
    if (GetUnitAbilityLevel(u, 'A62E') <= 0) and (GetUnitAbilityLevel(u, 'ACim') <= 0) then
        if GetUnitAbilityLevel(u, 'AEim') <= 0 then
            return
        endif
        set radius = 160.0
    endif
    set active = LoadInteger(zzAIC_HT, id, 92) == 1
    if GetUnitState(u, UNIT_STATE_MANA) >= 25.0 then
        set zzAIC_Player = GetOwningPlayer(u)
        set zzAIC_EnumGround = 1
        set zzAIC_SkipImmune = 1
        call GroupClear(g)
        set zzAIC_StatScan = zzAIC_StatScan + 1
        call GroupEnumUnitsInRange(g, GetUnitX(u), GetUnitY(u), radius, zzAIC_FE)
        set zzAIC_EnumGround = 0
        set zzAIC_SkipImmune = 0
        loop
            set t = FirstOfGroup(g)
            exitwhen t == null
            call GroupRemoveUnit(g, t)
            if not IsUnitType(t, UNIT_TYPE_MECHANICAL) then
                set wanted = true
                exitwhen true
            endif
        endloop
        call GroupClear(g)
    endif
    if wanted == active then
        return
    endif
    if wanted then
        set order = "immolation"
    endif
    set zzAIC_SelfIssue = true
    if IssueImmediateOrder(u, order) then
        if wanted then
            call SaveInteger(zzAIC_HT, id, 92, 1)
        else
            call SaveInteger(zzAIC_HT, id, 92, 0)
        endif
        call zzAIC_ReissueRecord(u, id)
    endif
    set zzAIC_SelfIssue = false
endfunction


function zzAIC_CountSummonType takes player p, real x, real y, real r, integer utype returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    if utype == 0 then
        return 0
    endif
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if GetWidgetLife(t) > 0.405 then
            if IsUnitAlly(t, p) then
                if GetUnitTypeId(t) == utype then
                    set n = n + 1
                endif
            endif
        endif
    endloop
    return n
endfunction

function zzAIC_CountAllies takes player p, real x, real y, real r returns integer
    local group g = zzAIC_G3
    local unit t
    local integer n = 0
    set zzAIC_Player = p
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        set n = n + 1
    endloop
    return n
endfunction

function zzAIC_CountAoe takes player p, real x, real y, real r, integer allowstruct returns nothing
    local group g = zzAIC_G3
    local unit t
    local boolean sleeping
    set zzAIC_Player = p
    set zzAIC_AoeEnemies = 0
    set zzAIC_AoeAllies = 0
    set zzAIC_AoeSleepers = 0
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, r, null)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        set zzAIC_StatFilter = zzAIC_StatFilter + 2
        set sleeping = UnitIsSleeping(t)
        if sleeping then
            set zzAIC_AoeSleepers = zzAIC_AoeSleepers + 1
        endif
        if GetUnitAbilityLevel(t, 'BNwm') > 0 then
            set zzAIC_AoeSleepers = zzAIC_AoeSleepers + 1
        endif
        if GetWidgetLife(t) >= 0.405 then
            if IsUnitEnemy(t, p) then
                if (not IsUnitType(t, UNIT_TYPE_STRUCTURE)) or (allowstruct == 1) then
                    if IsUnitVisible(t, p) then
                        if not sleeping then
                            if GetUnitAbilityLevel(t, 'BNwm') == 0 then
                                if (zzAIC_EnumGround == 0) or (not IsUnitType(t, UNIT_TYPE_FLYING)) then
                                    if (zzAIC_SkipImmune == 0) or (not IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE)) then
                                        set zzAIC_AoeEnemies = zzAIC_AoeEnemies + 1
                                    endif
                                endif
                            endif
                        endif
                    endif
                endif
            endif
            if IsUnitAlly(t, p) then
                if not IsUnitType(t, UNIT_TYPE_STRUCTURE) then
                    if not IsUnitType(t, UNIT_TYPE_MAGIC_IMMUNE) then
                        set zzAIC_AoeAllies = zzAIC_AoeAllies + 1
                    endif
                endif
            endif
        endif
    endloop
endfunction

function zzAIC_FindAoe takes unit caster, real rng, real area, integer minc, integer noff, real maxdist, integer allowstruct, integer stopAt returns boolean
    local group g = zzAIC_G2
    local unit t
    local real bx = 0.0
    local real by = 0.0
    local integer bn = 0
    local integer upper = -1
    local integer n
    local integer na
    local boolean aok
    local real dx
    local real dy
    local real dist
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_EnumStruct = allowstruct
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    set zzAIC_EnumStruct = 0
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        set dx = GetUnitX(t) - GetUnitX(caster)
        set dy = GetUnitY(t) - GetUnitY(caster)
        set dist = SquareRoot(dx * dx + dy * dy)
        if (maxdist <= 0.0) or (dist <= maxdist) then
            call zzAIC_CountAoe(zzAIC_Player, GetUnitX(t), GetUnitY(t), area, allowstruct)
            set n = zzAIC_AoeEnemies
            set na = zzAIC_AoeAllies
            set aok = (noff == 0) or ((noff == 1) and (n > na)) or ((noff == 2) and (na == 0))
            if aok and (zzAIC_AoeSleepers == 0) then
                if n > bn then
                    set bn = n
                    set bx = GetUnitX(t)
                    set by = GetUnitY(t)
                    exitwhen (stopAt > 0) and (bn >= stopAt)
                    // A point at distance <= maxdist cannot hit enemies outside this bound.
                    if (bn >= 8) and (maxdist > 0.0) then
                        if upper < 0 then
                            set upper = zzAIC_CountTargets(zzAIC_Player, GetUnitX(caster), GetUnitY(caster), maxdist + area + 64.0, allowstruct)
                        endif
                        exitwhen bn >= upper
                    endif
                endif
            endif
        endif
    endloop
    set zzAIC_TargetX = bx
    set zzAIC_TargetY = by
    return bn >= minc
endfunction

function zzAIC_AdviseSay takes string s returns nothing
    local real now = TimerGetElapsed(zzAIC_Clock)
    if now - zzAIC_AdviseTime < 0.55 then
        return
    endif
    set zzAIC_AdviseTime = now
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAC|r " + s)
endfunction

function zzAIC_AdviseUnit takes unit u, integer i, unit t returns nothing
    local string s = GetUnitName(u) + "  ->  " + GetObjectName(zzAIC_AbilId[i])
    if t != null then
        set s = s + "  @  " + GetUnitName(t)
    endif
    call zzAIC_AdviseSay(s)
endfunction

function zzAIC_AdviseGround takes unit u, integer i returns nothing
    call zzAIC_AdviseSay(GetUnitName(u) + "  ->  " + GetObjectName(zzAIC_AbilId[i]) + "  (ground)")
endfunction

function zzAIC_DoTarget takes unit u, integer i, unit t returns boolean
    local boolean ok
    if zzAIC_DryRun then
        call zzAIC_AdviseUnit(u, i, t)
        return true
    endif
    set zzAIC_SelfIssue = true
    set zzAIC_SelfTime = TimerGetElapsed(zzAIC_Clock)
    if zzAIC_AbilOid[i] != 0 then
        set ok = IssueTargetOrderById(u, zzAIC_AbilOid[i], t)
    else
        set ok = IssueTargetOrder(u, zzAIC_AbilOrder[i], t)
    endif
    set zzAIC_SelfIssue = false
    set zzAIC_NearCount = 0
    if ok then
        set zzAIC_SelfId = GetHandleId(u)
        set zzAIC_SelfOid = GetUnitCurrentOrder(u)
    endif
    return ok
endfunction

function zzAIC_DoPoint takes unit u, integer i, real x, real y returns boolean
    local boolean ok
    if zzAIC_DryRun then
        call zzAIC_AdviseGround(u, i)
        return true
    endif
    set zzAIC_SelfIssue = true
    set zzAIC_SelfTime = TimerGetElapsed(zzAIC_Clock)
    if zzAIC_AbilOid[i] != 0 then
        set ok = IssuePointOrderById(u, zzAIC_AbilOid[i], x, y)
    else
        set ok = IssuePointOrder(u, zzAIC_AbilOrder[i], x, y)
    endif
    set zzAIC_SelfIssue = false
    set zzAIC_NearCount = 0
    if ok then
        set zzAIC_SelfId = GetHandleId(u)
        set zzAIC_SelfOid = GetUnitCurrentOrder(u)
    endif
    return ok
endfunction

function zzAIC_DoImmediate takes unit u, integer i returns boolean
    local boolean ok
    if zzAIC_DryRun then
        call zzAIC_AdviseGround(u, i)
        return true
    endif
    set zzAIC_SelfIssue = true
    set zzAIC_SelfTime = TimerGetElapsed(zzAIC_Clock)
    if zzAIC_AbilOid[i] != 0 then
        set ok = IssueImmediateOrderById(u, zzAIC_AbilOid[i])
    else
        set ok = IssueImmediateOrder(u, zzAIC_AbilOrder[i])
    endif
    set zzAIC_SelfIssue = false
    set zzAIC_NearCount = 0
    if ok then
        set zzAIC_SelfId = GetHandleId(u)
        set zzAIC_SelfOid = GetUnitCurrentOrder(u)
    endif
    return ok
endfunction

// Share a short coverage window across this owner's howlers. Keyed by enemy,
// so moving into an old cast location never makes a fresh target wait.
function zzAIC_TryHowl takes unit u, integer i, real now returns integer
    local group g = zzAIC_G3
    local group fresh = zzAIC_G2
    local player p = GetOwningPlayer(u)
    local integer key = 220 + GetPlayerId(p)
    local integer needed = 2
    local boolean uncovered
    local integer allThreats = 0
    local integer threats = 0
    local integer result = 0
    local unit t
    local real x = GetUnitX(u)
    local real y = GetUnitY(u)
    local real dx
    local real dy
    if GetUnitState(u, UNIT_STATE_MANA) < 2 * zzAIC_AbilCost[i] and zzAIC_HpPct(u) >= zzAIC_PANIC_HP then
        set needed = 3
    endif
    set zzAIC_Player = p
    call GroupClear(g)
    call GroupClear(fresh)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, x, y, zzAIC_AbilArea[i], zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if not IsUnitType(t, UNIT_TYPE_DEAD) and not IsUnitHidden(t) then
            if IsUnitType(t, UNIT_TYPE_MELEE_ATTACKER) or IsUnitType(t, UNIT_TYPE_RANGED_ATTACKER) then
                set uncovered = GetUnitAbilityLevel(t, zzAIC_AbilBuff[i]) == 0 and LoadReal(zzAIC_HT, GetHandleId(t), key) <= now
                if uncovered then
                    call GroupAddUnit(fresh, t)
                endif
                set dx = GetUnitX(t) - x
                set dy = GetUnitY(t) - y
                if dx*dx + dy*dy <= 102400.0 or GetUnitCurrentOrder(t) == zzAIC_OID_ATTACK then
                    set allThreats = allThreats + 1
                    if uncovered then
                        set threats = threats + 1
                    endif
                endif
            endif
        endif
    endloop
    if threats >= needed and 2 * threats >= allThreats then
        if zzAIC_DoImmediate(u, i) then
            set result = 1
            if not zzAIC_DryRun then
                loop
                    set t = FirstOfGroup(fresh)
                    exitwhen t == null
                    call GroupRemoveUnit(fresh, t)
                    call zzAIC_TrackState(t)
                    call SaveReal(zzAIC_HT, GetHandleId(t), key, now + 0.75)
                endloop
            endif
        else
            set result = -1
        endif
    elseif allThreats >= needed then
        // A cleanse can remove coverage early. Recheck after a bounded short wait.
        call SaveReal(zzAIC_HT, GetHandleId(u), 3000 + i, now + 1.5)
    endif
    call GroupClear(fresh)
    return result
endfunction

function zzAIC_PickFrenzyAlly takes unit caster, real rng, integer buff1, integer buff2, integer buff3, integer selfok returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real sc
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FA)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if ((t != caster) or (selfok == 1)) and (not UnitIsSleeping(t)) and (GetUnitAbilityLevel(t, 'BNwm') == 0) then
            if not zzAIC_HasBuff(t, buff1, buff2, buff3) then
                if zzAIC_HpPct(t) >= 0.30 then
                    if IsUnitType(t, UNIT_TYPE_HERO) or (GetUnitState(t, UNIT_STATE_MAX_LIFE) >= 500.0) then
                        set sc = GetUnitState(t, UNIT_STATE_MAX_LIFE) * 0.1
                        set sc = sc + I2R(GetUnitLevel(t)) * 20.0
                        if IsUnitType(t, UNIT_TYPE_HERO) then
                            set sc = sc + 1000.0
                        endif
                        if sc > bestScore then
                            set bestScore = sc
                            set best = t
                        endif
                    endif
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_PickPossessTarget takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real sc
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if not IsUnitType(t, UNIT_TYPE_HERO) then
            if GetUnitLevel(t) >= 2 then
                if not zzAIC_HasResistSkin(t) then
                    if not zzAIC_IsSpellImmune(t) then
                        if zzAIC_HpPct(t) >= 0.35 then
                            set sc = GetUnitState(t, UNIT_STATE_LIFE) + I2R(GetUnitLevel(t)) * 100.0
                            if zzAIC_HpPct(t) >= 0.999 then
                                set sc = sc + 1000000000.0
                            endif
                            if sc > bestScore then
                                set bestScore = sc
                                set best = t
                            endif
                        endif
                    endif
                endif
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_PickUndead takes unit caster, real rng returns unit
    local group g = zzAIC_G2
    local unit t
    local unit best = null
    local real bestScore = -1000000.0
    local real sc
    set zzAIC_Player = GetOwningPlayer(caster)
    call GroupClear(g)
    set zzAIC_StatScan = zzAIC_StatScan + 1
    call GroupEnumUnitsInRange(g, GetUnitX(caster), GetUnitY(caster), rng + 64.0, zzAIC_FE)
    loop
        set t = FirstOfGroup(g)
        exitwhen t == null
        call GroupRemoveUnit(g, t)
        if IsUnitType(t, UNIT_TYPE_UNDEAD) and (not IsUnitType(t, UNIT_TYPE_MECHANICAL)) and (not IsUnitType(t, UNIT_TYPE_ANCIENT)) then
            set sc = GetUnitState(t, UNIT_STATE_MAX_LIFE) * 0.1 + I2R(GetUnitLevel(t)) * 20.0
            if sc > bestScore then
                set bestScore = sc
                set best = t
            endif
        endif
    endloop
    return best
endfunction

function zzAIC_TypeIndex takes unit u, real now returns integer
    local integer t = GetUnitTypeId(u)
    local integer n = 0
    local integer i = 0
    local real built = LoadReal(zzAIC_TypeHT, t, 0)
    if built > 0.0 then
        if now - built < 60.0 then
            return LoadInteger(zzAIC_TypeHT, t, 1)
        endif
    endif
    loop
        exitwhen i >= zzAIC_AbilCount
        if (zzAIC_AbilRole[i] != 10) and (GetUnitAbilityLevel(u, zzAIC_AbilId[i]) > 0) then
            set n = n + 1
            call SaveInteger(zzAIC_TypeHT, t, 10 + n, i)
        endif
        set i = i + 1
    endloop
    call SaveInteger(zzAIC_TypeHT, t, 1, n)
    call SaveReal(zzAIC_TypeHT, t, 0, now)
    return n
endfunction

// Preserve one higher-priority direct spell before spending on optional armor.
function zzAIC_OffenseReserve takes unit u, real now returns integer
    local integer n = zzAIC_TypeIndex(u, now)
    local integer k = 1
    local integer i
    local integer t = GetUnitTypeId(u)
    loop
        exitwhen k > n
        set i = LoadInteger(zzAIC_TypeHT, t, 10 + k)
        if zzAIC_AbilRole[i] == 0 and zzAIC_AbilValid[i] == 1 and zzAIC_AbilAncestral[i] == 0 and zzAIC_AbilShackle[i] == 0 and GetUnitAbilityLevel(u, zzAIC_AbilId[i]) > 0 then
            if not IsUnitType(u, UNIT_TYPE_HERO) or zzAIC_AbilCd[i] < zzAIC_HERO_ULT_CD then
                return zzAIC_AbilCost[i]
            endif
        endif
        set k = k + 1
    endloop
    return 0
endfunction

function zzAIC_DelayCast takes unit u, integer i, real now returns boolean
    local integer id = GetHandleId(u)
    local real t = LoadReal(zzAIC_HT, id, 1000 + i)
    if t == 0.0 then
        call SaveReal(zzAIC_HT, id, 1000 + i, now + 1.5)
        return true
    endif
    if now < t then
        return true
    endif
    call SaveReal(zzAIC_HT, id, 1000 + i, 0.0)
    return false
endfunction

function zzAIC_CastOne takes unit u, integer i, real now returns integer
    local unit tgt = null
    local integer role = zzAIC_AbilRole[i]
    local integer kind = zzAIC_AbilKind[i]
    local integer cnt
    local integer res = 0
    local real maxd
    local integer stopAt = 0
    local real r2
    local integer nff
    local boolean skip
    local integer mc
    local integer owner
    local integer primaryKey = 0
    local real burnCap = 0.0
    // Result 2 means pending confirmation, not an unsuccessful search.
    if LoadReal(zzAIC_HT, GetHandleId(u), 1000 + i) > now then
        return 2
    endif
    if zzAIC_AbilPhysical[i] == 1 then
        set zzAIC_SkipImmune = 0
    else
        set zzAIC_SkipImmune = 1
    endif
    if role == 0 then
        set zzAIC_NoImmune = zzAIC_AbilNoImmune[i]
        set zzAIC_EnumGround = zzAIC_AbilGroundOnly[i]
        if zzAIC_AbilOrder[i] == "deathcoil" then
            set tgt = zzAIC_PickCoil(u, i, now)
        elseif zzAIC_AbilOrder[i] == "frostnova" then
            set tgt = zzAIC_PickNovaTarget(u, zzAIC_AbilRange[i])
        elseif (zzAIC_AbilId[i] == 'ACtb') or (zzAIC_AbilOid[i] == 852252) then
            set tgt = zzAIC_PickStunTarget(u, zzAIC_AbilRange[i])
        elseif zzAIC_AbilShield[i] == 1 then
            set tgt = zzAIC_PickShieldTarget(u, zzAIC_AbilRange[i])
        elseif zzAIC_AbilAncestral[i] == 1 then
            if GetUnitState(u, UNIT_STATE_MANA) >= 300.0 then
                set tgt = zzAIC_PickCorpse(u, zzAIC_AbilRange[i])
            endif
        elseif zzAIC_AbilShackle[i] == 1 then
            set tgt = zzAIC_PickShackleTarget(u, zzAIC_AbilRange[i])
        else
            if zzAIC_AbilNeedMana[i] == 1 then
                set burnCap = zzAIC_BurnCap[3*i + IMinBJ(3, GetUnitAbilityLevel(u, zzAIC_AbilId[i])) - 1]
                set primaryKey = zzAIC_BURN_PRIMARY
            elseif zzAIC_AbilOrder[i] == "chainlightning" then
                set primaryKey = zzAIC_CHAIN_PRIMARY
            endif
            set tgt = zzAIC_PickEnemy(u, zzAIC_AbilRange[i], zzAIC_AbilNoHero[i], burnCap, zzAIC_AbilMinHp[i], zzAIC_AbilMinLevel[i], zzAIC_AbilStruct[i], zzAIC_AbilExecHp[i], zzAIC_AbilExecLevel[i], zzAIC_AbilOrder[i] == "controlmagic", primaryKey)
        endif
        if tgt != null then
            if ((zzAIC_AbilShackle[i] == 1) or (zzAIC_AbilAncestral[i] == 1)) and zzAIC_DelayCast(u, i, now) then
                set res = 2
            else
                if zzAIC_DoTarget(u, i, tgt) then
                    set res = 1
                    if (zzAIC_AbilOrder[i] == "deathcoil") and IsUnitAlly(tgt, GetOwningPlayer(u)) then
                        call zzAIC_ReserveHeal(tgt, now)
                    elseif primaryKey != 0 then
                        if not zzAIC_DryRun then
                            call zzAIC_TrackState(tgt)
                            call SaveReal(zzAIC_HT, GetHandleId(tgt), primaryKey, now + 0.60)
                        endif
                    else
                        call zzAIC_Reserve(tgt, now)
                    endif
                else
                    set res = -1
                endif
            endif
        endif
        set zzAIC_NoImmune = 0
        set zzAIC_EnumGround = 0
    elseif role == 1 then
        set zzAIC_EnumGround = zzAIC_AbilGroundOnly[i]
        if zzAIC_AbilOrder[i] == "silence" then
            set zzAIC_StatAoe[i] = zzAIC_StatAoe[i] + 1
            if zzAIC_PickSilencePoint(u, zzAIC_AbilRange[i]) then
                if zzAIC_DoPoint(u, i, zzAIC_TargetX, zzAIC_TargetY) then
                    set res = 1
                else
                    set res = -1
                endif
            endif
        elseif zzAIC_AbilDispel[i] == 1 then
            set zzAIC_StatAoe[i] = zzAIC_StatAoe[i] + 1
            if zzAIC_PickDispelPoint(u, zzAIC_AbilRange[i], zzAIC_AbilArea[i]) then
                if zzAIC_DoPoint(u, i, zzAIC_TargetX, zzAIC_TargetY) then
                    set res = 1
                else
                    set res = -1
                endif
            endif
        elseif zzAIC_AbilTrap[i] == 1 then
            if zzAIC_CountSummonType(GetOwningPlayer(u), GetUnitX(u), GetUnitY(u), 800.0, zzAIC_AbilSummon[i]) >= 1 then
                set zzAIC_SkipImmune = 0
                return 0
            endif
            set zzAIC_StatAoe[i] = zzAIC_StatAoe[i] + 1
            if zzAIC_FindAoe(u, zzAIC_AbilRange[i], zzAIC_AbilArea[i], 3, 0, zzAIC_AbilRange[i], 0, 0) then
                if zzAIC_DoPoint(u, i, zzAIC_TargetX, zzAIC_TargetY) then
                    set res = 1
                else
                    set res = -1
                endif
            endif
        elseif zzAIC_AbilCloud[i] == 1 then
            set zzAIC_StatAoe[i] = zzAIC_StatAoe[i] + 1
            if zzAIC_PickCloudPoint(u, zzAIC_AbilRange[i]) then
                if zzAIC_DoPoint(u, i, zzAIC_TargetX, zzAIC_TargetY) then
                    set res = 1
                else
                    set res = -1
                endif
            endif
        elseif zzAIC_AbilDevour[i] == 1 then
            set zzAIC_StatAoe[i] = zzAIC_StatAoe[i] + 1
            if zzAIC_PickDevourPoint(u, zzAIC_AbilRange[i], zzAIC_AbilArea[i]) then
                if zzAIC_DoPoint(u, i, zzAIC_TargetX, zzAIC_TargetY) then
                    if not zzAIC_DryRun then
                        set owner = GetPlayerId(GetOwningPlayer(u))
                        set zzAIC_DevourX[owner] = zzAIC_TargetX
                        set zzAIC_DevourY[owner] = zzAIC_TargetY
                        set zzAIC_DevourRadius[owner] = zzAIC_AbilArea[i]
                        set zzAIC_DevourUntil[owner] = now + 0.75
                    endif
                    set res = 1
                else
                    set res = -1
                endif
            endif
        else
        set maxd = zzAIC_AbilRange[i] * 0.5
        if maxd < 300.0 then
            set maxd = 300.0
        endif
        set nff = zzAIC_AbilNoFF[i]
        set skip = false
        if zzAIC_AbilId[i] == 'ACbc' then
            set maxd = zzAIC_AbilRange[i]
            set stopAt = 6
        elseif zzAIC_AbilOrder[i] == "flamestrike" then
            set maxd = zzAIC_AbilRange[i]
        elseif zzAIC_AbilOrder[i] == "rainoffire" then
            set maxd = zzAIC_AbilRange[i]
            if (now - LoadReal(zzAIC_HT, GetHandleId(u), 82)) < 0.6 then
                set skip = true
            elseif zzAIC_NearbyEnemies(u, 300.0) > 0 then
                set skip = true
            elseif zzAIC_NearbyEnemies(u, 900.0) == 0 then
                set nff = 0
            endif
        endif
        set mc = 2
        if zzAIC_AbilCost[i] >= 100 then
            set mc = 3
        endif
        // Repeated ground damage pays off better against denser groups.
        if (zzAIC_AbilOrder[i] == "blizzard") or (zzAIC_AbilOrder[i] == "monsoon") then
            if mc < 3 then
                set mc = 3
            endif
        endif
        if not skip then
            set zzAIC_StatAoe[i] = zzAIC_StatAoe[i] + 1
            if zzAIC_FindAoe(u, zzAIC_AbilRange[i], zzAIC_AbilArea[i], mc, nff, maxd, zzAIC_AbilStruct[i], stopAt) then
                if (zzAIC_AbilOrder[i] != "flamestrike") and (zzAIC_AbilOrder[i] != "breathoffire") and zzAIC_DelayCast(u, i, now) then
                    set res = 2
                else
                if zzAIC_DoPoint(u, i, zzAIC_TargetX, zzAIC_TargetY) then
                    set res = 1
                else
                    set res = -1
                endif
                endif
            endif
        endif
        endif
        set zzAIC_EnumGround = 0
    elseif role == 2 then
        set tgt = zzAIC_PickHeal(u, i)
        if (tgt == null) and (zzAIC_AbilHoly[i] == 1) then
            set tgt = zzAIC_PickUndead(u, zzAIC_AbilRange[i])
        endif
        if tgt != null then
            if zzAIC_DoTarget(u, i, tgt) then
                set res = 1
                if IsUnitAlly(tgt, GetOwningPlayer(u)) then
                    call zzAIC_ReserveHeal(tgt, now)
                endif
            else
                set res = -1
            endif
        endif
    elseif role == 3 then
        if zzAIC_NearbyEnemies(u, 800.0) >= 1 then
            if zzAIC_AbilShield[i] == 1 then
                set tgt = zzAIC_PickShieldTarget(u, zzAIC_AbilRange[i])
            elseif zzAIC_AbilShell[i] == 1 then
                set tgt = zzAIC_PickShellAlly(u, zzAIC_AbilRange[i], zzAIC_AbilSelf[i])
            elseif zzAIC_AbilInvis[i] == 1 then
                set tgt = zzAIC_PickInvisAlly(u, zzAIC_AbilRange[i], zzAIC_AbilSelf[i])
            elseif zzAIC_AbilOrder[i] == "unholyfrenzy" then
                set tgt = zzAIC_PickFrenzyAlly(u, zzAIC_AbilRange[i], zzAIC_AbilBuff[i], zzAIC_AbilBuff2[i], zzAIC_AbilBuff3[i], zzAIC_AbilSelf[i])
            else
                set skip = false
                if zzAIC_AbilOrder[i] == "frostarmor" then
                    set skip = GetUnitState(u, UNIT_STATE_MANA) - I2R(zzAIC_AbilCost[i]) < I2R(zzAIC_OffenseReserve(u, now))
                endif
                set tgt = zzAIC_PickBuffAlly(u, zzAIC_AbilRange[i], zzAIC_AbilBuff[i], zzAIC_AbilBuff2[i], zzAIC_AbilBuff3[i], zzAIC_AbilSelf[i], skip)
            endif
            if tgt != null then
                if zzAIC_DoTarget(u, i, tgt) then
                    set res = 1
                    if zzAIC_AbilShield[i] == 1 then
                        call zzAIC_Reserve(tgt, now)
                    elseif zzAIC_AbilOrder[i] == "frostarmor" then
                        call zzAIC_TrackState(tgt)
                        call SaveReal(zzAIC_HT, GetHandleId(tgt), 202, now + 0.75)
                    endif
                else
                    set res = -1
                endif
            endif
        endif
    elseif role == 4 then
        if zzAIC_AbilPurge[i] == 1 then
            set tgt = zzAIC_PickPurgeTarget(u, zzAIC_AbilRange[i])
            if tgt != null then
                if zzAIC_DoTarget(u, i, tgt) then
                    set res = 1
                    call zzAIC_Reserve(tgt, now)
                else
                    set res = -1
                endif
            endif
        else
        set tgt = null
        if (zzAIC_AbilOrder[i] != "sleep") or (zzAIC_CountEnemies(GetOwningPlayer(u), GetUnitX(u), GetUnitY(u), 900.0) >= 2) then
            set tgt = zzAIC_PickDebuff(u, zzAIC_AbilRange[i], zzAIC_AbilBuff[i], zzAIC_AbilBuff2[i], zzAIC_AbilBuff3[i], zzAIC_AbilNoHero[i], zzAIC_AbilMinHp[i], zzAIC_AbilMinLevel[i], zzAIC_AbilAir[i])
        endif
        if tgt != null then
            if zzAIC_DoTarget(u, i, tgt) then
                set res = 1
                call zzAIC_Reserve(tgt, now)
            else
                set res = -1
            endif
        endif
            endif
    elseif role == 5 then
        set r2 = zzAIC_AbilArea[i]
        if r2 < 50.0 then
            set r2 = 50.0
        endif
        set zzAIC_EnumGround = zzAIC_AbilGroundOnly[i]
        if zzAIC_AbilOrder[i] == "stomp" then
            set zzAIC_EnumGround = 1
        endif
        set cnt = zzAIC_NearbyEnemies(u, r2)
        set zzAIC_EnumGround = 0
        if cnt >= zzAIC_MELEE_AOE_MIN then
            if zzAIC_DoImmediate(u, i) then
                set res = 1
            else
                set res = -1
            endif
        endif
    elseif role == 7 then
        if zzAIC_AbilOrder[i] == "charm" then
            set tgt = zzAIC_PickCharmTarget(u, zzAIC_AbilRange[i])
            if tgt != null then
                if zzAIC_DoTarget(u, i, tgt) then
                    set res = 1
                    call zzAIC_Reserve(tgt, now)
                else
                    set res = -1
                endif
            endif
        endif
    elseif role == 8 then
        set res = zzAIC_TryHowl(u, i, now)
    elseif role == 9 then
        if zzAIC_CountAlliesNoBuff(GetOwningPlayer(u), GetUnitX(u), GetUnitY(u), zzAIC_AbilArea[i], zzAIC_AbilBuff[i]) >= 2 then
            if zzAIC_DoImmediate(u, i) then
                set res = 1
            else
                set res = -1
            endif
        endif
    elseif role == 6 then
        set skip = false
        if zzAIC_AbilOrder[i] == "immolation" then
            set skip = true
        elseif zzAIC_AbilOrder[i] == "windwalk" then
            if zzAIC_HpPct(u) > 0.35 then
                set skip = true
            endif
            if not (zzAIC_NearbyEnemies(u, 600.0) > 0) then
                set skip = true
            endif
        elseif zzAIC_AbilOrder[i] == "divineshield" then
            if zzAIC_HpPct(u) > 0.50 then
                set skip = true
            endif
            if not (zzAIC_NearbyEnemies(u, 600.0) > 0) then
                set skip = true
            endif
        endif
        if (zzAIC_AbilOrder[i] == "healingward") or (zzAIC_AbilWard[i] == 1) then
            if zzAIC_NearbyEnemies(u, 900.0) < 1 then
                set skip = true
            endif
            if zzAIC_CountWoundedAllies(GetOwningPlayer(u), GetUnitX(u), GetUnitY(u), 700.0, 0.5) < 1 then
                set skip = true
            endif
        endif
        if (zzAIC_AbilOrder[i] == "healingward") or (zzAIC_AbilOrder[i] == "ward") or (zzAIC_AbilWard[i] == 1) then
            if zzAIC_CountSummonType(GetOwningPlayer(u), GetUnitX(u), GetUnitY(u), 800.0, zzAIC_AbilSummon[i]) >= 1 then
                set skip = true
            endif
        endif
        // any summoning ability: cap the same unit type on the field
        if (zzAIC_AbilSummon[i] != 0) and (zzAIC_AbilWard[i] == 0) then
            if zzAIC_CountSummonType(GetOwningPlayer(u), GetUnitX(u), GetUnitY(u), 900.0, zzAIC_AbilSummon[i]) >= zzAIC_SUMMON_CAP then
                set skip = true
            endif
        endif
        if not skip then
        if kind == 2 then
            if zzAIC_DoImmediate(u, i) then
                set res = 1
            else
                set res = -1
            endif
        else
            if zzAIC_DoPoint(u, i, GetUnitX(u), GetUnitY(u)) then
                set res = 1
            else
                set res = -1
            endif
        endif
        endif
    endif
    set zzAIC_SkipImmune = 0
    return res
endfunction

// Match-only counters by arena, decision outcome and ability rawcode.
// 0 accepted, 1 rejected, 2 no target/policy, 3 pending, 4 cooldown,
// 5 retry backoff, 6 mana. Spell effects are independently observed by the map.
function zzAIC_MatchDecision takes integer id, integer i, integer reason returns nothing
    local integer lane = LoadInteger(zzAIC_MatchStats, 0, id)
    local integer key = 8 * lane + reason
    local integer abil = zzAIC_AbilId[i]
    if lane > 0 then
        call SaveInteger(zzAIC_MatchStats, key, abil, LoadInteger(zzAIC_MatchStats, key, abil) + 1)
    endif
endfunction

function zzAIC_CastSuccess takes unit u, integer id, integer i, real now returns nothing
    if zzAIC_MatchStats != null then
        call zzAIC_MatchDecision(id, i, 0)
    endif
    set zzAIC_StatCast = zzAIC_StatCast + 1
    if (zzAIC_AbilId[i] == 'Advm') or (zzAIC_AbilId[i] == 'ACde') then
        call RemoveSavedReal(zzAIC_HT, id, 4000 + i)
    endif
    if zzAIC_AbilRole[i] == 5 then
        call SaveReal(zzAIC_HT, id, 83, now)
    endif
    call SaveReal(zzAIC_HT, id, 2000 + i, now + zzAIC_AbilCd[i])
    call SaveReal(zzAIC_HT, id, 20, now)
    call SaveInteger(zzAIC_HT, id, 88, zzAIC_AbilId[i])
    call RemoveSavedReal(zzAIC_HT, id, 89)
    call SaveInteger(zzAIC_HT, id, 10, 1)
    call SaveInteger(zzAIC_HT, id, 11, LoadInteger(zzAIC_HT, id, 0))
    call SaveInteger(zzAIC_HT, id, 12, GetUnitCurrentOrder(u))
endfunction

function zzAIC_Ready takes unit u, integer id, integer i, integer mana, real now returns boolean
    if (zzAIC_AbilValid[i] != 1) or (zzAIC_AbilRole[i] == 10) then
        return false
    endif
    if GetUnitAbilityLevel(u, zzAIC_AbilId[i]) <= 0 then
        return false
    endif
    if IsUnitType(u, UNIT_TYPE_HERO) and (zzAIC_AbilCd[i] >= zzAIC_HERO_ULT_CD) then
        return false
    endif
    if LoadReal(zzAIC_HT, id, 2000 + i) > now then
        if zzAIC_MatchStats != null then
            call zzAIC_MatchDecision(id, i, 4)
        endif
        return false
    endif
    if LoadReal(zzAIC_HT, id, 3000 + i) > now then
        if zzAIC_MatchStats != null then
            call zzAIC_MatchDecision(id, i, 5)
        endif
        return false
    endif
    if mana < zzAIC_AbilCost[i] then
        if zzAIC_MatchStats != null then
            call zzAIC_MatchDecision(id, i, 6)
        endif
        return false
    endif
    return true
endfunction

function zzAIC_NoTarget takes integer id, integer i, real now returns nothing
    local real wait = 1.5
    if zzAIC_MatchStats != null then
        call zzAIC_MatchDecision(id, i, 2)
    endif
    set zzAIC_StatMiss = zzAIC_StatMiss + 1
    if zzAIC_AbilOrder[i] == "sleep" then
        return
    endif
    if (zzAIC_AbilRole[i] == 2) or (zzAIC_AbilOrder[i] == "divineshield") or (zzAIC_AbilOrder[i] == "windwalk") then
        set wait = 0.5
    endif
    if zzAIC_AbilRole[i] != 8 or LoadReal(zzAIC_HT, id, 3000 + i) < now + wait then
        call SaveReal(zzAIC_HT, id, 3000 + i, now + wait)
    endif
    call RemoveSavedReal(zzAIC_HT, id, 1000 + i)
    set zzAIC_StatNoTarget = zzAIC_StatNoTarget + 1
endfunction

function zzAIC_TryPossess takes unit u, integer id, real now returns boolean
    local integer i = 0
    local integer pi
    local unit tgt
    local integer mana = R2I(GetUnitState(u, UNIT_STATE_MANA))
    local real mx = GetUnitState(u, UNIT_STATE_MAX_LIFE)
    local real pen
    if mx <= 0.0 then
        return false
    endif
    if (GetUnitState(u, UNIT_STATE_LIFE) / mx) >= 0.35 then
        return false
    endif
    // Only pre-indexed possession entries; share cooldown and retry gates.
    loop
        exitwhen i >= zzAIC_PossessCount
        set pi = zzAIC_PossessIdx[i]
        if zzAIC_Ready(u, id, pi, mana, now) then
            set tgt = zzAIC_PickPossessTarget(u, zzAIC_AbilRange[pi])
            if tgt == null then
                call zzAIC_NoTarget(id, pi, now)
            elseif zzAIC_DoTarget(u, pi, tgt) then
                call zzAIC_CastSuccess(u, id, pi, now)
                return true
            else
                if zzAIC_MatchStats != null then
                    call zzAIC_MatchDecision(id, pi, 1)
                endif
                set pen = zzAIC_AbilCd[pi] * 0.50
                if pen < 2.0 then
                    set pen = 2.0
                endif
                if pen > 30.0 then
                    set pen = 30.0
                endif
                call SaveReal(zzAIC_HT, id, 2000 + pi, now + pen)
            endif
        endif
        set i = i + 1
    endloop
    return false
endfunction

function zzAIC_CastRejected takes integer id, integer i, real now returns nothing
    local real pen = RMinBJ(30.0, RMaxBJ(2.0, zzAIC_AbilCd[i] * 0.50))
    if zzAIC_MatchStats != null then
        call zzAIC_MatchDecision(id, i, 1)
    endif
    if (zzAIC_AbilId[i] == 'Advm') or (zzAIC_AbilId[i] == 'ACde') then
        // Allow one early retry. Persistent rejection keeps the ordinary penalty until acceptance.
        if not HaveSavedReal(zzAIC_HT, id, 4000 + i) then
            call SaveReal(zzAIC_HT, id, 4000 + i, 1.0)
            set pen = 1.5
        endif
        call SaveReal(zzAIC_HT, id, 3000 + i, now + pen)
    else
        call SaveReal(zzAIC_HT, id, 2000 + i, now + pen)
    endif
endfunction

function zzAIC_TryCast takes unit u, integer id, real now returns boolean
    local integer t = GetUnitTypeId(u)
    local integer n
    local integer k = 1
    local integer i
    local integer best = -1
    local integer bestCost = 1000000
    local integer mana = R2I(GetUnitState(u, UNIT_STATE_MANA))
    local real mx = GetUnitState(u, UNIT_STATE_MAX_MANA)
    local real pct = 1.0
    local integer res
    local integer en
    set zzAIC_StatTry = zzAIC_StatTry + 1
    if zzAIC_Online and (zzAIC_DryRun == false) then
        return false
    endif
    if mx > 0.0 then
        set pct = I2R(mana) / mx
    endif
    // Build the type index before scanning for enemies. Units without a
    // supported ability are common in large battles and need no range scan.
    set n = zzAIC_TypeIndex(u, now)
    if n < 1 then
        return false
    endif
    if (now - LoadReal(zzAIC_HT, id, 502)) > 2.00 then
        set en = zzAIC_NearbyEnemies(u, 900.0)
        call SaveReal(zzAIC_HT, id, 502, now)
        call SaveInteger(zzAIC_HT, id, 503, en)
    else
        set en = LoadInteger(zzAIC_HT, id, 503)
    endif
    if en < 1 then
        return false
    endif
    if zzAIC_TryPossess(u, id, now) then
        return true
    endif
    if (pct < zzAIC_CHEAP_BELOW) and (zzAIC_HpPct(u) >= zzAIC_PANIC_HP) then
        loop
            exitwhen k > n
            set i = LoadInteger(zzAIC_TypeHT, t, 10 + k)
            if zzAIC_Ready(u, id, i, mana, now) then
                if zzAIC_AbilCost[i] < bestCost then
                    set bestCost = zzAIC_AbilCost[i]
                    set best = i
                endif
            endif
            set k = k + 1
        endloop
        if best >= 0 then
            set res = zzAIC_CastOne(u, best, now)
            if (res == 2) and (zzAIC_MatchStats != null) then
                call zzAIC_MatchDecision(id, best, 3)
            endif
            call SaveInteger(zzAIC_HT, id, 60, best)
            call SaveInteger(zzAIC_HT, id, 61, res)
            if res == 1 then
                call zzAIC_CastSuccess(u, id, best, now)
                return true
            endif
            if res == 0 then
                call zzAIC_NoTarget(id, best, now)
            endif
            if res < 0 then
                call zzAIC_CastRejected(id, best, now)
            endif
        endif
        // An unusable cheap skill must not hide another affordable action.
    endif
    set k = 1
    loop
        exitwhen k > n
        set i = LoadInteger(zzAIC_TypeHT, t, 10 + k)
        if i != best and zzAIC_Ready(u, id, i, mana, now) then
            set res = zzAIC_CastOne(u, i, now)
            if (res == 2) and (zzAIC_MatchStats != null) then
                call zzAIC_MatchDecision(id, i, 3)
            endif
            call SaveInteger(zzAIC_HT, id, 60, i)
            call SaveInteger(zzAIC_HT, id, 61, res)
            if res == 1 then
                call zzAIC_CastSuccess(u, id, i, now)
                return true
            endif
            if res == 0 then
                call zzAIC_NoTarget(id, i, now)
            endif
            if res < 0 then
                call zzAIC_CastRejected(id, i, now)
                if zzAIC_AbilRole[i] == 5 then
                    call SaveReal(zzAIC_HT, id, 2000 + i, now + 5.0)
                    return false
                endif
            endif
        endif
        set k = k + 1
    endloop
    return false
endfunction

function zzAIC_TryRestore takes unit u, integer id, real now returns nothing
    local integer current
    local integer issued
    if LoadInteger(zzAIC_HT, id, 11) != LoadInteger(zzAIC_HT, id, 0) then
        call SaveInteger(zzAIC_HT, id, 10, 0)
        return
    endif
    if now - LoadReal(zzAIC_HT, id, 20) < zzAIC_RESTORE_MIN then
        return
    endif
    set current = GetUnitCurrentOrder(u)
    set issued = LoadInteger(zzAIC_HT, id, 12)
    if current != 0 then
        if (current == issued) and (current != LoadInteger(zzAIC_HT, id, 2)) and (now - LoadReal(zzAIC_HT, id, 20) < zzAIC_RESTORE_TIMEOUT) then
            return
        endif
        // Already moving, fighting or channeling: never interrupt to replay an order.
    else
        set zzAIC_SelfIssue = true
        call zzAIC_ReissueRecord(u, id)
        set zzAIC_SelfIssue = false
    endif
    call SaveInteger(zzAIC_HT, id, 10, 0)
endfunction

// SPELL_FINISH confirms that casting completed, including channeled spells.
// Keep acceptance-only and interrupted casts on the original three-second gate.
function zzAIC_OnSpellFinish takes nothing returns nothing
    local unit u = GetTriggerUnit()
    local integer id = GetHandleId(u)
    if not zzAIC_Online and GetPlayerController(GetOwningPlayer(u)) == MAP_CONTROL_USER then
        if LoadInteger(zzAIC_HT, id, 10) == 1 and LoadInteger(zzAIC_HT, id, 11) == LoadInteger(zzAIC_HT, id, 0) and LoadInteger(zzAIC_HT, id, 88) == GetSpellAbilityId() then
            call SaveReal(zzAIC_HT, id, 89, TimerGetElapsed(zzAIC_Clock))
        endif
    endif
    set u = null
endfunction

function zzAIC_DoomBuff takes unit u returns nothing
    local integer t = GetUnitTypeId(u)
    if zzAIC_Online then
        return
    endif
    if t == 'nbal' then
        if GetUnitAbilityLevel(u, 'AIt6') == 0 then
            call UnitAddAbility(u, 'AIt6')
        endif
        if GetUnitAbilityLevel(u, 'AId2') == 0 then
            call UnitAddAbility(u, 'AId2')
        endif
        if GetUnitAbilityLevel(u, 'ACpv') == 0 then
            call UnitAddAbility(u, 'ACpv')
        endif
    elseif t == 'n603' then
        // Campaign Bloodfiend: player-only +1 armor, +1 attack and level-1 cleave.
        if GetPlayerController(GetOwningPlayer(u)) == MAP_CONTROL_USER then
            if GetUnitAbilityLevel(u, 'AId1') == 0 then
                call UnitAddAbility(u, 'AId1')
            endif
            if GetUnitAbilityLevel(u, 'AItg') == 0 then
                call UnitAddAbility(u, 'AItg')
            endif
            if GetUnitAbilityLevel(u, 'ANca') == 0 then
                call UnitAddAbility(u, 'ANca')
            endif
            if GetUnitAbilityLevel(u, 'ANca') > 0 then
                if GetUnitAbilityLevel(u, 'ANca') != 1 then
                    call SetUnitAbilityLevel(u, 'ANca', 1)
                endif
                if GetUnitAbilityLevel(u, 'ACce') > 0 then
                    call UnitRemoveAbility(u, 'ACce')
                endif
            endif
        endif
    elseif t == 'n606' then
        // Campaign Voidwalker: player-only +1 attack.
        if GetPlayerController(GetOwningPlayer(u)) == MAP_CONTROL_USER and GetUnitAbilityLevel(u, 'AItg') == 0 then
            call UnitAddAbility(u, 'AItg')
        endif
    elseif t == 'nfel' then
        // Fel Stalker: player-only +2 attack.
        if GetPlayerController(GetOwningPlayer(u)) == MAP_CONTROL_USER and GetUnitAbilityLevel(u, 'AIth') == 0 then
            call UnitAddAbility(u, 'AIth')
        endif
    elseif t == 'nba2' then
        if GetUnitAbilityLevel(u, 'AItf') == 0 then
            call UnitAddAbility(u, 'AItf')
        endif
        if GetUnitAbilityLevel(u, 'AIat') == 0 then
            call UnitAddAbility(u, 'AIat')
        endif
        if GetUnitAbilityLevel(u, 'AId4') == 0 then
            call UnitAddAbility(u, 'AId4')
        endif
        if GetUnitAbilityLevel(u, 'AId2') == 0 then
            call UnitAddAbility(u, 'AId2')
        endif
        if GetUnitAbilityLevel(u, 'ACpv') == 0 then
            call UnitAddAbility(u, 'ACpv')
        endif
        if GetUnitAbilityLevel(u, 'Afzy') == 0 then
            call UnitAddAbility(u, 'Afzy')
        endif
    endif
endfunction

function zzAIC_ProcessUnit takes unit u returns nothing
    local integer id
    local real now
    local integer order
    local real dx
    local real dy
    local real floorv
    if GetWidgetLife(u) < 0.405 then
        return
    endif
    if IsUnitType(u, UNIT_TYPE_DEAD) then
        return
    endif
    set zzAIC_StatProcess = zzAIC_StatProcess + 1
    set zzAIC_LastProcess = zzAIC_LastProcess + 1
    if IsUnitType(u, UNIT_TYPE_STRUCTURE) then
        return
    endif
    set now = TimerGetElapsed(zzAIC_Clock)
    set id = GetHandleId(u)
    if IsUnitType(u, UNIT_TYPE_HERO) then
        if zzAIC_Hero == false then
            return
        endif
        // a hero you just clicked on is yours: only help after 3s of silence
        if (now - LoadReal(zzAIC_HT, id, 40)) < zzAIC_HERO_QUIET then
            return
        endif
    endif
    if IsUnitIllusion(u) then
        return
    endif
    if IsUnitPaused(u) then
        return
    endif
    if IsUnitHidden(u) then
        return
    endif
    call zzAIC_DoomBuff(u)
    set order = GetUnitCurrentOrder(u)
    // Cold idle units only need buff and pending-restore checks.
    if order == 0 and now - LoadReal(zzAIC_HT, id, 83) > zzAIC_COMBAT_HOLD then
        if LoadInteger(zzAIC_HT, id, 10) != 1 then
            return
        endif
    endif
    call zzAIC_TrackState(u)
    set zzAIC_NearCount = 0
    set dx = GetUnitX(u) - LoadReal(zzAIC_HT, id, 80)
    set dy = GetUnitY(u) - LoadReal(zzAIC_HT, id, 81)
    if (dx * dx + dy * dy) > 400.0 then
        call SaveReal(zzAIC_HT, id, 82, now)
    endif
    call SaveReal(zzAIC_HT, id, 80, GetUnitX(u))
    call SaveReal(zzAIC_HT, id, 81, GetUnitY(u))
    if order == zzAIC_OID_ATTACK then
        call SaveReal(zzAIC_HT, id, 83, now)
    endif
    if LoadInteger(zzAIC_HT, id, 10) == 1 then
        if zzAIC_DryRun == false then
            call zzAIC_TryRestore(u, id, now)
        endif
        return
    endif
    // combat gate: only units that are actually fighting take part.
    //   attacking                        -> yes
    //   idle, attacked within COMBAT_HOLD -> yes (mop-up / target died)
    //   anything else (move/patrol/hold/casting) -> hands off
    if order != zzAIC_OID_ATTACK then
        if order != 0 then
            return
        endif
        if (now - LoadReal(zzAIC_HT, id, 83)) > zzAIC_COMBAT_HOLD then
            return
        endif
    endif
    set zzAIC_SeenCombat = zzAIC_SeenCombat + 1
    if now - LoadReal(zzAIC_HT, id, 40) < zzAIC_QUIET then
        return
    endif
    if zzAIC_DryRun == false then
        call zzAIC_DefendUpdate(u, id)
        call zzAIC_EtherealUpdate(u, id)
        call zzAIC_ImmolationUpdate(u, id)
        call zzAIC_BerserkUpdate(u, id, now)
    endif
    if now - LoadReal(zzAIC_HT, id, 20) < zzAIC_UNIT_CD then
        if not HaveSavedReal(zzAIC_HT, id, 89) or now - LoadReal(zzAIC_HT, id, 89) < zzAIC_RESTORE_MIN then
            return
        endif
    endif
    // below PANIC_HP: no mana reserve, cast whatever is available
    if zzAIC_HpPct(u) >= zzAIC_PANIC_HP then
        if IsUnitType(u, UNIT_TYPE_HERO) then
            set floorv = GetUnitState(u, UNIT_STATE_MAX_MANA) * zzAIC_ManaFloorHero
        else
            set floorv = GetUnitState(u, UNIT_STATE_MAX_MANA) * zzAIC_ManaFloor
        endif
        if GetUnitState(u, UNIT_STATE_MANA) < floorv then
            return
        endif
    endif
    set zzAIC_StatEval = zzAIC_StatEval + 1
    call zzAIC_TryCast(u, id, now)
endfunction

function zzAIC_OnOrder takes nothing returns nothing
    local unit u = GetOrderedUnit()
    local integer id
    local integer oid = GetIssuedOrderId()
    local eventid ev = GetTriggerEventId()
    local real now = TimerGetElapsed(zzAIC_Clock)
    if u == null then
        return
    endif
    if GetPlayerController(GetOwningPlayer(u)) != MAP_CONTROL_USER then
        return
    endif
    if GetOwningPlayer(u) == GetLocalPlayer() then
        set zzAIC_LastOid = oid
    endif
    set id = GetHandleId(u)
    if zzAIC_Online and (zzAIC_DryRun == false) then
        return
    endif
    if zzAIC_SelfIssue then
        return
    endif
    call zzAIC_TrackState(u)
    if ev == EVENT_PLAYER_UNIT_ISSUED_ORDER then
        call SaveInteger(zzAIC_HT, id, 70, oid)
    endif
    if id == zzAIC_SelfId and (now - zzAIC_SelfTime) < 0.5 then
        if oid != zzAIC_OID_ATTACK and oid != zzAIC_OID_MOVE and oid != zzAIC_OID_ATTACKGROUND and oid != zzAIC_OID_PATROL and oid != zzAIC_OID_SMART and oid != zzAIC_OID_HOLD then
            return
        endif
    endif
    call SaveInteger(zzAIC_HT, id, 0, LoadInteger(zzAIC_HT, id, 0) + 1)
    call SaveReal(zzAIC_HT, id, 40, now)
    if ev != EVENT_PLAYER_UNIT_ISSUED_TARGET_ORDER then
        call RemoveSavedHandle(zzAIC_HT, id, 5)
    endif
    if ev == EVENT_PLAYER_UNIT_ISSUED_POINT_ORDER then
        call SaveInteger(zzAIC_HT, id, 1, 1)
        call SaveInteger(zzAIC_HT, id, 2, oid)
        call SaveReal(zzAIC_HT, id, 3, GetOrderPointX())
        call SaveReal(zzAIC_HT, id, 4, GetOrderPointY())
    elseif ev == EVENT_PLAYER_UNIT_ISSUED_TARGET_ORDER then
        call SaveInteger(zzAIC_HT, id, 1, 2)
        call SaveInteger(zzAIC_HT, id, 2, oid)
        call SaveWidgetHandle(zzAIC_HT, id, 5, GetOrderTarget())
    else
        call SaveInteger(zzAIC_HT, id, 1, 3)
        call SaveInteger(zzAIC_HT, id, 2, oid)
    endif
endfunction

function zzAIC_ProcessQueued takes nothing returns nothing
    local unit u = GetEnumUnit()
    if GetUnitTypeId(u) != 0 then
        if GetPlayerController(GetOwningPlayer(u)) == MAP_CONTROL_USER then
            call zzAIC_ProcessUnit(u)
        endif
    endif
    set u = null
endfunction

function zzAIC_Main takes nothing returns nothing
    local integer p = 0
    local integer n = 0
    local integer i = 0
    local real now = TimerGetElapsed(zzAIC_Clock)
    local unit u
    set zzAIC_LastProcess = 0
    if now - zzAIC_StatTime > 5.00 then
        set zzAIC_RateFilter = R2I(I2R(zzAIC_StatFilter - zzAIC_StatPrevF) / (now - zzAIC_StatTime))
        set zzAIC_RateEval = R2I(I2R(zzAIC_StatEval - zzAIC_StatPrevE) / (now - zzAIC_StatTime))
        set zzAIC_RateCast = R2I(I2R(zzAIC_StatCast - zzAIC_StatPrevC) / (now - zzAIC_StatTime))
        set zzAIC_StatPrevF = zzAIC_StatFilter
        set zzAIC_StatPrevE = zzAIC_StatEval
        set zzAIC_StatPrevC = zzAIC_StatCast
        set zzAIC_RateEnum = R2I(I2R(zzAIC_StatEnum) / (now - zzAIC_StatTime))
        set zzAIC_RateScan = R2I(I2R(zzAIC_StatScan) / (now - zzAIC_StatTime))
        set zzAIC_RateNoTarget = R2I(I2R(zzAIC_StatNoTarget) / (now - zzAIC_StatTime))
        set zzAIC_StatWindow = now - zzAIC_StatTime
        set zzAIC_RateProcess = R2I(I2R(zzAIC_StatProcess) / zzAIC_StatWindow)
        set zzAIC_StatProcess = 0
        set zzAIC_RateTry = R2I(I2R(zzAIC_StatTry) / zzAIC_StatWindow)
        set zzAIC_StatTry = 0
        set zzAIC_RateMiss = R2I(I2R(zzAIC_StatMiss) / zzAIC_StatWindow)
        set zzAIC_StatMiss = 0
        set zzAIC_RateDispel = R2I(I2R(zzAIC_StatDispel) / zzAIC_StatWindow)
        set zzAIC_StatDispel = 0
        set zzAIC_RateDevour = R2I(I2R(zzAIC_StatDevour) / zzAIC_StatWindow)
        set zzAIC_StatDevour = 0
        loop
            exitwhen i >= zzAIC_AbilCount
            set zzAIC_LastAoe[i] = zzAIC_StatAoe[i]
            set zzAIC_StatAoe[i] = 0
            set i = i + 1
        endloop
        set zzAIC_StatEnum = 0
        set zzAIC_StatScan = 0
        set zzAIC_StatNoTarget = 0
        set zzAIC_StatTime = now
    endif
    if now - zzAIC_OnlineCheck > 4.00 then
        set zzAIC_OnlineCheck = now
        set zzAIC_UserCount = zzAIC_CountUserPlayers()
        if zzAIC_UserCount > 1 then
            set zzAIC_Online = true
        else
            set zzAIC_Online = false
        endif
    endif
    if zzAIC_Online and (zzAIC_DryRun == false) then
        set zzAIC_Tick = zzAIC_Tick + 1
        return
    endif
    set zzAIC_Tick = zzAIC_Tick + 1
    set zzAIC_SeenCombat = 0
    // All strides are even: odd phases maintain the 0.50s cleanup cadence
    // without sharing the phase-zero snapshot tick.
    if zzAIC_Mod(zzAIC_BatchPhase, 2) == 1 then
        call zzAIC_CleanupState()
    endif
    // Enumerate once per complete cycle, then process one bucket per tick.
    // Discover new/transferred units within 0.5 / 1.0 / 1.5 seconds.
    // First processing can take up to 0.75 / 1.75 / 2.75 seconds.
    if zzAIC_BatchPhase == 0 then
        if zzAIC_Seen > 120 then
            set zzAIC_Stride = 6
        elseif zzAIC_Seen > 40 then
            set zzAIC_Stride = 4
        else
            set zzAIC_Stride = 2
        endif
        loop
            exitwhen p >= 6
            call GroupClear(zzAIC_Batches[p])
            set p = p + 1
        endloop
        set p = 0
        loop
            exitwhen p > 11
            if GetPlayerController(Player(p)) == MAP_CONTROL_USER then
                call GroupClear(zzAIC_G1)
                call GroupEnumUnitsOfPlayer(zzAIC_G1, Player(p), null)
                loop
                    set u = FirstOfGroup(zzAIC_G1)
                    exitwhen u == null
                    call GroupRemoveUnit(zzAIC_G1, u)
                    if GetWidgetLife(u) >= 0.405 and not IsUnitType(u, UNIT_TYPE_DEAD) then
                        call GroupAddUnit(zzAIC_Batches[zzAIC_Mod(n, zzAIC_Stride)], u)
                        set n = n + 1
                    endif
                endloop
            endif
            set p = p + 1
        endloop
        set zzAIC_Seen = n
        set zzAIC_StatEnum = zzAIC_StatEnum + n
    endif
    call ForGroup(zzAIC_Batches[zzAIC_BatchPhase], function zzAIC_ProcessQueued)
    set zzAIC_BatchPhase = zzAIC_Mod(zzAIC_BatchPhase + 1, zzAIC_Stride)
    set u = null
endfunction

function zzAIC_ClockTick takes nothing returns nothing
    set zzAIC_Tick = zzAIC_Tick
endfunction

function zzAIC_ChatId takes nothing returns nothing
    local player p = GetTriggerPlayer()
    local group g = CreateGroup()
    local unit u
    local string msg = ""
    call GroupEnumUnitsSelected(g, p, null)
    loop
        set u = FirstOfGroup(g)
        exitwhen u == null
        call GroupRemoveUnit(g, u)
        set msg = msg + GetUnitName(u) + "=" + I2S(GetUnitTypeId(u)) + "  "
    endloop
    call DestroyGroup(g)
    if msg == "" then
        set msg = "(nothing selected)"
    endif
    call BJDebugMsg("|cff00ff00id|r " + msg)
endfunction

function zzAIC_ChatHero takes nothing returns nothing
    if zzAIC_Hero then
        set zzAIC_Hero = false
        call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r heroes: OFF (yours to control)")
    else
        set zzAIC_Hero = true
        call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r heroes: ON (helps 3s after your last order; ultimates still yours)")
    endif
endfunction

function zzAIC_ChatMana takes nothing returns nothing
    local string s = GetEventPlayerChatString()
    local real v = S2R(SubString(s, 6, 11))
    if v < 0.00 then
        set v = 0.00
    endif
    if v > 0.90 then
        set v = 0.90
    endif
    set zzAIC_ManaFloor = v
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r unit mana floor = " + R2SW(v, 1, 2) + " of max")
endfunction

function zzAIC_ChatManaHero takes nothing returns nothing
    local string s = GetEventPlayerChatString()
    local real v = S2R(SubString(s, 7, 12))
    if v < 0.00 then
        set v = 0.00
    endif
    if v > 0.90 then
        set v = 0.90
    endif
    set zzAIC_ManaFloorHero = v
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r hero mana floor = " + R2SW(v, 1, 2) + " of max (reserve for your own ults)")
endfunction

function zzAIC_ChatOid takes nothing returns nothing
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r last order id = " + I2S(zzAIC_LastOid))
endfunction

function zzAIC_ChatAdvisor takes nothing returns nothing
    if zzAIC_Advisor then
        set zzAIC_Advisor = false
    else
        set zzAIC_Advisor = true
    endif
    set zzAIC_DryRun = zzAIC_Advisor
    if zzAIC_DryRun then
        call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r advisor ON - decisions shown locally, zero orders issued")
    else
        call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r advisor OFF")
    endif
endfunction

function zzAIC_ChatDebug takes nothing returns nothing
    local integer p = 0
    local integer n
    local integer shown = 0
    local integer i
    local unit u
    local string ab
    local string pol
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r abilities=" + I2S(zzAIC_AbilCount) + " bad=" + I2S(zzAIC_AbilBad) + " [" + zzAIC_BadList + "] P[" + zzAIC_Probe + "]")
    if zzAIC_Online then
        call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cffff8800zzAICast|r ONLINE (users=" + I2S(zzAIC_UserCount) + ") -> autocast INERT: local display only, sim untouched")
    else
        call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r OFFLINE (users=" + I2S(zzAIC_UserCount) + ") -> autocast ACTIVE")
    endif
    if zzAIC_Hero then
        set pol = "heroes=ON"
    else
        set pol = "heroes=OFF"
    endif
    set pol = pol + " quiet=" + R2SW(zzAIC_HERO_QUIET, 1, 0) + " mana=" + R2SW(zzAIC_ManaFloor, 1, 2) + " hmana=" + R2SW(zzAIC_ManaFloorHero, 1, 2) + " ult_cd>=" + R2SW(zzAIC_HERO_ULT_CD, 3, 0)
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r " + pol)
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r per-sec filter=" + I2S(zzAIC_RateFilter) + " eval=" + I2S(zzAIC_RateEval) + " cast=" + I2S(zzAIC_RateCast) + " tracked=" + I2S(zzAIC_Seen) + " combat=" + I2S(zzAIC_SeenCombat))
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r per-sec enum=" + I2S(zzAIC_RateEnum) + " scans=" + I2S(zzAIC_RateScan) + " no-target=" + I2S(zzAIC_RateNoTarget) + " states=" + I2S(zzAIC_StateCount))
    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r per-sec process=" + I2S(zzAIC_RateProcess) + " try=" + I2S(zzAIC_RateTry) + " miss=" + I2S(zzAIC_RateMiss) + " dispel-scans=" + I2S(zzAIC_RateDispel) + " devour-scans=" + I2S(zzAIC_RateDevour) + " last-tick=" + I2S(zzAIC_LastProcess))
    set i = 0
    loop
        exitwhen i >= zzAIC_AbilCount
        if zzAIC_LastAoe[i] > 0 then
            call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "|cff00ff00zzAICast|r point-picker " + zzAIC_AbilOrder[i] + "#" + I2S(i) + " calls=" + I2S(zzAIC_LastAoe[i]) + " window=" + R2SW(zzAIC_StatWindow, 1, 2) + "s")
        endif
        set i = i + 1
    endloop
    loop
        exitwhen p > 11
        call GroupClear(zzAIC_G1)
        call GroupEnumUnitsOfPlayer(zzAIC_G1, Player(p), null)
        set n = 0
        loop
            set u = FirstOfGroup(zzAIC_G1)
            exitwhen u == null
            call GroupRemoveUnit(zzAIC_G1, u)
            set n = n + 1
            if shown < 8 then
                if GetPlayerController(Player(p)) == MAP_CONTROL_USER then
                    set ab = ""
                    set i = 0
                    loop
                        exitwhen i >= zzAIC_AbilCount
                        if (zzAIC_AbilValid[i] == 1) and (GetUnitAbilityLevel(u, zzAIC_AbilId[i]) > 0) then
                            set ab = ab + " " + zzAIC_AbilOrder[i]
                        endif
                        set i = i + 1
                    endloop
                    if IsUnitType(u, UNIT_TYPE_HERO) then
                        set ab = ab + " HERO"
                    endif
                    if HaveSavedInteger(zzAIC_HT, GetHandleId(u), 60) then
                        set ab = ab + " last=" + zzAIC_AbilOrder[LoadInteger(zzAIC_HT, GetHandleId(u), 60)] + ":" + I2S(LoadInteger(zzAIC_HT, GetHandleId(u), 61))
                    endif
                    set ab = ab + " rec=" + I2S(LoadInteger(zzAIC_HT, GetHandleId(u), 1)) + ":" + I2S(LoadInteger(zzAIC_HT, GetHandleId(u), 2)) + " abil=" + I2S(LoadInteger(zzAIC_HT, GetHandleId(u), 70))
                    call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "P" + I2S(p) + " " + GetUnitName(u) + " id=" + I2S(GetUnitTypeId(u)) + " [" + ab + " ]")
                    set shown = shown + 1
                endif
            endif
        endloop
        if n > 0 then
            if GetPlayerController(Player(p)) == MAP_CONTROL_USER then
                call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "P" + I2S(p) + " USER units=" + I2S(n))
            else
                call DisplayTextToPlayer(GetLocalPlayer(), 0.00, 0.00, "P" + I2S(p) + " OTHER units=" + I2S(n))
            endif
        endif
        set p = p + 1
    endloop
endfunction

function zzAIC_BuildTable takes nothing returns nothing
    local integer i = 0
    local integer j = 0
    local boolean dup = false
    set zzAIC_AbilCount = 0
//__TABLE__
    set i = 0
    set zzAIC_AbilBad = 0
    set zzAIC_BadList = ""
    loop
        exitwhen i >= zzAIC_AbilCount
        set zzAIC_AbilValid[i] = 0
        set zzAIC_AbilStruct[i] = 0
        set zzAIC_AbilNoImmune[i] = 0
        set zzAIC_AbilPhysical[i] = 0
        if (zzAIC_AbilOrder[i] == "ensnare") or (zzAIC_AbilOrder[i] == "aerialshackles") or (zzAIC_AbilOrder[i] == "web") then
            set zzAIC_AbilPhysical[i] = 1
        endif
        set zzAIC_AbilExecHp[i] = 0.0
        set zzAIC_AbilExecLevel[i] = 0
        set zzAIC_AbilAir[i] = 0
        set zzAIC_AbilShell[i] = 0
        set zzAIC_AbilCloud[i] = 0
        set zzAIC_AbilShackle[i] = 0
        set zzAIC_AbilInvis[i] = 0
        set zzAIC_AbilTrap[i] = 0
        set zzAIC_AbilAncestral[i] = 0
        set zzAIC_AbilPurge[i] = 0
        set zzAIC_AbilWard[i] = 0
        set zzAIC_AbilHoly[i] = 0
        set zzAIC_AbilNoStruct[i] = 0
        set zzAIC_AbilDispel[i] = 0
        set zzAIC_AbilShield[i] = 0
        set zzAIC_AbilDevour[i] = 0
        if zzAIC_AbilOrder[i] == "devourmagic" then
            set zzAIC_AbilDevour[i] = 1
        endif
        if (zzAIC_AbilOrder[i] == "ensnare") or (zzAIC_AbilOrder[i] == "web") then
            set zzAIC_AbilAir[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "antimagicshell" then
            set zzAIC_AbilShell[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "cloud" then
            set zzAIC_AbilCloud[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "aerialshackles" then
            set zzAIC_AbilShackle[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "invisibility" then
            set zzAIC_AbilInvis[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "stasistrap" then
            set zzAIC_AbilTrap[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "ancestralspirit" then
            set zzAIC_AbilAncestral[i] = 1
        endif
        if (zzAIC_AbilOrder[i] == "purge") or (zzAIC_AbilOrder[i] == "chaindispel") then
            set zzAIC_AbilPurge[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "holybolt" then
            set zzAIC_AbilHoly[i] = 1
        endif
        if zzAIC_AbilId[i] == 'A60S' then
            set zzAIC_AbilWard[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "disenchant" then
            set zzAIC_AbilDispel[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "lightningshield" then
            set zzAIC_AbilShield[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "rainoffire" then
            set zzAIC_AbilStruct[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "flamestrike" then
            set zzAIC_AbilStruct[i] = 1
        endif
        if zzAIC_AbilNoStruct[i] == 1 then
            set zzAIC_AbilStruct[i] = 0
        endif
        if zzAIC_AbilOrder[i] == "blizzard" then
            set zzAIC_AbilStruct[i] = 1
        endif

        if zzAIC_AbilOrder[i] == "clusterrockets" then
            set zzAIC_AbilStruct[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "rainofchaos" then
            set zzAIC_AbilStruct[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "ballsoffire" then
            set zzAIC_AbilStruct[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "entanglingroots" then
            set zzAIC_AbilNoImmune[i] = 1
        endif
        if zzAIC_AbilOrder[i] == "fingerofdeath" then
            set zzAIC_AbilNoImmune[i] = 1
            set zzAIC_AbilStruct[i] = 1
            set zzAIC_AbilExecHp[i] = 250.0
            set zzAIC_AbilExecLevel[i] = 4
        endif
        if zzAIC_AbilOrder[i] == "possession" then
            if zzAIC_PossessCount < 16 then
                set zzAIC_PossessIdx[zzAIC_PossessCount] = i
                set zzAIC_PossessCount = zzAIC_PossessCount + 1
            endif
        endif
        if OrderId(zzAIC_AbilOrder[i]) != 0 then
            set zzAIC_AbilValid[i] = 1
        elseif zzAIC_AbilOid[i] != 0 then
            set zzAIC_AbilValid[i] = 1
        else
            set zzAIC_AbilBad = zzAIC_AbilBad + 1
            set dup = false
            set j = 0
            loop
                exitwhen j >= i
                if zzAIC_AbilOrder[j] == zzAIC_AbilOrder[i] then
                    set dup = true
                endif
                set j = j + 1
            endloop
            if not dup then
                set zzAIC_BadList = zzAIC_BadList + zzAIC_AbilOrder[i] + " "
            endif
        endif
        set i = i + 1
    endloop
    set zzAIC_Probe = ""
    if OrderId("thunderbolt") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "thunderbolt=" + I2S(OrderId("thunderbolt")) + " "
    endif
    if OrderId("stormbolt") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "stormbolt=" + I2S(OrderId("stormbolt")) + " "
    endif
    if OrderId("rejuv") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "rejuv=" + I2S(OrderId("rejuv")) + " "
    endif
    if OrderId("rejuvenation") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "rejuvenation=" + I2S(OrderId("rejuvenation")) + " "
    endif
    if OrderId("ward") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "ward=" + I2S(OrderId("ward")) + " "
    endif
    if OrderId("serpentward") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "serpentward=" + I2S(OrderId("serpentward")) + " "
    endif
    if OrderId("spiritwolf") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "spiritwolf=" + I2S(OrderId("spiritwolf")) + " "
    endif
    if OrderId("feralspirit") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "feralspirit=" + I2S(OrderId("feralspirit")) + " "
    endif
    if OrderId("waterelemental") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "waterelemental=" + I2S(OrderId("waterelemental")) + " "
    endif
    if OrderId("healingward") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "healingward=" + I2S(OrderId("healingward")) + " "
    endif
    if OrderId("forceofnature") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "forceofnature=" + I2S(OrderId("forceofnature")) + " "
    endif
    if OrderId("shackle") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "shackle=" + I2S(OrderId("shackle")) + " "
    endif
    if OrderId("aerialshackle") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "aerialshackle=" + I2S(OrderId("aerialshackle")) + " "
    endif
    if OrderId("clouds") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "clouds=" + I2S(OrderId("clouds")) + " "
    endif
    if OrderId("fog") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "fog=" + I2S(OrderId("fog")) + " "
    endif
    if OrderId("berserk") != 0 then
        set zzAIC_Probe = zzAIC_Probe + "berserk=" + I2S(OrderId("berserk")) + " "
    endif
endfunction

function zzAIC_Init takes nothing returns nothing
    local integer i
    local trigger t
    local trigger t2
    local trigger t3
    local trigger t4
    local trigger t5
    local trigger t6
    local trigger t7
    local trigger t9
    local trigger attack
    local trigger finish
    set zzAIC_HT = InitHashtable()
    set zzAIC_TypeHT = InitHashtable()
    set zzAIC_DevourCache = InitHashtable()
    // Round maps check the installed rules before accepting a match.
    call SaveInteger(zzAIC_TypeHT, 0, -1, 13)
    set zzAIC_UserCount = zzAIC_CountUserPlayers()
    if zzAIC_UserCount > 1 then
        set zzAIC_Online = true
    else
        set zzAIC_Online = false
    endif
    set zzAIC_Clock = CreateTimer()
    set zzAIC_G1 = CreateGroup()
    set zzAIC_G2 = CreateGroup()
    set zzAIC_G3 = CreateGroup()
    set i = 0
    loop
        exitwhen i >= 6
        set zzAIC_Batches[i] = CreateGroup()
        set i = i + 1
    endloop
    set zzAIC_FE = Filter(function zzAIC_FilterEnemy)
    set zzAIC_FA = Filter(function zzAIC_FilterAlly)
    set zzAIC_FR = Filter(function zzAIC_FilterRangedEnemy)
    set zzAIC_OID_ATTACK = OrderId("attack")
    set zzAIC_OID_MOVE = OrderId("move")
    set zzAIC_OID_ATTACKGROUND = OrderId("attackground")
    set zzAIC_OID_PATROL = OrderId("patrol")
    set zzAIC_OID_SMART = OrderId("smart")
    set zzAIC_OID_HOLD = OrderId("holdposition")
    call TimerStart(zzAIC_Clock, 86400.0, true, function zzAIC_ClockTick)
    set t = CreateTrigger()
    set i = 0
    loop
        exitwhen i > 11
        call TriggerRegisterPlayerUnitEvent(t, Player(i), EVENT_PLAYER_UNIT_ISSUED_ORDER, null)
        call TriggerRegisterPlayerUnitEvent(t, Player(i), EVENT_PLAYER_UNIT_ISSUED_TARGET_ORDER, null)
        call TriggerRegisterPlayerUnitEvent(t, Player(i), EVENT_PLAYER_UNIT_ISSUED_POINT_ORDER, null)
        set i = i + 1
    endloop
    call TriggerAddAction(t, function zzAIC_OnOrder)
    if not zzAIC_Online then
        set attack = CreateTrigger()
        set finish = CreateTrigger()
        set i = 0
        loop
            exitwhen i > 15
            if GetPlayerController(Player(i)) == MAP_CONTROL_USER and GetPlayerSlotState(Player(i)) == PLAYER_SLOT_STATE_PLAYING then
                set zzAIC_ThreatPlayer = Player(i)
            endif
            call TriggerRegisterPlayerUnitEvent(attack, Player(i), EVENT_PLAYER_UNIT_ATTACKED, null)
            call TriggerRegisterPlayerUnitEvent(finish, Player(i), EVENT_PLAYER_UNIT_SPELL_FINISH, null)
            set i = i + 1
        endloop
        call TriggerAddAction(attack, function zzAIC_OnAttacked)
        call TriggerAddAction(finish, function zzAIC_OnSpellFinish)
    endif
    call zzAIC_BuildTable()
    set t3 = CreateTrigger()
    set t2 = CreateTrigger()
    set i = 0
    loop
        exitwhen i > 11
        call TriggerRegisterPlayerChatEvent(t2, Player(i), "!ai", true)
        set i = i + 1
    endloop
    call TriggerAddAction(t2, function zzAIC_ChatDebug)
    set t3 = CreateTrigger()
    set i = 0
    loop
        exitwhen i > 11
        call TriggerRegisterPlayerChatEvent(t3, Player(i), "!id", true)
        set i = i + 1
    endloop
    call TriggerAddAction(t3, function zzAIC_ChatId)
    set t4 = CreateTrigger()
    set i = 0
    loop
        exitwhen i > 11
        call TriggerRegisterPlayerChatEvent(t4, Player(i), "!ac", false)
        set i = i + 1
    endloop
    call TriggerAddAction(t4, function zzAIC_ChatAdvisor)
    set t5 = CreateTrigger()
    set i = 0
    loop
        exitwhen i > 11
        call TriggerRegisterPlayerChatEvent(t5, Player(i), "!hero", false)
        set i = i + 1
    endloop
    call TriggerAddAction(t5, function zzAIC_ChatHero)
    set t6 = CreateTrigger()
    set i = 0
    loop
        exitwhen i > 11
        call TriggerRegisterPlayerChatEvent(t6, Player(i), "!mana ", false)
        set i = i + 1
    endloop
    call TriggerAddAction(t6, function zzAIC_ChatMana)
    set t7 = CreateTrigger()
    set i = 0
    loop
        exitwhen i > 11
        call TriggerRegisterPlayerChatEvent(t7, Player(i), "!manah ", false)
        set i = i + 1
    endloop
    call TriggerAddAction(t7, function zzAIC_ChatManaHero)
    set t9 = CreateTrigger()
    set i = 0
    loop
        exitwhen i > 11
        call TriggerRegisterPlayerChatEvent(t9, Player(i), "!oid", false)
        set i = i + 1
    endloop
    call TriggerAddAction(t9, function zzAIC_ChatOid)
    set zzAIC_MainTimer = CreateTimer()
    call TimerStart(zzAIC_MainTimer, 0.25, true, function zzAIC_Main)
endfunction
