--------------------------------------------------------------------------------
-- Supply Network - affichage (UI, joueur local seulement, aucun effet sim)
--   * bandeau « N unites hors ravitaillement » (sous la barre du Centre)
--   * anneaux de portee : relais / Centre selectionnes, et tout le reseau
--     pendant la pose d'un relais (vert = relie, rouge = isole / hors ligne)
--------------------------------------------------------------------------------
local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Bitmap = import('/lua/maui/bitmap.lua').Bitmap
local UIUtil = import('/lua/ui/uiutil.lua')

local GREEN, RED, WHITE = 'ff40e040', 'ffe04040', 'ccffffff'

local ui = nil
local data = nil        -- dernier etat de l'armee locale
local ringsOk = nil     -- nil = pas encore essaye, false = indisponible

local function BuildBanner()
    local root = GetFrame(0)
    local bg = Bitmap(root)
    bg:SetSolidColor('cc0a0c14')
    LayoutHelpers.SetDimensions(bg, 420, 22)
    LayoutHelpers.AtHorizontalCenterIn(bg, root)
    LayoutHelpers.AtTopIn(bg, root, 162)
    LayoutHelpers.DepthOverParent(bg, root, 200)
    bg:DisableHitTest()
    local txt = UIUtil.CreateText(bg, '', 13, UIUtil.bodyFont, true)
    LayoutHelpers.AtCenterIn(txt, bg)
    LayoutHelpers.DepthOverParent(txt, bg, 2)
    txt:DisableHitTest()
    ui = { bg = bg, txt = txt }
    bg:Hide()
end

local function UpdateBanner()
    if not ui then BuildBanner() end
    local d = data
    if not d then ui.bg:Hide() return end
    local s = nil
    if (d.grace or 0) > 0 then
        s = 'Ravitaillement : delai de grace, ' .. math.ceil(d.grace / 60) .. ' min restante(s)'
    elseif (d.out or 0) > 0 or (d.low or 0) > 0 then
        s = 'Ravitaillement : ' .. d.out .. ' unite(s) hors reseau, ' .. d.low .. ' sous 50 %'
        if (d.dry or 0) > 0 then s = s .. ', ' .. d.dry .. ' epuisee(s)' end
        if not d.centre then s = s .. ' - Centre absent ou hors ligne' end
    end
    if s then
        ui.txt:SetText(s)
        ui.txt:SetColor((d.dry or 0) > 0 and RED or WHITE)
        ui.bg:Show()
    else
        ui.bg:Hide()
    end
end

--------------------------------------------------------------------------------
-- Anneaux (UI_DrawCircle de FAF, sinon desactive avec un avertissement)
--------------------------------------------------------------------------------
local function RelayBlueprint(id)
    local bp = id and __blueprints[id]
    return bp and bp.SupplyNetwork and bp
end

-- v3 : anneaux en decalques plaques au sol (UserDecal) ; cercles UI_DrawCircle
-- (a plat, flottent en hauteur) seulement si les decalques sont indisponibles
local TEX = { [GREEN] = '/mods/WAFL_SupplyNetwork/textures/ring_green.dds',
              [RED] = '/mods/WAFL_SupplyNetwork/textures/ring_red.dds',
              [WHITE] = '/mods/WAFL_SupplyNetwork/textures/ring_white.dds' }
local UserDecal = nil
local useDecals = nil
-- v5 : les decalques ne sont plus crees / detruits a chaque changement (un
-- decalque neuf s'affiche une image en carre noir avant sa texture). Reserve
-- par couleur, creee au demarrage hors de la carte ; les decalques inutilises
-- sont ranges hors de la carte et tout petits.
local PREALLOC = 24
local pools = {}       -- [couleur] = { decalques }
local used = {}        -- [couleur] = nombre utilise a cette image
local cursor = nil
-- v7 : la v6 rangeait les decalques HORS de la carte (-10000) : crash moteur
-- au lancement (game_28199193). On les range au centre de la carte, minuscules.
local HIDE = nil
local HIDE_SCALE = 1
local function HidePos()
    if not HIDE then
        local sz = (SessionGetScenarioInfo() or {}).size or { 512, 512 }
        local x, z = (sz[1] or 512) / 2, (sz[2] or 512) / 2
        HIDE = Vector(x, 0, z)
    end
    return HIDE
end

local function NewDecal(color)
    local dcl = UserDecal()
    dcl:SetTexture(TEX[color])
    dcl:SetScale({ HIDE_SCALE, 1, HIDE_SCALE })
    dcl:SetPosition(HidePos())
    dcl.SNKey = nil
    return dcl
end

local function Place(dcl, x, y, z, r)
    local key = math.floor(x * 4) .. ',' .. math.floor(z * 4) .. ',' .. r
    if dcl.SNKey == key then return end
    dcl.SNKey = key
    dcl:SetScale({ 2 * r, 1, 2 * r })
    dcl:SetPosition(Vector(x, y, z))
end

local function Hide(dcl)
    if dcl.SNKey == nil then return end
    dcl.SNKey = nil
    dcl:SetScale({ HIDE_SCALE, 1, HIDE_SCALE })
    dcl:SetPosition(HidePos())
end

local function Prealloc()
    for _, color in ipairs({ GREEN, RED }) do
        pools[color] = {}
        for k = 1, PREALLOC do table.insert(pools[color], NewDecal(color)) end
    end
    cursor = NewDecal(WHITE)
end

local function ClearPool()
    for _, list in pools do for _, dcl in ipairs(list) do pcall(function() dcl:Destroy() end) end end
    pools = {}
    if cursor then pcall(function() cursor:Destroy() end) cursor = nil end
end

local function Draw(x, y, z, r, color)
    UI_DrawCircle(Vector(x, y, z), r, color)
end

local function Wanted(d, showAll, showAcu, live)
    local list = {}
    if showAll and d and d.nodes then
        for _, n in ipairs(d.nodes) do table.insert(list, { n[1], n[2], n[3], n[4], (n[5] == 1) and GREEN or RED }) end
    end
    if showAcu and d and d.acu then
        -- v11 : position de l'ACU lue a chaque image (la synchro du sim n'arrive
        -- qu'une fois par seconde : l'anneau sautait pendant les deplacements)
        for _, n in ipairs(d.acu) do
            local p = n[7] and live[tostring(n[7])]
            if p then
                table.insert(list, { p[1], p[2], p[3], n[4], (n[5] == 1) and GREEN or RED })
            else
                table.insert(list, { n[1], n[2], n[3], n[4], (n[5] == 1) and GREEN or RED })
            end
        end
    end
    return list
