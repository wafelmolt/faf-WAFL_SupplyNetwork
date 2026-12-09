--------------------------------------------------------------------------------
-- Supply Network - hook de /lua/simInit.lua
-- v23 : mod fusionne avec Evolving Unit Cap. Deux modes, chacun avec son switch
-- de lobby (defaut : actifs) : cap evolutif (EUC_Enabled), ravitaillement
-- (SN_Enabled, lu par SupplyManager). Le Centre logistique existe dans les deux cas.
--------------------------------------------------------------------------------
do
    local SN_OldBeginSession = BeginSession
    function BeginSession()
        SN_OldBeginSession()
        -- apres les autres BeginSession (Dark Legacy met 1 000 000) : on
        -- applique le cap de depart ensuite, le watchdog corrige le reste
        ForkThread(function()
            WaitTicks(1)
            local capOn = (ScenarioInfo.Options or {}).EUC_Enabled ~= 'off'
            import('/mods/WAFL_SupplyNetwork/lua/CapManager.lua').Start(capOn)
            WaitTicks(1)  -- le ravitaillement lit l'etat du Centre
            import('/mods/WAFL_SupplyNetwork/lua/SupplyManager.lua').Start()
        end)
    end
end
