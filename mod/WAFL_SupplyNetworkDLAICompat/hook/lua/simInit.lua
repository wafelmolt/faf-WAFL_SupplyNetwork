--------------------------------------------------------------------------------
-- SupplyNetwork DLAI Compat - hook de /lua/simInit.lua
-- v22 : fusion de EvolvingCap DLAI Compat (Centre et paliers : CapAI.lua) et de
-- SupplyNetwork DLAI Compat (relais : SupplyAI.lua), comme leurs mods racine.
-- Aucun hook sur les fichiers de DLAI : pas de conflit avec DarkLegacyAI Patch.
--------------------------------------------------------------------------------
do
    -- les IA M28/DLAI ne sont plus exemptees du cap : elles jouent avec les paliers
    rawset(_G, 'EVC_AIManaged', function(brain) return brain.M28AI == true end)

    local SNAI_OldBeginSession = BeginSession
    function BeginSession()
        SNAI_OldBeginSession()
        ForkThread(function()
            WaitSeconds(5) -- apres le demarrage de Supply Network (cap) et de M28
            import('/mods/WAFL_SupplyNetworkDLAICompat/lua/CapAI.lua').Start()
            WaitSeconds(1) -- le Centre d'abord, puis les relais
            import('/mods/WAFL_SupplyNetworkDLAICompat/lua/SupplyAI.lua').Start()
        end)
    end
end
