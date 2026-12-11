    //-----------------------------------------------------------------------
    // zzAICast globals
    //
    constant real      zzAIC_QUIET                        = 2.00
    constant real      zzAIC_UNIT_CD                      = 3.00
    // Per-target HT keys for short same-family primary-target reservations.
    constant integer   zzAIC_CHAIN_PRIMARY = 203
    constant integer   zzAIC_BURN_PRIMARY = 204
    constant real      zzAIC_RESERVE                      = 2.00
    constant real      zzAIC_RESTORE_TIMEOUT              = 8.00
    constant real      zzAIC_RESTORE_MIN                  = 0.60
    constant real      zzAIC_CHEAP_BELOW                  = 0.30
    constant real      zzAIC_BURN_MIN_MANA                = 40.00
    constant integer   zzAIC_MELEE_AOE_MIN                = 2

    // online gate: in a multi-human game this script must stay fully inert.
    // local-only: read state, never write state, never issue orders.
    boolean            zzAIC_Online                = false
    integer            zzAIC_UserCount             = 1
    real               zzAIC_OnlineCheck           = 0.00
    // advisor: run the full decision engine, show the pick locally, issue nothing
    boolean            zzAIC_Advisor                = false
    boolean            zzAIC_DryRun                 = false
    real               zzAIC_AdviseTime             = 0.00
    // runtime policy (chat commands)
    boolean            zzAIC_Hero                    = false
    real               zzAIC_ManaFloor               = 0.00
    real               zzAIC_ManaFloorHero           = 0.25
    constant real      zzAIC_HERO_QUIET              = 3.00
    // ultimates (long cooldown) stay in the player's hands, never auto-cast
    constant real      zzAIC_HERO_ULT_CD              = 90.00
    // combat gate: a unit that is not fighting is none of our business
    constant real      zzAIC_COMBAT_HOLD              = 3.00
    // below this hp ratio: burn mana freely, do not pick cheap skills only
    constant real      zzAIC_PANIC_HP                 = 0.45
    // same summon type on the field: stop at this many
    constant integer   zzAIC_SUMMON_CAP               = 2
    // profiling counters (!ai shows per-second rates)
    integer            zzAIC_StatFilter                = 0
    integer            zzAIC_StatEval                  = 0
    integer            zzAIC_StatCast                  = 0
    integer            zzAIC_RateFilter                = 0
    integer            zzAIC_RateEval                  = 0
    integer            zzAIC_RateCast                  = 0
    real               zzAIC_StatTime                  = 0.00
    integer            zzAIC_StatPrevF                 = 0
    integer            zzAIC_StatPrevE                 = 0
    integer            zzAIC_StatPrevC                 = 0
    // combat-gate / possession bookkeeping
    integer            zzAIC_SeenCombat                = 0
    // local-only debug: the last order id this player issued (!oid)
    integer            zzAIC_LastOid                   = 0
    integer            zzAIC_PossessCount              = 0
    integer array      zzAIC_PossessIdx

    // Snapshot scheduling and bounded state cleanup.
    group array        zzAIC_Batches
    integer            zzAIC_BatchPhase                  = 0
    integer            zzAIC_StateHead                   = 0
    integer            zzAIC_StateCursor                 = 0
    integer            zzAIC_StateCount                  = 0
    real               zzAIC_CleanupAt                    = 0.00
    integer            zzAIC_StatEnum                    = 0
    integer            zzAIC_StatScan                    = 0
    integer            zzAIC_StatNoTarget                = 0
    integer            zzAIC_RateEnum                    = 0
    integer            zzAIC_RateScan                    = 0
    integer            zzAIC_RateNoTarget                = 0
    // Interval diagnostics, snapped every five seconds.
    integer            zzAIC_StatProcess                        = 0
    integer            zzAIC_RateProcess                        = 0
    integer            zzAIC_StatTry                            = 0
    integer            zzAIC_RateTry                            = 0
    integer            zzAIC_StatMiss                           = 0
    integer            zzAIC_RateMiss                           = 0
    integer            zzAIC_StatDispel                         = 0
    integer            zzAIC_RateDispel                         = 0
    integer            zzAIC_StatDevour                         = 0
    integer            zzAIC_RateDevour                         = 0
    integer            zzAIC_LastProcess                  = 0
    real               zzAIC_StatWindow                   = 0.00
    integer array      zzAIC_StatAoe
    integer array      zzAIC_LastAoe
    // Exact-query cache, reset for every unit processing call.
    integer            zzAIC_NearCount                   = 0
    real array         zzAIC_NearRadius
    real array         zzAIC_NearX
    real array         zzAIC_NearY
    player array       zzAIC_NearPlayer
    integer array      zzAIC_NearFlags
    integer array      zzAIC_NearValue

    hashtable          zzAIC_HT                           = null
    hashtable          zzAIC_TypeHT                       = null
    hashtable          zzAIC_DevourCache                   = null
    integer            zzAIC_DevourStamp                  = 0
    timer              zzAIC_Clock                        = null
    timer              zzAIC_MainTimer                    = null
    group              zzAIC_G1                           = null
    group              zzAIC_G2                           = null
    group              zzAIC_G3                           = null
    boolexpr           zzAIC_FE                           = null
    boolexpr           zzAIC_FA                           = null
    player             zzAIC_Player                       = null
    player             zzAIC_ThreatPlayer                 = null
    boolean            zzAIC_SelfIssue                    = false
    real               zzAIC_SelfTime                     = 0.00
    integer            zzAIC_SelfId                       = -1
    integer            zzAIC_SelfOid                      = -1
    real               zzAIC_TargetX                      = 0.00
    real               zzAIC_TargetY                      = 0.00
    integer            zzAIC_Tick                         = 0
    integer            zzAIC_Stride                       = 4
    integer            zzAIC_Seen                         = 0
    integer            zzAIC_OID_ATTACK                   = 0
    integer            zzAIC_OID_MOVE                     = 0
    integer            zzAIC_OID_ATTACKGROUND             = 0
    integer            zzAIC_OID_PATROL                   = 0
    integer            zzAIC_OID_SMART                    = 0
    integer            zzAIC_OID_HOLD                     = 0
    integer            zzAIC_AbilCount                    = 0
    integer            zzAIC_AoeEnemies                   = 0
    integer            zzAIC_AoeAllies                    = 0
    integer            zzAIC_AoeSleepers                  = 0
    integer array      zzAIC_AbilId
    string array       zzAIC_AbilOrder
    integer array      zzAIC_AbilKind
    integer array      zzAIC_AbilRole
    real array         zzAIC_AbilRange
    real array         zzAIC_AbilArea
    real array         zzAIC_AbilCd
    integer array      zzAIC_AbilCost
    integer array      zzAIC_AbilSelf
    integer array      zzAIC_AbilNoHero
    integer array      zzAIC_AbilNoFF
    real array         zzAIC_AbilMinHp
    real array         zzAIC_BurnCap
    integer array      zzAIC_AbilNeedMana
    integer array      zzAIC_AbilMinLevel
    integer array      zzAIC_AbilValid
    integer array      zzAIC_AbilOid
    integer array      zzAIC_AbilStruct
    integer array      zzAIC_AbilAir
    integer array      zzAIC_AbilShell
    real array         zzAIC_DevourX
    real array         zzAIC_DevourY
    real array         zzAIC_DevourRadius
    real array         zzAIC_DevourUntil
    integer array      zzAIC_AbilDevour
    integer array      zzAIC_AbilCloud
    integer array      zzAIC_AbilShackle
    integer array      zzAIC_AbilInvis
    integer array      zzAIC_AbilTrap
    integer array      zzAIC_AbilAncestral
    integer array      zzAIC_AbilPurge
    integer array      zzAIC_AbilDispel
    integer array      zzAIC_AbilWard
    integer array      zzAIC_AbilHoly
    integer array      zzAIC_AbilNoStruct
    integer array      zzAIC_AbilShield
    boolean            zzAIC_DispelSleeper                 = false
    integer            zzAIC_DispelRisk                    = 0
    integer            zzAIC_EnumGround                    = 0
    integer            zzAIC_NoImmune                      = 0
    integer            zzAIC_SkipImmune                    = 0
    integer array      zzAIC_AbilPhysical
    integer array      zzAIC_AbilNoImmune
    integer array      zzAIC_AbilGroundOnly
    integer array      zzAIC_AbilSummon
    boolexpr           zzAIC_FR                           = null
    real array         zzAIC_AbilExecHp
    integer array      zzAIC_AbilExecLevel
    integer            zzAIC_EnumStruct                     = 0
    integer            zzAIC_AbilBad                        = 0
    string             zzAIC_BadList                       = ""
    string             zzAIC_Probe                        = ""
    integer array      zzAIC_AbilBuff
    integer array      zzAIC_AbilBuff2
    integer array      zzAIC_AbilBuff3

    // Optional single-player map telemetry. Null outside a mirror match.
    hashtable          zzAIC_MatchStats                   = null
