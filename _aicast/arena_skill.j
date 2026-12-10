globals
    unit array army
    integer array spell
    integer array effects
    integer array firstEffect
    integer simSecond = 0
    integer modelOrders = 0
    integer playerSpells = 0
    integer otherSpells = 0
    integer playerDeaths = 0
    integer enemyDeaths = 0
    real homeX = 0.0
    real homeY = 0.0
endglobals
function ArenaLog takes nothing returns nothing
    local integer i = 0
    call PreloadGenClear()
    call PreloadGenStart()
    call Preload("arena sec=" + I2S(simSecond) + " orders=" + I2S(modelOrders) + " effects=" + I2S(playerSpells) + " other=" + I2S(otherSpells) + " alliedDeaths=" + I2S(playerDeaths) + " enemyDeaths=" + I2S(enemyDeaths) + " evaluated=" + I2S(zzAIC_StatEval) + " issued=" + I2S(zzAIC_StatCast) + " processed=" + I2S(zzAIC_RateProcess) + " states=" + I2S(zzAIC_StateCount))
    loop
        exitwhen i == 8
        call Preload("ability=" + I2S(spell[i]) + " count=" + I2S(effects[i]) + " first=" + I2S(firstEffect[i]))
        set i = i + 1
    endloop
    call PreloadGenEnd("CodexArena1210_" + I2S(simSecond) + ".txt")
endfunction
function ArenaEffect takes nothing returns nothing
    local integer i = 0
    loop
        exitwhen i == 8
        if GetSpellAbilityId() == spell[i] then
            if effects[i] == 0 then
                set firstEffect[i] = simSecond
            endif
            set effects[i] = effects[i] + 1
            set playerSpells = playerSpells + 1
            return
        endif
        set i = i + 1
    endloop
    set otherSpells = otherSpells + 1
endfunction
function ArenaDeath takes nothing returns nothing
    if GetOwningPlayer(GetTriggerUnit()) == Player(0) then
        set playerDeaths = playerDeaths + 1
    else
        set enemyDeaths = enemyDeaths + 1
    endif
endfunction
function ArenaAttack takes integer i returns nothing
    if i < 32 then
        call IssuePointOrder(army[i], "attack", homeX + 360.0, homeY)
    else
        call IssuePointOrder(army[i], "attack", homeX, homeY)
    endif
    set modelOrders = modelOrders + 1
endfunction
function ArenaSpawn takes integer i returns nothing
    local integer column = ModuloInteger(i, 8)
    local integer row = ModuloInteger(i, 32) / 8
    local real x = homeX + I2R(row * 48)
    local real y = homeY + I2R((column - 4) * 48)
    if i < 32 then
        if column == 1 then
            set army[i] = CreateUnit(Player(0), 'unec', x, y, 0.0)
            call UnitRemoveAbility(army[i], 'Arai')
            call UnitRemoveAbility(army[i], 'Acri')
            call UnitRemoveAbility(army[i], 'Auhf')
        else
            set army[i] = CreateUnit(Player(0), 'hsor', x, y, 0.0)
        endif
        call UnitRemoveAbility(army[i], 'Aslo')
        call UnitRemoveAbility(army[i], 'Aivs')
        call UnitRemoveAbility(army[i], 'Aply')
        call UnitAddAbility(army[i], spell[column])
        call SetUnitState(army[i], UNIT_STATE_MANA, GetUnitState(army[i], UNIT_STATE_MAX_MANA))
        if column == 1 then
            call SetWidgetLife(army[i], GetWidgetLife(army[i]) * 0.45)
        endif
    else
        set army[i] = CreateUnit(Player(1), 'nogm', x + 360.0, y, 180.0)
    endif
    call ArenaAttack(i)
