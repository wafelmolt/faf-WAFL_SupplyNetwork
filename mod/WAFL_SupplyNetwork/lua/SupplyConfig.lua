--------------------------------------------------------------------------------
-- Supply Network - reglages
-- Relais (cout, rayon, debit, entretien) : blueprints (tools/generate.py).
-- Options de lobby : lua/AI/LobbyOptions/lobbyoptions.lua (cles SN_*).
--------------------------------------------------------------------------------
Config = {
    SkirmishOnly = true,   -- FAF multijoueur = 'skirmish' aussi
    CheckTicks   = 10,     -- boucle principale : 1 s
    GraphTicks   = 50,     -- graphe du reseau recalcule au moins toutes les 5 s
    CellSize     = 64,     -- grille spatiale des noeuds

    -- Reserve d'une unite, en points de ravitaillement :
    --   capacite = masse x facteur (tier T1 1, T2 1.5, T3 2, exp 3 ; x2 en
    --              naval ; x option de lobby « autonomie »)
    -- Consommation par seconde, en points (aucune hors activite sauf le repos) :
    --   repos     : capacite / IdleSeconds
    --   mouvement : distance x masse x taille / MoveDistance
    --               (taille = (SizeX x SizeZ)^0.25 / SizeRef : les grosses
    --               unites consomment plus, les rapides plus vite)
    --   combat    : DPS des armes qui ont une cible x CombatPerDps
    --               (DPS = degats x salve x cadence du blueprint)
    IdleSeconds   = 900,   -- a l'arret hors reseau : 15 min
    MoveDistance  = 800,   -- T1 de taille moyenne : ~800 de distance
    SizeRef       = 0.8,
    CombatPerDps  = 0.035, -- char T1 (54 masse, ~25 DPS) : ~60 s de tir
    TierFactor    = { T1 = 1, T2 = 1.5, T3 = 2, EXP = 3 },
    NavalFactor   = 2,
    TeleportGuard = 60,    -- deplacement > 60 en 1 s (teleport, transport) : ignore

    -- Recharge dans la portee d'un noeud (portee nette, pas de degressivite) :
    -- au plus RefillPct % de la capacite par seconde, payee sur le debit
    -- (points/s) du noeud le plus proche, partage au prorata si sature.
    -- Les relais consomment EnergyPerPoint d'energie par point fourni, en
    -- plus de leur entretien de base (blueprint, selon le tier).
    RefillPct = 10,
    MinMass   = 10,
    EnergyPerPoint = 20,   -- v11 : 10 -> 20 (reseau trop bon marche)
    -- v11 : poids de ravitaillement = masse jusqu'a WeightKnee, puis
    -- WeightKnee x (masse / WeightKnee)^WeightExp (T3 1 000 masse : 400 ;
    -- experimental 20 000 : 2 400). Les durees d'autonomie sont inchangees,
    -- seule la demande sur les relais baisse pour les grosses unites.
    WeightKnee = 100,
    WeightExp  = 0.6,
    -- v11 : drones (POD, ou aeriens rattaches a un ACU) : soumis comme une
    -- unite d'au moins DroneMass de masse ; ils se rechargent sur l'ACU
    DroneMass  = 200,

    -- Noeuds qui ne sont pas des relais
    CentreRadius     = 40,   -- + CentreRadiusPerLevel x palier (45 a 90)
    CentreRadiusPerLevel = 5,
    CentreThroughput = 200,  -- + CentreThroughputPerLevel x palier
    CentreThroughputPerLevel = 40,
    CentreSiteRadius     = 30,  -- Centre en construction ou hors ligne : chantier local
    CentreSiteThroughput = 40,
    -- v23 : usines = demi-portee et 1/3 du debit d'un relais T1 (35 / 60), une
    -- batterie limitee (option de lobby SN_FactoryBattery), ni racine ni relais ;
    -- vide, l'usine ne ravitaille plus ; elle ne se recharge que reliee au reseau
    FactoryRadius     = 17,
    FactoryThroughput = 20,
    FactoryBattery    = { standard = 1500, moyenne = 2000, grande = 3000 },
    -- relais integre a l'ACU (et, plus austere, aux ACU de soutien) : ne
    -- relaie pas, grandit avec chaque amelioration installee
    -- v10 : niveau = amelioration dediee « Relais de commandement » (0 a 3 pour
    -- l'ACU, 0 a 2 pour l'ACU de soutien), ajoutee a l'arbre de l'ACU
    AcuRadiusByLevel      = { [0] = 25, 40, 55, 70 },
    AcuThroughputByLevel  = { [0] = 30, 120, 300, 600 },
    SacuRadiusByLevel     = { [0] = 15, 25, 35 },
    SacuThroughputByLevel = { [0] = 15, 60, 150 },
    -- couts des ameliorations : hook/lua/system/Blueprints.lua (ACU_RELAY)
    -- v18 : le commandant est une batterie. Hors de portee d'un autre noeud
    -- (Centre, relais, usine...), il ravitaille sur sa batterie (debit ci-dessus,
    -- la batterie se vide des points fournis). Dans la portee d'un noeud, il ne
    -- ravitaille pas et recharge sa batterie comme une unite (RefillPct, debit
    -- du noeud). Il ne consomme jamais pour lui-meme. Pleine en debut de partie.
    -- Capacite : amelioration « Batterie de commandement » (SNBattery1..3).
    AcuBatteryByLevel  = { [0] = 9000, 18000, 36000, 72000 },  -- v22 : x3 (trajets sur cartes de 20 km)
    SacuBatteryByLevel = { [0] = 3000, 7500, 15000 },          -- v22 : x3
    -- v22 : hors de portee d'un noeud fixe, la batterie se recharge partout,
    -- payee EnergyPerPoint E par point sur le stock d'energie de l'armee
    -- (seulement si ce stock est au-dessus de BatteryRegenMinStorage)
    AcuBatteryRegenByLevel  = { [0] = 25, 50, 100, 200 },  -- pts/s
    SacuBatteryRegenByLevel = { [0] = 10, 25, 50 },
    BatteryRegenMinStorage  = 0.10,
    SacuOnBattery      = true,  -- v19 : l'ACU de soutien vit sur sa batterie (penalites), l'ACU non

    -- ingenieurs : grande batterie (lents, ne tirent pas), le travail
    -- (construction, reparation, recuperation, capture) consomme
    -- BuildRate x WorkPerBuildRate points/s. A 0 % : en rade (immobile,
    -- aucune action) jusqu'a ce qu'un noeud le recharge.
    EngineerFactor   = 4,
    WorkPerBuildRate = 0.2,

    -- Relais : alimentation (meme principe que le Centre logistique)
    PoweredThreshold = 0.95,
    UnpoweredChecks  = 10,   -- hors ligne apres 10 s sans energie
    PoweredChecks    = 5,    -- de retour apres 5 s alimente

    -- Niveaux de penalite (reserve > Min). rof = cadence restante,
    -- regen / shield = regeneration restante, speed = vitesse restante.
    -- v23 : courbe exponentielle validee par Wafèlmolt (3/12) : pleine
    -- efficacite a 75 %, plancher 0,10 de cadence et 0,05 de vitesse a sec
    -- (m = plancher + (1 - plancher) x (e^(2x) - 1) / (e^2 - 1), x = reserve / 75 %).
    -- « Mauvaise gestion du ravitaillement = armee presque inutile. »
    Levels = {
        { Min = 75,   rof = 1.00, regen = 1.0, shield = 1.0, speed = 1.00 },
        { Min = 62.5, rof = 0.70, regen = 0.5, shield = 1.0, speed = 0.69 },
        { Min = 50,   rof = 0.49, regen = 0.5, shield = 1.0, speed = 0.47 },
        { Min = 37.5, rof = 0.34, regen = 0.0, shield = 0.5, speed = 0.31 },
        { Min = 25,   rof = 0.23, regen = 0.0, shield = 0.5, speed = 0.19 },
        { Min = 12.5, rof = 0.16, regen = 0.0, shield = 0.0, speed = 0.11 },
        { Min = 0,    rof = 0.10, regen = 0.0, shield = 0.0, speed = 0.05 },
        { Min = -1,   rof = 0.10, regen = 0.0, shield = 0.0, speed = 0.05 },  -- 0 % : epuisee (ingenieurs bloques)
    },
    -- intensite « punitive » : a 0 %, perte de 0,5 % des PV max par seconde,
    -- jamais en dessous de 25 % des PV max
    PunitiveDecay = 0.005,
    PunitiveFloor = 0.25,

    -- Effets visuels
    BeamBlueprint = '/effects/emitters/build_beam_01_emit.bp',  -- secours
    -- v16 : faisceaux aux couleurs de la faction du relais, tendus entre deux
    -- points en hauteur (hauteur du modele x BeamHeightFactor, au moins
    -- BeamMinHeight) au lieu du pied des batiments
    BeamBlueprints = {
        UEF      = '/mods/wafl_supplynetwork/effects/emitters/sn_supply_beam_uef_emit.bp',
        AEON     = '/mods/wafl_supplynetwork/effects/emitters/sn_supply_beam_aeon_emit.bp',
        CYBRAN   = '/mods/wafl_supplynetwork/effects/emitters/sn_supply_beam_cybran_emit.bp',
        SERAPHIM = '/mods/wafl_supplynetwork/effects/emitters/sn_supply_beam_seraphim_emit.bp',
    },
    BeamHeightFactor = 1.0,
    BeamMinHeight    = 1.5,
    SmokeBlueprint = '/effects/emitters/destruction_damaged_smoke_01_emit.bp',
    StatsSeconds = 60,      -- resume dans le log toutes les 60 s
    -- anneaux de portee : 'decals' = plaques au sol (DXT5, a valider en jeu),
    -- 'circles' = cercles a plat (flottent au-dessus d'un relais en hauteur),
    -- 'off' = aucun
    RingMode = 'decals',

    Debug = false,
}
