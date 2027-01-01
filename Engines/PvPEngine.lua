local _, ESFN = ...

local PvPEngine = {}
ESFN.PvPEngine = PvPEngine

function PvPEngine:Init()
    self.honorStream = ESFN.EventStream.New(3600, 1.5)

    -- Track Honor gains (enUS + ptBR)
    ESFN.EventBus:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN", function(msg)
        msg = ESFN.SafeString(msg, "")
        if msg == "" then return end
        local amt = msg:match("(%d+) honor") or msg:match("(%d+) de honra") or msg:match("Estimated Honor Points: (%d+)")
        if amt then
            local n = tonumber(amt) or 0
            if n > 0 then
                ESFN.DataStore:AddScalar("honorGained", n)
                self.honorStream:Add(n)
            end
        end
    end)

    -- Track PvP kill streaks & player nemesis
    ESFN.EventBus:RegisterEvent("PARTY_KILL", function(attackerGUID, targetGUID)
        if ESFN.IsSecret(attackerGUID) or ESFN.IsSecret(targetGUID) then return end
        if UnitGUID and attackerGUID == UnitGUID("player") then
            local ce = ESFN.CombatEngine
            local classFile = ce and ce.enemyClassByGUID and ce.enemyClassByGUID[targetGUID]
            if classFile then
                local ds = ESFN.DataStore
                for _, b in ipairs(ds:GetActiveWriteBuckets()) do
                    b.pvpCurrentStreak = (b.pvpCurrentStreak or 0) + 1
                    if b.pvpCurrentStreak > (b.pvpBestStreak or 0) then
                        b.pvpBestStreak = b.pvpCurrentStreak
                    end
                end
            end
        end
    end)

    ESFN.EventBus:RegisterEvent("PLAYER_DEAD", function()
        local ds = ESFN.DataStore
        local ce = ESFN.CombatEngine
        for _, b in ipairs(ds:GetActiveWriteBuckets()) do
            b.pvpCurrentStreak = 0
        end
        if ce and ce._lastAttackerIsPlayer and ce.lastAttacker and ce.lastAttacker ~= "" then
            ds:AddScalar("pvpDeaths", 1)
            ds:AddMapCount("pvpKilledBy", ce.lastAttacker, 1)
        end
    end)
end

function PvPEngine:ResetRolling()
    if self.honorStream then self.honorStream:Reset() end
end

function PvPEngine:SerializeState(now)
    if not self.honorStream then return nil end
    return { honorStream = self.honorStream:Serialize(now) }
end

function PvPEngine:RestoreState(state, now, wallDelta, opts)
    if type(state) ~= "table" then return end
    if self.honorStream and state.honorStream then
        self.honorStream:Restore(state.honorStream, now, wallDelta, opts)
    end
end
