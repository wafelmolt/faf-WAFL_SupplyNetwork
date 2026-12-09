--------------------------------------------------------------------------------
-- Evolving Unit Cap - barre de compte a rebours (UI, joueur local seulement)
--   countdown : penurie d'energie, temps restant avant coupure du Centre
--   offline   : Centre hors ligne, energie toujours insuffisante
--   recover   : energie revenue, temps restant avant remise en ligne
--------------------------------------------------------------------------------
local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Bitmap = import('/lua/maui/bitmap.lua').Bitmap
local UIUtil = import('/lua/ui/uiutil.lua')

local BAR_W, BAR_H = 320, 12
local COLORS = { countdown = 'ffe08a1e', offline = 'ffc02020', recover = 'ff3cc040' }

local ui = nil
local state = nil       -- dernier etat recu pour l'armee locale
local stamp = 0         -- GetGameTimeSeconds() de reception, pour lisser le decompte

local function Build()
    local root = GetFrame(0)
    local bg = Bitmap(root)
    bg:SetSolidColor('cc0a0c14')
    LayoutHelpers.SetDimensions(bg, BAR_W + 20, BAR_H + 34)
    LayoutHelpers.AtHorizontalCenterIn(bg, root)
    LayoutHelpers.AtTopIn(bg, root, 110)
    LayoutHelpers.DepthOverParent(bg, root, 200)
    bg:DisableHitTest()

    local title = UIUtil.CreateText(bg, '', 13, UIUtil.bodyFont, true)
    LayoutHelpers.AtHorizontalCenterIn(title, bg)
    LayoutHelpers.AtTopIn(title, bg, 4)
    LayoutHelpers.DepthOverParent(title, bg, 2)
    title:DisableHitTest()

    local track = Bitmap(bg)
    track:SetSolidColor('ff1d1d32')
    LayoutHelpers.SetDimensions(track, BAR_W, BAR_H)
    LayoutHelpers.AtLeftTopIn(track, bg, 10, 24)
    LayoutHelpers.DepthOverParent(track, bg, 1)
    track:DisableHitTest()

    local fill = Bitmap(track)
    fill:SetSolidColor(COLORS.countdown)
    LayoutHelpers.SetDimensions(fill, BAR_W, BAR_H)
    LayoutHelpers.AtLeftTopIn(fill, track, 0, 0)
    LayoutHelpers.DepthOverParent(fill, track, 1)
    fill:DisableHitTest()

    ui = { bg = bg, title = title, track = track, fill = fill }

    -- decompte lisse entre deux syncs (une par seconde)
    bg:SetNeedsFrameUpdate(true)
    bg.OnFrame = function(self, delta)
        if not state then return end
        local s = state
        local frac = 0
        local left = 0
        if s.total and s.total > 0 then
            left = math.max(0, (s.left or 0) - (GetGameTimeSeconds() - stamp))
            frac = left / s.total
        end
        if s.state == 'recover' then frac = 1 - frac end
        if s.state == 'offline' then frac = 1 end
        local w = math.max(1, math.floor(track.Width() * frac + 0.5))
        fill.Width:Set(w)
        local secs = math.ceil(left)
        if s.state == 'countdown' then
            local txt = 'Centre logistique : penurie d\'energie, coupure dans ' .. secs .. ' s'
            if (s.storages or 0) > 0 then txt = txt .. ' (' .. s.storages .. ' stockage(s) d\'energie)' end
            title:SetText(txt)
        elseif s.state == 'recover' then
            title:SetText('Centre logistique : remise en ligne dans ' .. secs .. ' s')
        else
            title:SetText('Centre logistique hors ligne : energie insuffisante')
        end
    end
end

function OnSync(data)
    local army = GetFocusArmy()
    if army == nil or army < 1 then
        if ui then ui.bg:Hide() end
        return
    end
    local d = data[army]
    if d == nil then return end      -- pas de nouvelle info pour nous ce tick
    local p = d.power
    if not d.show or not p then
        state = nil
        if ui then ui.bg:Hide() end
        return
    end
    if not ui then Build() end
    -- nouvel etat ou decompte recale par le sim
    if not (state and state.state == p.state and state.left == p.left) then
        stamp = GetGameTimeSeconds()
    end
    state = p
    ui.fill:SetSolidColor(COLORS[p.state] or COLORS.countdown)
    ui.bg:Show()
end
