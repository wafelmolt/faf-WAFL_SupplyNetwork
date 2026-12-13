--------------------------------------------------------------------------------
-- Supply Network - jauge de batterie dessinee en UI (joueur local, aucun effet sim)
-- La barre de construction du moteur masque la jauge de carburant des unites qui
-- travaillent (ingenieurs, ACU, SACU, usines). Le sim publie (id, ratio 0-1) pour
-- les unites au travail (SupplyManager.PublishGauge) ; on dessine une petite barre
-- sous la barre de construction. Lua 5.0 : pas de '#', pas de '%'.
--------------------------------------------------------------------------------
local Bitmap = import('/lua/maui/bitmap.lua').Bitmap

local WIDTH, HEIGHT = 34, 4     -- pixels
local DROP = 12                 -- decalage sous le point de projection (pixels)
local LIFT = 0.5                -- hauteur ajoutee au-dessus du pied (unites monde)

local gauges = {}               -- { {id, ratio}, ... } dernier etat recu
local pool = {}                 -- { bg = Bitmap, fill = Bitmap }
local installed = nil           -- nil = pas essaye, false = indisponible, true = actif

-- phases (13/12) : bleu 100-50 %, jaune 50-31 %, orange (critique) 31-10 %,
-- rouge < 10 % (epuise : palier de vitesse a 0,1)
local function Color(r)
    if r < 0.10 then return 'ffe04040' end
    if r < 0.31 then return 'ffe08030' end
    if r < 0.5 then return 'ffe0c040' end
    return 'ff40c8e0'
end

local function NewSlot(view)
    local s = { bg = Bitmap(view), fill = Bitmap(view) }
    s.bg:SetSolidColor('cc000000')
    s.bg.Width:Set(WIDTH + 2)
    s.bg.Height:Set(HEIGHT + 2)
    s.fill.Height:Set(HEIGHT)
    s.bg:DisableHitTest()
    s.fill:DisableHitTest()
    table.insert(pool, s)
    return s
end

local function HideFrom(k)
    for i = k, table.getn(pool) do
        pool[i].bg:Hide()
        pool[i].fill:Hide()
    end
end

local function Render(view)
    local n = 0
    for _, g in ipairs(gauges) do
        local u = GetUnitById(g[1])
        if u then
            local pos = u:GetPosition()
            local sy = (u:GetBlueprint().SizeY or 1) + LIFT
            local sc = view:Project(Vector(pos[1], pos[2] + sy, pos[3]))
            if sc then
                n = n + 1
                local s = pool[n] or NewSlot(view)
                local x = math.floor(sc[1] - WIDTH / 2)
                local y = math.floor(sc[2] + DROP)
                s.bg.Left:Set(x - 1)
                s.bg.Top:Set(y - 1)
                s.fill.Left:Set(x)
                s.fill.Top:Set(y)
                s.fill.Width:Set(math.max(1, math.floor(WIDTH * g[2])))
                s.fill:SetSolidColor(Color(g[2]))
                s.bg:Show()
                s.fill:Show()
            end
        end
    end
    HideFrom(n + 1)
end

local function Install()
    installed = false
    local ok, err = pcall(function()
        local view = import('/lua/ui/game/worldview.lua').viewLeft
        if not view then error('vue principale introuvable') end
        local prev = view.OnRenderWorld
        view:SetCustomRender(true)
        view.OnRenderWorld = function(self, delta)
            if prev then prev(self, delta) end
            if not self.SNBarsOff then
                local ok2, e2 = pcall(Render, self)
                if not ok2 then
                    self.SNBarsOff = true
                    WARN('[Supply] jauges de batterie desactivees : ' .. tostring(e2))
                end
            end
        end
    end)
    if ok then
        installed = true
        LOG('[Supply] jauges de batterie UI actives')
    else
        WARN('[Supply] jauges de batterie indisponibles : ' .. tostring(err))
    end
end

-- list = Sync.SupplyNetwork[armee].gauges
function OnSync(list)
    gauges = list or {}
    if installed == nil then Install() end
end
