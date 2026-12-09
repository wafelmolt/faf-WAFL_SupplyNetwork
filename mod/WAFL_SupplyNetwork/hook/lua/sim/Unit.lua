--------------------------------------------------------------------------------
-- Supply Network - hook de /lua/sim/Unit.lua
-- Regeneration : le buff Regen de FAF AJOUTE un % des PV max, il ne sait pas
-- reduire. On compose donc le setter, comme ResearchMode le fait pour la
-- vitesse : toute valeur ecrite (blueprint, veterance, ResearchMode, Dark
-- Legacy) est gardee comme base, notre multiplicateur s'applique dessus.
--------------------------------------------------------------------------------
local SN_SetRegenRate = Unit.SetRegenRate or moho.unit_methods.SetRegenRate

function Unit:SetRegenRate(rate)
    self.SNBaseRegen = rate
    return SN_SetRegenRate(self, (rate or 0) * (self.SNRegenMult or 1))
end

-- v10 : niveau de l'amelioration « Relais de commandement » (SNRelay1..3)
local SN_CreateEnhancement = Unit.CreateEnhancement
if SN_CreateEnhancement then
    function Unit:CreateEnhancement(enh)
        if type(enh) == 'string' and string.sub(enh, 1, 7) == 'SNRelay' then
            local k = tonumber(string.sub(enh, 8)) or 0
            if k > (self.SNRelayLevel or 0) then self.SNRelayLevel = k end
        elseif type(enh) == 'string' and string.sub(enh, 1, 9) == 'SNBattery' then
            -- v18 : Batterie de commandement
            local k = tonumber(string.sub(enh, 10)) or 0
            if k > (self.SNBatteryLevel or 0) then self.SNBatteryLevel = k end
        end
        return SN_CreateEnhancement(self, enh)
    end
end

-- v22 (snapshot du 3/12) : les niveaux II et III des ameliorations Relais et
-- Batterie de commandement suivent la tech de l'armee (usine T2 / T3
-- terminee), avec ou sans Research Mode. Sinon l'amelioration echoue au
-- lancement, comme une amelioration interdite dans le lobby.
local SN_OnWorkBegin = Unit.OnWorkBegin
if SN_OnWorkBegin then
    local function SNTechLevel(brain)
        local best = 1
        for _, f in brain:GetListOfUnits(categories.FACTORY * categories.STRUCTURE * (categories.TECH2 + categories.TECH3), false) or {} do
            if not f.Dead and f:GetFractionComplete() >= 1 then
                if EntityCategoryContains(categories.TECH3, f) then return 3 end
                best = 2
            end
        end
        return best
    end
    function Unit:OnWorkBegin(work)
        if type(work) == 'string' then
            local _, _, kind, lv = string.find(work, '^(SN%a+)(%d)$')
            lv = tonumber(lv)
            if (kind == 'SNRelay' or kind == 'SNBattery') and lv and lv >= 2 then
                local brain = self:GetAIBrain()
                local have = brain and SNTechLevel(brain) or 1
                if have < lv then
                    LOG('[Supply] armee ' .. self:GetArmy() .. ' : ' .. work .. ' refusee, il faut une usine T' .. lv .. ' (tech actuelle T' .. have .. ')')
                    self:OnWorkFail(work)
                    return false
                end
            end
        end
        return SN_OnWorkBegin(self, work)
    end
end
