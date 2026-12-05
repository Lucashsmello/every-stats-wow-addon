local _, ESFN = ...

local PvPEngine = {}
ESFN.PvPEngine = PvPEngine

function PvPEngine:Init()
    self.honorWin15m = ESFN.RollingWindow.New(900, 60)
    self.honorWin60m = ESFN.RollingWindow.New(3600, 120)

    -- Track Honor gains (enUS + ptBR)
    ESFN.EventBus:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN", function(msg)
        msg = ESFN.SafeString(msg, "")
        if msg == "" then return end
        local amt = msg:match("(%d+) honor") or msg:match("(%d+) de honra") or msg:match("Estimated Honor Points: (%d+)")
        if amt then
            local n = tonumber(amt) or 0
            if n > 0 then
                ESFN.DataStore:AddScalar("honorGained", n)
                self.honorWin15m:Add(n)
                self.honorWin60m:Add(n)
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
                for _, b in ipairs({ ds.session, ds.lifetime, ds.account }) do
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
        ds.session.pvpCurrentStreak = 0
        ds.lifetime.pvpCurrentStreak = 0
        ds.account.pvpCurrentStreak = 0
        if ce and ce._lastAttackerIsPlayer and ce.lastAttacker and ce.lastAttacker ~= "" then
            ds:AddScalar("pvpDeaths", 1)
            ds:AddMapCount("pvpKilledBy", ce.lastAttacker, 1)
        end
    end)
end

function PvPEngine:ResetRolling()
    if self.honorWin15m then self.honorWin15m:Reset() end
    if self.honorWin60m then self.honorWin60m:Reset() end
end
