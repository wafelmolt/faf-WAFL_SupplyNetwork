--------------------------------------------------------------------------------
-- Supply Network - hook de /lua/system/Blueprints.lua
-- Nos blueprints ne decrivent que le gameplay. Modele 3D et champs manquants
-- (sons, selection, empreinte...) : SupplyNetwork.Model (v12 : structure
-- civile de la faction pour les relais terrestres, sonar pour les navals),
-- mis a l'echelle SupplyNetwork.Scale.
--------------------------------------------------------------------------------
do
    -- tables qu'on ne fusionne pas (sinon on herite du bouton radar, etc.)
    local KEEP = { Categories = true, ToggleCaps = true, OrderOverrides = true,
                   BuildableCategory = true, CommandCaps = true, Intel = true }

    local function Fill(dst, src)
        for k, v in src do
            if dst[k] == nil then
                dst[k] = type(v) == 'table' and table.deepcopy(v) or v
            elseif type(dst[k]) == 'table' and type(v) == 'table' and not KEEP[k] then
                Fill(dst[k], v)
            end
        end
    end

    local SN_OldModBlueprints = ModBlueprints
    function ModBlueprints(all_bps)
        SN_OldModBlueprints(all_bps)
        local ids = {}
        for id, bp in all_bps.Unit do
            if type(id) == 'string' and bp.SupplyNetwork then table.insert(ids, id) end
        end
        table.sort(ids)
        for _, id in ids do
            local bp = all_bps.Unit[id]
            local model = all_bps.Unit[bp.SupplyNetwork.Model]
            if model then
                -- v2 : le chargeur FAF a deja cree un Display vide pour nos
                -- relais (ExtractMeshBlueprint, avant ModBlueprints) avec un
                -- MeshBlueprint deduit de notre dossier, qui n'existe pas :
                -- pas d'apercu de pose et crash du moteur au clic (v1). On
                -- remplace donc tout le Display par celui du modele.
                bp.Display = table.deepcopy(model.Display)
                Fill(bp, model)
                bp.Display.Abilities = { 'Relais logistique' }
                -- v13 : pas de grande plaque de sol (tarmac 12,8 du centre de controle UEF)
                if not bp.SupplyNetwork.Naval then bp.Display.Tarmacs = nil end
                -- v12 : modele civil commun aux tiers, taille selon le tier
                local k = bp.SupplyNetwork.Scale or 1
                if k ~= 1 then
                    bp.Display.UniformScale = (bp.Display.UniformScale or 1) * k
                    for _, f in { 'SizeX', 'SizeY', 'SizeZ', 'SelectionSizeX', 'SelectionSizeZ', 'LifeBarSize', 'LifeBarOffset' } do
                        if type(bp[f]) == 'number' then bp[f] = bp[f] * k end
                    end
                end
                bp.Intel.ShowIntelOnSelect = false
                bp.CategoriesHash = {}
                for _, c in bp.Categories do bp.CategoriesHash[c] = true end
                -- diagnostic (v2) : pas d'apercu de pose + crash au clic en v1
                local ph, d, g = bp.Physics or {}, bp.Display or {}, bp.General or {}
                local layers = {}
                for l, v in ph.BuildOnLayerCaps or {} do if v then table.insert(layers, l) end end
                local lod = d.Mesh and d.Mesh.LODs and d.Mesh.LODs[1]
                LOG('[Supply] diag ' .. id .. ' : mesh=' .. tostring(d.MeshBlueprint)
                    .. ' lod0=' .. tostring(lod and lod.MeshName)
                    .. ' placeholder=' .. tostring(d.PlaceholderMeshName)
                    .. ' footprint=' .. tostring(bp.Footprint and bp.Footprint.SizeX) .. 'x' .. tostring(bp.Footprint and bp.Footprint.SizeZ)
                    .. ' skirt=' .. tostring(ph.SkirtSizeX) .. ' layers=' .. table.concat(layers, ',')
                    .. ' motion=' .. tostring(ph.MotionType)
                    .. ' from=' .. tostring(g.UpgradesFrom) .. ' to=' .. tostring(g.UpgradesTo)
                    .. ' source=' .. tostring(bp.Source) .. ' modele=' .. tostring(bp.SupplyNetwork.Model))
            else
                WARN('[Supply] modele ' .. tostring(bp.SupplyNetwork.Model) .. ' introuvable pour ' .. id)
            end
        end
        LOG('[Supply] ' .. table.getn(ids) .. ' relais de ravitaillement prepares')

        -- v10 : amelioration dediee « Relais de commandement » ajoutee a l'arbre
        -- de chaque ACU (3 niveaux) et ACU de soutien (2 niveaux). Icone et os
        -- d'effet repris de l'amelioration de capteurs du meme commandant.
        -- { masse, temps } ; energie = 10 x masse
        local ACU_RELAY  = { { 2000, 1200 }, { 5000, 2400 }, { 10000, 3000 } }
        local SACU_RELAY = { { 1500, 1200 }, { 4000, 2400 } }
        -- v18 : Batterie de commandement (capacite : SupplyConfig AcuBatteryByLevel)
        local ACU_BATTERY  = { { 1500, 900 }, { 4000, 1800 }, { 8000, 2400 } }
        local SACU_BATTERY = { { 1200, 900 }, { 3000, 1800 } }
        local ROMAN = { 'I', 'II', 'III' }
        local nAcu, nSacu = 0, 0
        local cids = {}
        for id, _ in pairs(all_bps.Unit) do if type(id) == 'string' then table.insert(cids, id) end end
        table.sort(cids)
        for _, id in ipairs(cids) do
            local bp = all_bps.Unit[id]
            local cmd, sub = false, false
            for _, c in ipairs(bp.Categories or {}) do
                if c == 'COMMAND' then cmd = true end
                if c == 'SUBCOMMANDER' then sub = true end
            end
            local enh = bp.Enhancements
            if (cmd or sub) and type(enh) == 'table' and enh.Slots and not enh.SNRelay1 then
                -- modele : amelioration de capteurs, sinon la premiere (ordre alphabetique)
                local names = {}
                for k, v in pairs(enh) do if k ~= 'Slots' and type(v) == 'table' and v.Icon then table.insert(names, k) end end
                table.sort(names)
                local ref = nil
                for _, k in ipairs(names) do
                    local n = string.lower(tostring(enh[k].Name or '') .. k)
                    if not ref and (string.find(n, 'sensor', 1, true) or string.find(n, 'intel', 1, true)) then ref = enh[k] end
                end
                ref = ref or (names[1] and enh[names[1]])
                local slot = (enh.Slots.Back and 'Back') or (enh.Slots.LCH and 'LCH') or 'RCH'
                if ref then
                    local costs = cmd and ACU_RELAY or SACU_RELAY
                    for k, c in ipairs(costs) do
                        enh['SNRelay' .. k] = {
                            BuildCostMass = c[1],
                            BuildCostEnergy = c[1] * 10,
                            BuildTime = c[2],
                            -- v13 : icone propre (textures/ui/common/game/<faction>-enhancements/)
                            -- et description propre (hook ui/help/unitdescription.lua) : avec
                            -- l'icone de l'amelioration de capteurs, l'infobulle reprenait
                            -- la description des capteurs
                            Icon = 'snrelay' .. k,
                            Name = 'Relais de commandement ' .. ROMAN[k],
                            Slot = slot,
                            Prerequisite = (k > 1) and ('SNRelay' .. (k - 1)) or nil,
                            UpgradeEffectBones = ref.UpgradeEffectBones and table.deepcopy(ref.UpgradeEffectBones),
                            UpgradeUnitAmbientBones = ref.UpgradeUnitAmbientBones and table.deepcopy(ref.UpgradeUnitAmbientBones),
                        }
                    end
                    -- v18 : Batterie de commandement, sur le bras d'ingenierie
                    -- (emplacement de l'amelioration d'ingenierie / de tech)
                    local bslot = nil
                    for _, k2 in ipairs(names) do
                        local n2 = string.lower(tostring(enh[k2].Name or '') .. k2)
                        if not bslot and enh[k2].Slot and (string.find(n2, 'engineering', 1, true)) then bslot = enh[k2].Slot end
                    end
                    bslot = bslot or 'LCH'
                    local bcosts = cmd and ACU_BATTERY or SACU_BATTERY
                    for k, c in ipairs(bcosts) do
                        enh['SNBattery' .. k] = {
                            BuildCostMass = c[1],
                            BuildCostEnergy = c[1] * 10,
                            BuildTime = c[2],
                            Icon = 'snbatt' .. k,
                            Name = 'Batterie de commandement ' .. ROMAN[k],
                            Slot = bslot,
                            Prerequisite = (k > 1) and ('SNBattery' .. (k - 1)) or nil,
                            UpgradeEffectBones = ref.UpgradeEffectBones and table.deepcopy(ref.UpgradeEffectBones),
                            UpgradeUnitAmbientBones = ref.UpgradeUnitAmbientBones and table.deepcopy(ref.UpgradeUnitAmbientBones),
                        }
                    end
                    if cmd then nAcu = nAcu + 1 else nSacu = nSacu + 1 end
                end
            end
        end
        LOG('[Supply] ameliorations Relais et Batterie de commandement ajoutees a ' .. nAcu .. ' ACU et ' .. nSacu .. ' ACU de soutien')

        -- Jauge de reserve : le moteur affiche une jauge de carburant sous la
        -- barre de PV des unites qui ont un FuelUseTime. On en donne un tres
        -- long (consommation moteur negligeable) aux unites mobiles soumises,
        -- et le gestionnaire y ecrit la reserve (SetFuelRatio) chaque seconde.
        -- v18 : les commandants ont une jauge (leur batterie)
        local EXEMPT = { STRUCTURE = true, AIR = true, POD = true, INSIGNIFICANTUNIT = true, SATELLITE = true }
        local n = 0
        local gids = {}
        for id, bp in all_bps.Unit do if type(id) == 'string' then table.insert(gids, id) end end
        table.sort(gids)
        for _, id in gids do
            local bp = all_bps.Unit[id]
            local mobile, skip = false, false
            for _, c in bp.Categories or {} do
                if c == 'MOBILE' then mobile = true end
                if EXEMPT[c] then skip = true end
            end
            if mobile and not skip and bp.Physics and not ((bp.Physics.FuelUseTime or 0) > 0) then
                bp.Physics.FuelUseTime = 1000000
                bp.Physics.FuelRechargeRate = 0
                bp.SNGauge = true
                n = n + 1
            end
        end
        LOG('[Supply] jauge de reserve ajoutee a ' .. n .. ' unites')
    end
