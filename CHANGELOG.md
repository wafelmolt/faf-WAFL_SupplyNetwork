# Changelog — [WAFL] Supply Network

## v23 (SNAPSHOT, to be tested in game)
- Merge of Evolving Unit Cap (v26) into this mod; EUC mod removed (declared as conflict). Lobby switches `EUC_Enabled` and `SN_Enabled`, both on by default.
- Factories rebalanced: range 17, throughput 20, limited battery (`SN_FactoryBattery`), no longer root or relay (also without the cap mode: the Logistics Center is always the root).
- Monorepo: both DLAI compat mods moved in (`mod/`), same version numbers (v22 and v21, unvalidated: new snapshot of the same vN). `WAFL_EvolvingCapDLAICompat` now imports `/mods/WAFL_SupplyNetwork/...`; CI checks and packages the three mods (one archive each).
- Not done yet: WAFL_Pack `wafl_order.py` still lists the old EUC prefix; `tools/test_aicompat.lua` not re-run (needs a reference AIManager).
