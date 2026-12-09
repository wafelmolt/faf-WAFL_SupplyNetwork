--------------------------------------------------------------------------------
-- Supply Network - classe commune des relais de ravitaillement
--   * entretien de base en energie (blueprint, selon le tier)
--   * + energie proportionnelle au ravitaillement fourni (SNSetFlow, appele
--     chaque seconde par le gestionnaire)
--   * penurie : hors ligne apres 10 s, de retour apres 5 s (gestionnaire)
--------------------------------------------------------------------------------
local StructureUnit = import('/lua/defaultunits.lua').StructureUnit
local Mgr = import('/mods/WAFL_SupplyNetwork/lua/SupplyManager.lua')
local Config = import('/mods/WAFL_SupplyNetwork/lua/SupplyConfig.lua').Config

SupplyRelay = ClassUnit(StructureUnit) {
    OnCreate = function(self)
        StructureUnit.OnCreate(self)
        self.SNFlowEnergy = 0
        Mgr.MarkDirty(self:GetArmy())
    end,

    OnStopBeingBuilt = function(self, builder, layer)
        StructureUnit.OnStopBeingBuilt(self, builder, layer)
        self:SetMaintenanceConsumptionActive()
        Mgr.MarkDirty(self:GetArmy())
    end,

    OnDestroy = function(self)
        if self.SNBeam then pcall(function() self.SNBeam:Destroy() end) self.SNBeam = nil end
        Mgr.MarkDirty(self:GetArmy())
        StructureUnit.OnDestroy(self)
    end,

    -- vrai si toute la consommation (base + ravitaillement) est payee
    IsPowered = function(self)
        return self:GetFractionComplete() >= 1 and (self:GetResourceConsumed() or 1) >= Config.PoweredThreshold
    end,

    -- energie du ravitaillement fourni (E/s), ajoutee a l'entretien de base
    SNSetFlow = function(self, energy)
        energy = math.floor(energy + 0.5)
        if energy == self.SNFlowEnergy then return end
        self.SNFlowEnergy = energy
        self:UpdateConsumptionValues()
    end,

    UpdateConsumptionValues = function(self)
        StructureUnit.UpdateConsumptionValues(self)
        if self:GetFractionComplete() >= 1 then
            local base = self:GetConsumptionPerSecondEnergy() or 0
            -- v11 : option de lobby « energie des relais » (x0,5 a x4)
            local mult = Mgr.GetUpkeep and Mgr.GetUpkeep() or 1
            if mult ~= 1 or (self.SNFlowEnergy or 0) > 0 then
                self:SetConsumptionPerSecondEnergy(base * mult + (self.SNFlowEnergy or 0))
            end
        end
    end,
}
