--------------------------------------------------------------------------------
-- SupplyNetwork DLAI Compat - hook de /lua/simInit.lua
-- Aucun hook sur les fichiers de DLAI : pas de conflit avec DarkLegacyAIPatch.
--------------------------------------------------------------------------------
do
    local SNAI_OldBeginSession = BeginSession
    function BeginSession()
        SNAI_OldBeginSession()
        ForkThread(function()
            WaitSeconds(6) -- apres Supply Network, M28 et EvolvingCap DLAI Compat
            import('/mods/WAFL_SupplyNetworkDLAICompat/lua/AIManager.lua').Start()
        end)
    end
end