end

local function Render()
    local d = data
    local placing = nil
    local ok, cm = pcall(function() return import('/lua/ui/game/commandmode.lua').GetCommandMode() end)
    if ok and cm and cm[1] == 'build' and cm[2] then placing = RelayBlueprint(cm[2].name) end

    local showAll, showAcu = placing ~= nil, false
    local live = {}
    for _, u in ipairs(GetSelectedUnits() or {}) do
        local bp = u:GetBlueprint()
        if bp.SupplyNetwork or bp.EvolvingCap then showAll = true end
        local cats = bp.CategoriesHash or {}
        if cats.COMMAND or cats.SUBCOMMANDER then
            showAcu = true
            local okP, pos = pcall(u.GetPosition, u)
            if okP and pos then live[tostring(u:GetEntityId())] = pos end
        end
    end
    local list = Wanted(d, showAll, showAcu, live)
    local m = placing and GetMouseWorldPos()

    if useDecals then
        local n = { [GREEN] = 0, [RED] = 0 }
        for _, w in ipairs(list) do
            local color = w[5]
            local pool = pools[color]
            n[color] = n[color] + 1
            if not pool[n[color]] then table.insert(pool, NewDecal(color)) end
            Place(pool[n[color]], w[1], w[2], w[3], w[4])
        end
        for color, pool in pools do
            for k = n[color] + 1, table.getn(pool) do Hide(pool[k]) end
        end
        if m then
            Place(cursor, m[1], m[2], m[3], placing.SupplyNetwork.Radius or 35)
        else
            Hide(cursor)
        end
    else
        for _, w in ipairs(list) do Draw(w[1], w[2], w[3], w[4], w[5]) end
        if m then Draw(m[1], m[2], m[3], placing.SupplyNetwork.Radius or 35, WHITE) end
    end
end

local function InstallRings()
    ringsOk = false
    local okD = pcall(function()
        UserDecal = import('/lua/user/userdecal.lua').UserDecal
    end)
    useDecals = okD and UserDecal ~= nil
        and import('/mods/WAFL_SupplyNetwork/lua/SupplyConfig.lua').Config.RingMode == 'decals'
    if useDecals then LOG('[Supply] creation des anneaux (decalques)') end
    if useDecals and not pcall(Prealloc) then
        useDecals = false
        pcall(ClearPool)
    end
    if not useDecals and not rawget(_G, 'UI_DrawCircle') then
        WARN('[Supply] ni decalques ni UI_DrawCircle : pas d\'anneaux de portee')
        return
    end
    local ok, err = pcall(function()
        local view = import('/lua/ui/game/worldview.lua').viewLeft
        if not view then error('vue principale introuvable') end
        local prev = view.OnRenderWorld
        view:SetCustomRender(true)
        view.OnRenderWorld = function(self, delta)
            if prev then prev(self, delta) end
            local ok2, e2 = pcall(Render)
            if not ok2 then
                if useDecals then
                    -- decalques refuses : repli sur les cercles
                    useDecals = false
                    pcall(ClearPool)
                    WARN('[Supply] decalques indisponibles, repli sur les cercles : ' .. tostring(e2))
                elseif not self.SNWarned then
                    self.SNWarned = true
                    WARN('[Supply] anneaux : ' .. tostring(e2))
                end
            end
        end
    end)
    if ok then
        ringsOk = true
        LOG('[Supply] anneaux de portee actifs (' .. (useDecals and 'decalques au sol' or 'cercles UI_DrawCircle') .. ')')
    else
        WARN('[Supply] anneaux de portee desactives : ' .. tostring(err))
    end
end

function OnSync(all)
    local army = GetFocusArmy()
    if army == nil or army < 1 then
        if ui then ui.bg:Hide() end
        return
    end
    local d = all[army]
    if d == nil then return end
    data = d
    pcall(function()
        import('/mods/WAFL_SupplyNetwork/lua/ui/BatteryBars.lua').OnSync(d.gauges)
    end)
    if ringsOk == nil then
        if import('/mods/WAFL_SupplyNetwork/lua/SupplyConfig.lua').Config.RingMode ~= 'off' then InstallRings() else ringsOk = false end
    end
    UpdateBanner()
end
