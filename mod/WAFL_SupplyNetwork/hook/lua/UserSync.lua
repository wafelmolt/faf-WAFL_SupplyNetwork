--------------------------------------------------------------------------------
-- Supply Network - hook de /lua/UserSync.lua (UI)
--------------------------------------------------------------------------------
do
    local SN_OnSync = OnSync
    local SN_Warned = false
    function OnSync()
        SN_OnSync()
        if Sync.SupplyNetwork == nil or SN_Warned then return end
        local ok, err = pcall(function()
            import('/mods/WAFL_SupplyNetwork/lua/ui/SupplyUI.lua').OnSync(Sync.SupplyNetwork)
        end)
        if not ok then
            SN_Warned = true
            WARN('[Supply] affichage desactive : ' .. tostring(err))
        end
    end
end

--------------------------------------------------------------------------------
-- Evolving Unit Cap - hook de /lua/UserSync.lua (UI)
-- Transmet l'etat d'alimentation du Centre a la barre de compte a rebours.
--------------------------------------------------------------------------------
do
    local EVC_OnSync = OnSync
    local EVC_Warned = false
    function OnSync()
        EVC_OnSync()
        if Sync.EvolvingCap == nil or EVC_Warned then return end
        local ok, err = pcall(function()
            import('/mods/WAFL_SupplyNetwork/lua/ui/CountdownBar.lua').OnSync(Sync.EvolvingCap)
        end)
        if not ok then
            EVC_Warned = true
            WARN('[EvolvingCap] barre de compte a rebours desactivee : ' .. tostring(err))
        end
    end
end
