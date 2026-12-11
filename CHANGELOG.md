# Changelog — [WAFL] Supply Network

## Repository tag 24 — `WAFL_SupplyNetworkDLAICompat` v23
- `WAFL_SupplyNetworkDLAICompat` bumped v22 -> v23 (uid suffix `v23`, `version = 23`): `SupplyAI.lua` changed after tag 23 (#5 resume after M28 micro, #6 `rawget` guard), and a published mod moves to vN+1. `WAFL_SupplyNetwork` stays at v23.

## v23 (SNAPSHOT, to be tested in game)
- Merge of Evolving Unit Cap (v26) into this mod; EUC mod removed (declared as conflict). Lobby switches `EUC_Enabled` and `SN_Enabled`, both on by default.
- Factories rebalanced: range 17, throughput 20, limited battery (`SN_FactoryBattery`), no longer root or relay (also without the cap mode: the Logistics Center is always the root).
- Monorepo, two packages. The DLAI compat patches are merged like their root mods: `WAFL_SupplyNetworkDLAICompat` v22 (unvalidated: new snapshot of the same vN) = `CapAI.lua` (ex EvolvingCap DLAI Compat v21, now importing `/mods/WAFL_SupplyNetwork/...`) + `SupplyAI.lua`; EvolvingCap DLAI Compat declared as conflict. Taskfile (`task ci`) drives validate/test/package; CI runs it.
- DLAI compat v22 (same snapshot line): resume after M28 micro. M28's dodge micro (`M28Micro.TrackTemporaryUnitMicro`) rewrites the micro end time to now + n s and resets the flag on any unit, engineers held for a build included (445 takeovers in game_28248271 and game_28248547, end time within 3 s of game time in 443). The micro now runs (the engineer still dodges), then the held engineer is re-reserved and its build order reissued as soon as the micro ends, before M28 reassigns it. The log prints the first 5 interrupted calls with their call stack, and counters in the 5-minute summary.
- Fix: `SupplyAI.lua` read `M28Micro.WAFL_SNShield` without a guard; FAF module environments are strict and raise "access to nonexistent global variable" (game_28250133, once at 0:00:00, which aborted `InstallMicroShield`). Now `rawget`/`rawset`.
- Not done yet: WAFL_Pack `wafl_order.py` still lists the old EUC prefix; `tools/test_aicompat.lua` not re-run (needs a reference AIManager).