endfunction
function ArenaTick takes nothing returns nothing
    local integer i = 0
    set simSecond = simSecond + 1
    loop
        exitwhen i >= 64
        if GetWidgetLife(army[i]) <= 0.405 then
            call RemoveUnit(army[i])
            call ArenaSpawn(i)
        elseif (ModuloInteger(simSecond, 20) == 0) and (GetUnitCurrentOrder(army[i]) == 0) then
            call ArenaAttack(i)
        endif
        if (i < 32) and (ModuloInteger(simSecond, 10) == 0) then
            call SetUnitState(army[i], UNIT_STATE_MANA, GetUnitState(army[i], UNIT_STATE_MAX_MANA))
        endif
        set i = i + 1
    endloop
    if ModuloInteger(simSecond, 10) == 0 then
        call ArenaLog()
    endif
    if simSecond >= 600 then
        call PauseTimer(GetExpiredTimer())
    endif
endfunction
function main takes nothing returns nothing
    local trigger effectEvent = CreateTrigger()
    local trigger deathEvent = CreateTrigger()
    local integer i = 0
    local rect bounds = GetWorldBounds()
    local real x = GetRectMinX(bounds) + 900.0
    local real y = GetRectMinY(bounds) + 900.0
    local boolean found = false
    call SetCameraBounds(GetRectMinX(bounds)+512.0,GetRectMinY(bounds)+512.0,GetRectMaxX(bounds)-512.0,GetRectMaxY(bounds)-512.0,GetRectMinX(bounds)+512.0,GetRectMaxY(bounds)-512.0,GetRectMaxX(bounds)-512.0,GetRectMinY(bounds)+512.0)
    call InitBlizzard()
    loop
        exitwhen y >= GetRectMaxY(bounds) - 900.0 or found
        set x = GetRectMinX(bounds) + 900.0
        loop
            exitwhen x >= GetRectMaxX(bounds) - 900.0 or found
            if not IsTerrainPathable(x, y, PATHING_TYPE_WALKABILITY) and not IsTerrainPathable(x+180.0, y, PATHING_TYPE_WALKABILITY) and not IsTerrainPathable(x+360.0, y, PATHING_TYPE_WALKABILITY) and not IsTerrainPathable(x+480.0, y, PATHING_TYPE_WALKABILITY) then
                set homeX = x
                set homeY = y
                set found = true
            endif
            set x = x + 128.0
        endloop
        set y = y + 128.0
    endloop
    call SetCameraPosition(homeX + 180.0, homeY)
    call FogEnable(false)
    call FogMaskEnable(false)
    set spell[0] = 'Awfb'
    set spell[1] = 'Arej'
    set spell[2] = 'AHwe'
    set spell[3] = 'AUdc'
    set spell[4] = 'AHtc'
    set spell[5] = 'Advm'
    set spell[6] = 'ACbc'
    set spell[7] = 'ACsi'
    call TriggerRegisterPlayerUnitEvent(effectEvent, Player(0), EVENT_PLAYER_UNIT_SPELL_EFFECT, null)
    call TriggerAddAction(effectEvent, function ArenaEffect)
    call TriggerRegisterPlayerUnitEvent(deathEvent, Player(0), EVENT_PLAYER_UNIT_DEATH, null)
    call TriggerRegisterPlayerUnitEvent(deathEvent, Player(1), EVENT_PLAYER_UNIT_DEATH, null)
    call TriggerAddAction(deathEvent, function ArenaDeath)
    call ArenaLog()
    loop
        exitwhen i >= 64
        call ArenaSpawn(i)
        set i = i + 1
    endloop
    call TimerStart(CreateTimer(), 1.0, true, function ArenaTick)
endfunction
function config takes nothing returns nothing
    call SetMapName("Codex single-player skill arena")
    call SetPlayers(2)
    call SetTeams(2)
    call SetGamePlacement(MAP_PLACEMENT_USE_MAP_SETTINGS)
    call DefineStartLocation(0, 0.0, 0.0)
    call DefineStartLocation(1, 512.0, 0.0)
    call SetPlayerStartLocation(Player(0), 0)
    call SetPlayerStartLocation(Player(1), 1)
    call SetPlayerTeam(Player(0), 0)
    call SetPlayerTeam(Player(1), 1)
    call SetPlayerController(Player(0), MAP_CONTROL_USER)
    call SetPlayerController(Player(1), MAP_CONTROL_COMPUTER)
    call SetPlayerRacePreference(Player(0), RACE_PREF_HUMAN)
    call SetPlayerRacePreference(Player(1), RACE_PREF_ORC)
endfunction