end

--------------------------------------------------------------------------------
-- Evolving Unit Cap - hook de /lua/system/Blueprints.lua
-- Nos blueprints ne decrivent que le gameplay. Le modele 3D vient du plus
-- grand batiment CIVIL de la faction (choix automatique, trie par id pour
-- etre identique chez tous les joueurs), agrandi a l'empreinte du Centre.
-- Les champs manquants (sons, selection, icone...) viennent du radar T1 de
-- la faction, qui sert aussi de modele de secours.
--------------------------------------------------------------------------------
do
    -- tables qu'on ne fusionne pas (sinon on herite du bouton radar, etc.)
    local KEEP = { Categories = true, ToggleCaps = true, OrderOverrides = true,
                   BuildableCategory = true, CommandCaps = true, Display = true, Weapon = true }

    local NOT_FROM_RADAR = { Mesh = true, MeshBlueprint = true, MeshBlueprintWrecked = true,
                             UniformScale = true, LoopingAnimation = true, IdleEffects = true }

    local function Fill(dst, src)
        for k, v in src do
            if dst[k] == nil then
                dst[k] = type(v) == 'table' and table.deepcopy(v) or v
            elseif type(dst[k]) == 'table' and type(v) == 'table' and not KEEP[k] then
                Fill(dst[k], v)
            end
        end
    end

    local function Has(bp, cat)
        for _, c in bp.Categories or {} do if c == cat then return true end end
        return false
    end

    -- modele prefere par faction : mots cherches dans le nom des batiments
    -- (civils ou de campagne). Wafèlmolt : Quantum Jammer pour les Seraphim.
    -- Le Quantum Jammer n'existe que dans les fichiers de sa mission (absent
    -- en escarmouche). Choix fixe par identifiant, modifiable ici :
    --   xsc1101 residential, xsc1201 science facility, xsc1301 administrative,
    --   xsc1401 research station, xsc1501 manufacturing, xsc1601 hydroponics,
    --   xsc1901 quantum rift archway, xsc1902 network node, xsc2201 rift support
    -- xrc1101 = « jamming array » de la mission 4 Meltdown (M2_Seraph_Jammer
    -- dans X1CA_Coop_004_save.lua), unite du jeu de base malgre son prefixe Cybran
    -- v19 : modeles figes avec Wafèlmolt (30/11)
    --   UEF      xec1301 : QG de la Coalition, Fort Clarke (mission 1 Black Day)
    --   AEON     xac2101 : palais de la princesse Burke (mission 3 Red Flag)
    --   CYBRAN   urc1901 : QAI Mainframe
    --   SERAPHIM xrc1101 : jammer de Meltdown (mission 4)
    local FIXED = { UEF = 'xec1301', AEON = 'xac2101', CYBRAN = 'urc1901', SERAPHIM = 'xrc1101' }
    -- correction d'echelle par modele : certains maillages debordent largement
    -- de leur empreinte d'origine. xec1301 : 196 unites de long x 0.03 = 5.9
    -- pour une empreinte de 3 -> 13.7 de long en 7x7 (v20, trop grand). On le
    -- ramene a ~9.5 de long, dans la zone au sol de 10.
    -- xac2101 (palais de Burke) : capture v24 de Wafèlmolt, anneau d'environ 17
    -- de diametre a l'echelle 0.77 -> ramene a ~9.5 (x0.55)
    -- xrc1101 (Seraphim) : -15 % (trop grand face aux autres factions)
    local SCALE_FIX = { xec1301 = 0.69, xac2101 = 0.55, xrc1101 = 0.85 }
    local PREFERRED = { SERAPHIM = { 'quantum jammer' } }
    -- modeles dont la dalle (Display.Tarmacs) pointe vers une texture absente
    -- en escarmouche : dalle rouge et noire sous le Centre Seraphim (xrc1101,
    -- unite de mission). On la retire, sans la reprendre au radar.
    local NO_TARMAC = { xrc1101 = true }

    local function NameOf(bp)
        local n = (bp.General and bp.General.UnitName) or bp.Description or ''
        n = string.gsub(tostring(n), '<LOC [^>]*>', '')
        local d = string.gsub(tostring(bp.Description or ''), '<LOC [^>]*>', '')
        return string.lower(n .. ' / ' .. d)
    end

    -- batiments non jouables (civils, campagne) d'une faction, avec un modele
    local function Candidates(all_bps, faction)
        local ids = {}
        for id, bp in all_bps.Unit do
            if type(id) == 'string' and not bp.EvolvingCap and bp.Display and bp.Display.MeshBlueprint
               and Has(bp, 'STRUCTURE') and Has(bp, faction) and not Has(bp, 'WALL')
               and (Has(bp, 'CIVILIAN') or Has(bp, 'OPERATION') or string.sub(id, 1, 2) == 'op') then
                table.insert(ids, id)
            end
        end
        table.sort(ids)
        return ids
    end

    local function PickPreferred(all_bps, faction)
        local fixed = FIXED[faction]
        if fixed and all_bps.Unit[fixed] and all_bps.Unit[fixed].Display then return fixed end
        local words = PREFERRED[faction]
        if not words then return nil end
        local ids = Candidates(all_bps, faction)
        for _, id in ids do
            LOG('[EvolvingCap] candidat ' .. faction .. ' : ' .. id .. ' = ' .. NameOf(all_bps.Unit[id]))
        end
        -- aussi hors civils : tout batiment de la faction dont le nom correspond
        local all = {}
        for id, bp in all_bps.Unit do
            if type(id) == 'string' and not bp.EvolvingCap and bp.Display and bp.Display.MeshBlueprint
               and Has(bp, 'STRUCTURE') then
                table.insert(all, id)
            end
        end
        table.sort(all)
        for _, w in words do
            for _, id in all do
                if string.find(NameOf(all_bps.Unit[id]), w, 1, true) and (Has(all_bps.Unit[id], faction) or string.sub(id, 1, 2) == 'xs') then
                    return id
                end
            end
        end
        return nil
    end

    -- plus grand batiment civil avec un modele, pour une faction
    local function PickCivilian(all_bps, faction)
        local ids = {}
        for id, bp in all_bps.Unit do
            if type(id) == 'string' and not bp.EvolvingCap and bp.Display and bp.Display.MeshBlueprint
               and Has(bp, 'CIVILIAN') and Has(bp, 'STRUCTURE') and Has(bp, faction)
               and not Has(bp, 'WALL') and not Has(bp, 'DEFENSE') then
                table.insert(ids, id)
            end
        end
        table.sort(ids)
        local best, bestArea = nil, 0
        for _, id in ids do
            local f = all_bps.Unit[id].Footprint or {}
            local area = (f.SizeX or 1) * (f.SizeZ or 1)
            if area > bestArea then best, bestArea = id, area end
        end
        return best
    end

    local EVC_OldModBlueprints = ModBlueprints
    function ModBlueprints(all_bps)
        EVC_OldModBlueprints(all_bps)
        local civ = {}
        for id, bp in all_bps.Unit do
          if bp.EvolvingCap then
            local ec = bp.EvolvingCap
            if civ[ec.Faction] == nil then
                civ[ec.Faction] = PickPreferred(all_bps, ec.Faction) or PickCivilian(all_bps, ec.Faction) or false
                LOG('[EvolvingCap] modele ' .. ec.Faction .. ' : ' .. tostring(civ[ec.Faction] or ec.Fallback))
            end
            local model = all_bps.Unit[civ[ec.Faction] or ec.Fallback]
            local radar = all_bps.Unit[ec.Fallback]
            if model and radar then
                bp.Display = table.deepcopy(model.Display)
                -- mise a l'echelle de l'empreinte du Centre
                local f = model.Footprint or {}
                local s = math.max(f.SizeX or 1, f.SizeZ or 1)
                bp.Display.UniformScale = (bp.Display.UniformScale or 1) * ec.Size / s
                bp.Display.UniformScale = bp.Display.UniformScale * (SCALE_FIX[civ[ec.Faction] or ''] or 1)
                Fill(bp, radar)
                -- Display vient du batiment civil, qui n'a jamais ete pose par un
                -- joueur : il lui manque les champs de construction (fantome de
                -- placement PlaceholderMeshName...). On les prend au radar, sans
                -- toucher au modele ni aux animations.
                for k, v in radar.Display or {} do
                    if bp.Display[k] == nil and not NOT_FROM_RADAR[k] and string.sub(k, 1, 9) ~= 'Animation' then
                        bp.Display[k] = type(v) == 'table' and table.deepcopy(v) or v
                    end
                end
                if NO_TARMAC[civ[ec.Faction] or ''] then bp.Display.Tarmacs = nil end
                bp.CategoriesHash = {}
                for _, c in bp.Categories do bp.CategoriesHash[c] = true end
                -- diagnostic (palier 1 seulement) : pourquoi le Centre ne se pose pas ?
                if ec.Level == 1 then
                    local ph, d = bp.Physics or {}, bp.Display or {}
                    local layers = {}
                    for l, v in ph.BuildOnLayerCaps or {} do if v then table.insert(layers, l) end end
                    LOG('[EvolvingCap] diag ' .. id .. ' : mesh=' .. tostring(d.MeshBlueprint)
                        .. ' scale=' .. tostring(d.UniformScale)
                        .. ' footprint=' .. tostring(bp.Footprint.SizeX) .. 'x' .. tostring(bp.Footprint.SizeZ)
                        .. ' skirt=' .. tostring(ph.SkirtSizeX) .. 'x' .. tostring(ph.SkirtSizeZ)
                        .. ' layers=' .. table.concat(layers, ',')
                        .. ' motion=' .. tostring(ph.MotionType)
                        .. ' maxvar=' .. tostring(ph.MaxGroundVariation)
                        .. ' placeholder=' .. tostring(d.PlaceholderMeshName)
                        .. ' modele=' .. tostring(civ[ec.Faction] or ec.Fallback) .. ' (' .. NameOf(model) .. ')'
                        .. ' (empreinte modele ' .. tostring(f.SizeX) .. 'x' .. tostring(f.SizeZ) .. ')')
                end
            else
                WARN('[EvolvingCap] modele introuvable pour ' .. id)
            end
          end
        end
    end
end
