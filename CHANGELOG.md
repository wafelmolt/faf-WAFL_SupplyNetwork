# Changelog — [WAFL] Supply Network

## v23 (SNAPSHOT, to be tested in game)
- Merge of Evolving Unit Cap (v26) into this mod; EUC mod removed (declared as conflict). Lobby switches `EUC_Enabled` and `SN_Enabled`, both on by default.
- Factories rebalanced: range 17, throughput 20, limited battery (`SN_FactoryBattery`), no longer root or relay (also without the cap mode: the Logistics Center is always the root).
- Monorepo, two packages. The DLAI compat patches are merged like their root mods: `WAFL_SupplyNetworkDLAICompat` v22 (unvalidated: new snapshot of the same vN) = `CapAI.lua` (ex EvolvingCap DLAI Compat v21, now importing `/mods/WAFL_SupplyNetwork/...`) + `SupplyAI.lua`; EvolvingCap DLAI Compat declared as conflict. Taskfile (`task ci`) drives validate/test/package; CI runs it.
- DLAI compat v22 (same snapshot line): micro shield. An engineer held for a relay or Centre build (`EVCProtected`) is no longer subject to `M28Micro.TrackTemporaryUnitMicro` (dodge/flee micro), which rewrote the micro end time to now + n s and dropped our reservation (445 takeovers in game_28248271 and game_28248547, end time within 3 s of game time in 443). The log prints the first 5 refused calls with their call stack, and a count in the 5-minute summary.
- Not done yet: WAFL_Pack `wafl_order.py` still lists the old EUC prefix; `tools/test_aicompat.lua` not re-run (needs a reference AIManager).
