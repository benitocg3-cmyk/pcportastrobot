# Reuse of interleaved read binding preparations

This changes native CPU-side resource preparation, not a graphics preset. A read binding memo records a previously resolved buffer/stream binding plus its validity certificates. The previous table is direct-mapped: different address/size keys can select the same slot and repeatedly evict each other, making interleaved draws repeat their normal binding preparation.

Patch 0103 adds an opt-in two-way selection policy. A key keeps its original primary index and may also occupy its adjacent partner. Both slots are checked for the exact address/size key; an existing key is updated in place, an empty member is preferred, and otherwise a per-pair replacement hint selects the less recently used member. The original slot capacity (2048 or 32768 entries) and 64-byte entry layout are unchanged. Extra host storage is one byte per pair: 1 KiB or 16 KiB, allocated only when enabled. No GPU memory is added.

`KYTY_BINDING_PAIR_REUSE=1` enables the policy. Unset or 0 retains the original direct mapping in the same DLL, with no secondary candidate probe or replacement allocation. The policy is fixed for the process. It is not the existing optional hot front tier and does not merely enlarge the table.

## Preserved contracts

Candidate selection is not a validity proof. The entire previous binding acceptance body remains unchanged except replacement-hint and diagnostic bookkeeping: memory signature, backing structure, stream retirement tick, synchronization epoch, cross-epoch clean check, full-path verification, buffer touches and all fallbacks still apply. Stale candidates take the original normal path. Only fully certified hits and completed normal-path records refresh the replacement hint. Every stored payload comes from the same existing record path. The hot front tier retains its own original rules.

No shader, command order, draw count, upload wait, memory protection, writable binding proof, barrier, image certificate, game entity, particle or quality setting changes. Existing F01-F17 mechanisms remain in place. The two preceding native experiments remain off in the supplied preparation comparison modes. Source provenance and all matching patches are recorded in the manifest.

## Evidence and limits

The exact selector used by the runtime has six CPU tests: legacy mapping with no probes, alternating colliding keys and payloads, either primary and different range sizes, an invalid primary with a matching partner, replacement/isolation with no hint update on mere probing, and 20000 operations checked against an independent per-pair LRU model. A source comparison verifies the original acceptance body is unchanged after removing the added bookkeeping block. The full native build compiles the modified buffer cache, preserves the existing runtime patches/features and runs memory, binding, draw preparation, command processor, profiler, shader and device compatibility regressions.

These establish selection behavior and compilation, not a gameplay FPS gain or device correctness. Looking at an additional cache line and maintaining replacement hints have a cost. Cold/capacity misses, invalid certificates, GPU execution and guest simulation remain; adjacent-slot sharing can also evict a key the old table would have retained. A trace reporting different-key misses does not by itself prove conflict reuse. The actual target workload must validate whether the tradeoff helps.

Startup prints `Binding pair reuse: on/off`. With the existing binding statistics enabled, `pair alternate hits` counts certified full-table hits supplied by the alternate member as a percentage of all lookups. It is neither time saved, all avoided misses, nor an FPS improvement. The ordinary hit/miss categories remain available.

## Manual trial after agreement

The compiled artifact contains DLL/PDB/manifest, French instructions, a helper and two wrappers. Matching source patches are available in the repository; no manual patch application is needed for the binary trial. No build or test installs the DLL or starts the game.

Back up the current DLL/PDB/manifest and helper while game and launcher are closed. Both preparation wrappers require a matching 0103 manifest and DLL hash, reject an already running game/launcher, use the normal launcher, and change only child-process experimental flags plus identical binding statistics. `Test_preparation_reference.bat` selects all three experimental flags 0. `Test_preparation.bat` selects pair reuse 1, with transfer boundaries and read-slice signatures 0. Caller environment is restored.

First verify stability, controller and water/cloth/bubbles. Then compare warmed movement/enemy/destruction sequences in the same area with identical graphics and the same DLL. Keep the shader caches. The ordinary launcher leaves pair reuse off by default; the reference mode and backups provide rollback. No 60-FPS claim is made.
