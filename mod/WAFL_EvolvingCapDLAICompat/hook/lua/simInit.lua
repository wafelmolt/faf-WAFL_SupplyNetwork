--------------------------------------------------------------------------------
-- EvolvingCap DLAI Compat - hook de /lua/simInit.lua
-- Aucun hook sur les fichiers de DLAI : pas de conflit avec DarkLegacyAIPatch.
--------------------------------------------------------------------------------
do
    -- les IA M28/DLAI ne sont plus exemptees : elles jouent avec les paliers
    rawset(_G, 'EVC_AIManaged', function(brain) return brain.M28AI == true end)

    local EVCAI_OldBeginSession = BeginSession
    function BeginSession()
        EVCAI_OldBeginSession()
        ForkThread(function()
            WaitSeconds(5) -- apres le demarrage de Supply Network (cap) et de M28
            import('/mods/WAFL_EvolvingCapDLAICompat/lua/AIManager.lua').Start()
        end)
    end
end
