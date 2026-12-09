# Changelog — [WAFL] Supply Network

## v23 (SNAPSHOT, to be tested in game)
- Merge of Evolving Unit Cap (v26) into this mod; EUC mod removed (declared as conflict). Lobby switches `EUC_Enabled` and `SN_Enabled`, both on by default.
- Factories rebalanced: range 17, throughput 20, limited battery (`SN_FactoryBattery`), no longer root or relay (also without the cap mode: the Logistics Center is always the root).
- Not done yet: DLAI compat patches (SupplyNetworkDLAICompat, EvolvingCapDLAICompat) still import the old `WAFL_EvolvingUnitCap` paths; WAFL_Pack `wafl_order.py` still lists the old EUC prefix.
