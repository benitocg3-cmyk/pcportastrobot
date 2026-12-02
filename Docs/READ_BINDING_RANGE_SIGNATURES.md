# Read binding range signatures

Small read-only bindings currently use a mutation serial covering an entire 4 MiB tracker region. A transition in a different part of that region can therefore invalidate a previously checked read memo. This experiment supplements the tracker with 64 KiB slice serials and uses them only for read bindings wholly inside one slice. Cross-slice and larger reads keep the original region signature. The feature is off by default; `KYTY_READ_RANGE_SIGNATURES=1` enables it, and unset or `0` restores coarse signatures in the same DLL.

Every existing region bit mutation still increments the original region serial. With the new mode enabled, it also publishes that serial to every slice in its conservative affected window, under the same region lock and before changing any dirty, ownership, hot or readback-pending bit. Write faults publish their entire possible fault-ahead window; idle hot sweeps conservatively publish the whole region. A slice lookup is one acquire load, with no locks or allocations. Supplemental storage is 512 bytes per instantiated 4 MiB tracker region, plus its allocation overhead, in host memory only.

Only read memo lookup, recording, lean read misses and existing read-memo verification use the new signature. Writable binding epochs, range facts, CPU dirtying epochs, memory protection, payload copies, GPU ownership, buffer structure guards, submission ticks, synchronization epochs, readbacks and upload completion remain authoritative. There is no content reduction, shader code generation change, persistent cache format change, or extra GPU memory allocation. A serial is a mutation token, not a proof of clean data or GPU completion. Same-slice false sharing remains.

## Validation and limits

The exact supplemental serial helper has standalone tests for neighboring slices, boundary/whole-region publication, 10,000 mutations checked against an independent per-page model, and concurrent readers observing published state. Native memory tracker tests cover the opt-out policy, missing/invalid ranges, conservative coarse fallback, CPU/GPU ownership and readback transitions, untracking, fault-ahead, hot demotion, settling and sweeping. The complete existing tracker suite also runs with supplemental serials enabled. Full runtime CI preserves patches 0001-0097, 0099-0101, adds 0102 and runs shader, binding, command processor, memory, page manager, device compatibility and DMA policy regression suites.

Compilation and CPU tests do not establish device correctness or an FPS gain. Supplemental allocation and publication have a CPU cost. The policy helps only when read-memo reuse is lost to changes in other slices; it cannot fix true GPU execution time, guest simulation, a mutation in the same slice, or a pipeline compilation stall.

## Controlled manual trial

The artifact includes three wrappers for the normal AstroHybrid launcher. Place the selected DLL, PDB and renderer manifest in `Build/RunHybrid`, with a backup of the preceding files. Place the three `Test_*.bat` wrappers beside `AstroHybrid.exe` and the PowerShell helper in `Tools`. Do not replace a loaded DLL. No installer is run automatically.

| Wrapper | DMA consumer boundaries | Read slice signatures |
|---|---:|---:|
| `Test_reference.bat` | 0 | 0 |
| `Test_transferts.bat` | 1 | 0 |
| `Test_memoire.bat` | 0 | 1 |

Each wrapper refuses an already running game or launcher and checks that the installed DLL matches its 0102 build manifest. Environment variables affect only that launcher and its children. The wrappers do not set graphics, FSR/DLSS, frame generation, input, Steam or system settings, and do not start a capture. Existing binding statistics are enabled identically in all three modes. Confirm the selected native startup markers in the normal output log. The first experiment remains off during the memory test, so their effects can be distinguished.

Before a longer comparison, check rendering and stability with identical settings. Compare warmed movement and the same enemy/destruction sequence with the reference and selected mode, not a stationary camera. A freeze or error is a failed stability check, not a performance result. Existing read-memo verification (`KYTY_BINDING_EPOCH_MEMO_VERIFY=exit`) may be enabled for a separately agreed diagnostic run; verification intentionally runs extra work and is not a benchmark. No game launch, new capture or installation is authorized by building the artifact.

Original project: [AstroHybrid](https://github.com/imnotsharingmyname/pcportastrobot). Native provenance, patches and binary hashes are recorded in the artifact manifest. Existing F01-F17 mechanisms are retained.
