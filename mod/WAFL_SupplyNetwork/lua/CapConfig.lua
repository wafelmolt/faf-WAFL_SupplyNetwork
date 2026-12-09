--------------------------------------------------------------------------------
-- Evolving Unit Cap - reglages
-- Paliers, couts, entretien et points de vie : blueprints (tools/generate.py).
--------------------------------------------------------------------------------
Config = {
    SkirmishOnly = true,  -- FAF multijoueur = 'skirmish' aussi
    StartRatio   = 0.25,  -- cap sans Centre = 25 % du cap du lobby
    ExemptAI     = true,  -- les IA ne savent pas construire le Centre : cap du lobby direct
    CheckTicks   = 10,    -- recalcul toutes les secondes

    -- penurie d'energie : le Centre est hors ligne, le cap retombe au depart
    PoweredThreshold = 0.95, -- part de l'entretien qui doit etre payee
    UnpoweredChecks  = 10,   -- verifications non alimentees de suite avant coupure (10 s)
    PoweredChecks    = 5,    -- verifications alimentees de suite avant remise en ligne (5 s)
    -- stockages d'energie adjacents : ils servent de batterie et allongent
    -- le delai avant coupure
    EnergyStorageGraceBonus = 5,  -- +5 s par stockage d'energie adjacent
    EnergyStorageMaxCount   = 20,
    ShowCountdown           = true, -- barre de compte a rebours a l'ecran

    -- stockages de masse adjacents
    StorageBuildRateBonus = 0.15, -- +15 % de vitesse d'amelioration par stockage
    StorageMaxCount       = 20,   -- au plus 20 (5 par cote)

    Debug = false,
}
