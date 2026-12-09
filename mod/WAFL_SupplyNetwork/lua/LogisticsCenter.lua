--------------------------------------------------------------------------------
-- Evolving Unit Cap - classe commune a tous les paliers du Centre logistique
--   * entretien en energie (blueprint) ; les generateurs adjacents le reduisent
--     via le systeme d'adjacence normal de FAF
--   * stockages de masse adjacents : vitesse d'amelioration +X % chacun
--     (meme cout total, donc plus de masse/s)
--------------------------------------------------------------------------------
local StructureUnit = import('/lua/defaultunits.lua').StructureUnit
local Cap = import('/mods/WAFL_SupplyNetwork/lua/CapManager.lua')
local Config = import('/mods/WAFL_SupplyNetwork/lua/CapConfig.lua').Config
local EffectTemplate = import('/lua/effecttemplates.lua')

-- effets ponctuels (pas d'emetteurs en boucle), mis a l'echelle du palier
local DEATH_FX = {
    { 'ExplosionEffectsLrg02', 1.0 },
    { 'ConcussionRingLrg01', 1.0 },
    { 'ACommanderOverchargeHit01', 1.6 },
    { 'CCommanderOverchargeHit01', 1.6 },
    { 'CloudFlareEffects01', 0.5 },
}

LogisticsCenter = ClassUnit(StructureUnit) {
    OnCreate = function(self)
        StructureUnit.OnCreate(self)
        self.EVCStorages = {}
        self.EVCEStorages = {}
        -- un seul Centre par joueur : un second palier 1 pose par un
        -- ingenieur (ordres simultanes) est supprime aussitot
        if Cap.IsDuplicate(self) then
            WARN('[EvolvingCap] second Centre logistique refuse (armee ' .. self:GetArmy() .. ')')
            self:ForkThread(function(u) WaitTicks(1) if not u.Dead then u:Destroy() end end)
            return
        end
        Cap.OnBuildingChanged(self)
    end,

    OnStopBeingBuilt = function(self, builder, layer)
        StructureUnit.OnStopBeingBuilt(self, builder, layer)
        -- le premier instant apres la fin (upgrade) l'entretien n'est pas encore
        -- facture : on ne juge l'alimentation qu'apres 2 s (flash de la barre)
        self.EVCReadyAt = GetGameTimeSeconds() + 2
        self:SetMaintenanceConsumptionActive()
        self:UpdateStorageBonus()
        Cap.OnBuildingChanged(self)
    end,

    -- Effondrement energetique : flash, onde de choc et decharges d'overcharge
    -- en couronne. Les degats viennent de la DeathWeapon du blueprint.
    PlayEVCDeathFx = function(self)
        local bp = self:GetBlueprint()
        local lv = bp.EvolvingCap.Level or 1
        local radius = 14
        for _, w in bp.Weapon or {} do
            if w.Label == 'DeathWeapon' then radius = w.DamageRadius or radius end
        end
        local army = self:GetArmy()
        local s = radius / 10
        CreateLightParticle(self, -1, army, radius * 2.5, 30, 'glow_03', 'ramp_antimatter_02')
        for _, fx in DEATH_FX do
            for _, e in EffectTemplate[fx[1]] or {} do
                CreateEmitterAtEntity(self, army, e):ScaleEmitter(s * fx[2])
            end
        end
        -- decharges autour du batiment : plus nombreuses aux hauts paliers
        local n = 4 + lv
        for k = 1, n do
            local a = (k / n) * 2 * math.pi
            local d = radius * 0.45
            for _, e in EffectTemplate.ACommanderOverchargeHit01 do
                CreateEmitterAtEntity(self, army, e):OffsetEmitter(d * math.cos(a), 0.5, d * math.sin(a)):ScaleEmitter(0.8 + lv * 0.08)
            end
        end
        self:ShakeCamera(radius * 4, 2 + lv * 0.3, 0.5, 2)
    end,

    OnKilled = function(self, instigator, type, overkillRatio)
        if not self.EVCGone and self:GetFractionComplete() >= 1 then
            local ok, err = pcall(self.PlayEVCDeathFx, self)
            if not ok then WARN('[EvolvingCap] effets de destruction : ' .. tostring(err)) end
        end
        StructureUnit.OnKilled(self, instigator, type, overkillRatio)
    end,

    OnDestroy = function(self)
        self.EVCGone = true  -- plus de logs de stockages (upgrade / mort)
        Cap.OnBuildingChanged(self)
        StructureUnit.OnDestroy(self)
    end,

    -- vrai si l'entretien en energie est paye (pas de penurie)
    IsPowered = function(self)
        if self.EVCReadyAt and GetGameTimeSeconds() < self.EVCReadyAt then return true end
        if self:GetFractionComplete() < 1 then return false end
        -- v26 : on ne regarde QUE l'energie de l'armee. GetResourceConsumed()
        -- melange masse et energie : pendant une amelioration a court de masse
        -- il tombait sous le seuil et coupait le Centre alors que la reserve
        -- d'energie etait pleine (capture Azkite : 110 066 / 110 100 E, 0 masse).
        local brain = self:GetAIBrain()
        if brain:GetEconomyStored('ENERGY') > 1 then return true end
        return brain:GetEconomyIncome('ENERGY') >= brain:GetEconomyRequested('ENERGY') * Config.PoweredThreshold
    end,

    ----------------------------------------------------------------------------
    -- Stockages de masse adjacents
    ----------------------------------------------------------------------------
    UpdateStorageBonus = function(self)
        local n = 0
        for id, u in self.EVCStorages do
            if u.Dead then self.EVCStorages[id] = nil else n = n + 1 end
        end
        n = math.min(n, Config.StorageMaxCount)
        local base = self:GetBlueprint().Economy.BuildRate or 1
        self:SetBuildRate(base * (1 + Config.StorageBuildRateBonus * n))
        if n ~= self.EVCStorageCount and not self.EVCGone then
            self.EVCStorageCount = n
            LOG('[EvolvingCap] armee ' .. self:GetArmy() .. ' : ' .. n .. ' stockage(s) de masse adjacent(s), vitesse d\'amelioration x'
                .. (1 + Config.StorageBuildRateBonus * n))
        end
    end,

    -- stockages d'energie adjacents : allongent le delai avant coupure
    UpdateEnergyStorages = function(self)
        local n = 0
        for id, u in self.EVCEStorages do
            if u.Dead then self.EVCEStorages[id] = nil else n = n + 1 end
        end
        if n ~= self.EVCEStorageCount and not self.EVCGone then
            self.EVCEStorageCount = n
            local m = math.min(n, Config.EnergyStorageMaxCount)
            LOG('[EvolvingCap] armee ' .. self:GetArmy() .. ' : ' .. n .. ' stockage(s) d\'energie adjacent(s), delai avant coupure '
                .. (Config.UnpoweredChecks + Config.EnergyStorageGraceBonus * m) .. ' s')
        end
    end,

    OnAdjacentTo = function(self, adjacentUnit, triggerUnit)
        StructureUnit.OnAdjacentTo(self, adjacentUnit, triggerUnit)
        if EntityCategoryContains(categories.ENERGYSTORAGE, adjacentUnit)
           and adjacentUnit:GetArmy() == self:GetArmy() then
            self.EVCEStorages[adjacentUnit:GetEntityId()] = adjacentUnit
            self:UpdateEnergyStorages()
        end
        if EntityCategoryContains(categories.MASSSTORAGE, adjacentUnit)
           and adjacentUnit:GetArmy() == self:GetArmy() then
            self.EVCStorages[adjacentUnit:GetEntityId()] = adjacentUnit
            self:UpdateStorageBonus()
        end
    end,

    OnNotAdjacentTo = function(self, adjacentUnit)
        if self.EVCEStorages[adjacentUnit:GetEntityId()] then
            self.EVCEStorages[adjacentUnit:GetEntityId()] = nil
            self:UpdateEnergyStorages()
        end
        if self.EVCStorages[adjacentUnit:GetEntityId()] then
            self.EVCStorages[adjacentUnit:GetEntityId()] = nil
            self:UpdateStorageBonus()
        end
        StructureUnit.OnNotAdjacentTo(self, adjacentUnit)
    end,
}
