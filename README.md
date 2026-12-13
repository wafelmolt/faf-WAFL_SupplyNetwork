# [WAFL] Supply Network

Forged Alliance Forever mod by Wafèlmolt. Two independent game modes, each with its own lobby switch (both on by default):

- **Supply network** (`SN_Enabled`): mobile units carry a reserve that drains with activity (movement, combat) outside the network, and lose rate of fire, regeneration and speed. The network is rooted at the Logistics Center and extended by relays (T1–T3, land and naval), the T4 depot, the ACU/SACU batteries and factories.
- **Evolving unit cap** (`EUC_Enabled`): the unit cap starts low and rises with Logistics Center upgrades (10 tiers, 4 factions); the lobby cap is the ceiling. With this mode off, the Center only roots the supply network.

Factories (v23): half the range (17) and one third of the throughput (20 pts/s) of a T1 relay, no energy cost, a limited battery (lobby option `SN_FactoryBattery`: standard 1500 / moyenne 2000 / grande 3000 points). An empty factory stops supplying; it recharges only when linked to the network. Factories are neither network roots nor relays.

Merges the former *Evolving Unit Cap* mod (it conflicts with it).

Layout (monorepo, two main packages): `mod/WAFL_SupplyNetwork` (supply network + evolving cap) and `mod/WAFL_SupplyNetworkDLAICompat` (teaches DarkLegacyAI/M28 to build the Center and place relays: `CapAI.lua` + `SupplyAI.lua`, replaces EvolvingCap DLAI Compat). `tools/`: Lua 5.0 checks and off-game tests (the game runs Lua 5.0). Tasks: `task` (see Taskfile.yml; `task ci` = validate + test + package).

## License
MIT, see `LICENSE`. Copyright (c) 2026 Wafèlmolt. Applies to the code of this repository; the DLAI compat package only calls DarkLegacyAI through `import()` and ships no DLAI file.

## Credits
- **Dark Legacy** and **Research Mode**: by lllDarkSidelll (DarkSide), original author; used with their permission, with attribution.
- **DarkLegacyAI (DLAI)**: DarkSide's fork of GongAI / M28AI (CC BY-NC-SA 4.0); credit goes to the authors of GongAI and M28AI as well.
