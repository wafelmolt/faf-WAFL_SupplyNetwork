# Changelog — [WAFL] Supply Network

## v23 (SNAPSHOT, to be tested in game)
- Merge of Evolving Unit Cap (v26) into this mod; EUC mod removed (declared as conflict). Lobby switches `EUC_Enabled` and `SN_Enabled`, both on by default.
- Factories rebalanced: range 17, throughput 20, limited battery (`SN_FactoryBattery`), no longer root or relay (also without the cap mode: the Logistics Center is always the root).
- Monorepo, two packages. The DLAI compat patches are merged like their root mods: `WAFL_SupplyNetworkDLAICompat` v22 (unvalidated: new snapshot of the same vN) = `CapAI.lua` (ex EvolvingCap DLAI Compat v21, now importing `/mods/WAFL_SupplyNetwork/...`) + `SupplyAI.lua`; EvolvingCap DLAI Compat declared as conflict. Taskfile (`task ci`) drives validate/test/package; CI runs it.
- Not done yet: WAFL_Pack `wafl_order.py` still lists the old EUC prefix; `tools/test_aicompat.lua` not re-run (needs a reference AIManager).
