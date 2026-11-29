# RTX 30 performance profile (Windows)

The Windows launcher's Graphics page offers **Apply RTX 30 performance** when the selected
adapter is an NVIDIA Ampere RTX card. This is an explicit opt-in; existing settings and the
automatic Best Settings policy keep their previous defaults. Switch back with **Restore Defaults**,
or edit individual graphics options. Controller, language, GPU selection, VSync and system tuning
preferences are retained.

| Setting | Profile behavior | Purpose / tradeoff |
|---|---|---|
| Native FPS ceiling | 60 instead of the existing 30 FPS default | Allows faster scenes to exceed 30 FPS; demanding scenes can remain below 60 |
| Lighting | Existing NonRT build | Uses the established faster lighting path |
| Internal rendering | Existing fixed-1080p patch | Stops the game's resolution controller rising to 4K; reduces image detail and rendering/memory load |
| Output, up to 8 GiB VRAM or unknown budget | At most 1080 pixels high | Avoids large output buffers on smaller cards, including 4/6/8 GiB laptops |
| Output, over 8 GiB VRAM | At most 1440 pixels high | Keeps more output detail on larger Ampere cards |
| Aspect ratio | Preserves 16:9, 21:9 or 32:9 | Uses the matching existing executable variant; smaller output choices are never increased |
| Upscaling | DLSS Quality + explicit preset K | Keeps the quality-mode reconstruction policy; K avoids the heavier L/M model choice |
| Reflex | Enabled | Uses the existing low-latency path |
| Frame generation | Off | Measures native rendered frames; FSR frame generation remains available as a separate manual choice |
| Gameplay | Real-time speed, 100% | Retains the existing speed and physics fixes |

The fixed-1080p option uses the existing version-checked `GameSetup.SetFixed1080pCap` patch.
Unsupported game layouts keep their original bytes. It patches only locally generated executables,
not the player's source dump. Ultrawide output still uses the game's matching aspect-ratio patches.

## DLSS model selection

Advanced graphics now offers **Runtime default** and **Preset K** independently of the profile.
The latter passes `ASTROHYBRID_DLSS_PRESET=K`; the normal choice passes `default` so an inherited
preset does not silently change the launcher's selection. The runtime patch reads the value once
at NGX initialization and sets all four supported quality-mode hints before creating any features.
DLSS feature caching, deferred release, render subrects and fallback behavior remain unchanged.
An NVIDIA App override can take precedence; the application log records a *requested* preset.
The launcher explicitly writes the selected upscaler, DLSS quality/model, NVIDIA frame-generation
and Reflex states, including disabled states. Conflicting DLSS/FSR/XeSS variables inherited from
Windows therefore cannot silently change the native-performance profile or subsequent manual choices.

[NVIDIA's guidance](https://www.nvidia.com/en-us/geforce/news/dlss-4-5-geforce-game-ready-driver/)
explains that RTX 20/30 lack native FP8 and can prefer K over L/M. This does not establish a gain
against this game's existing runtime default, which may already select K. Changing DLSS Quality
to Balanced/Performance alone does **not** lower this port's internal resolution: the game's
resolution controller supplies the input dimensions.

Rebuild the Windows launcher and `kyty_gpu.dll` with the canonical series through
`Source/kyty-hybrid/0098-feat-dlss-opt-in-preset-k.patch` (see [source provenance](../Source/README.md)).
An older DLL ignores this new hint, while the profile's existing FPS, lighting and resolution
options still work. No replacement NVIDIA runtime binaries are distributed by this change.

## Validation and measurements

Run the dependency-free profile tests with .NET 8 or later:

```powershell
dotnet run --project Tests/AstroHybrid.Rtx30.Tests -c Release
```

The tests use the production settings/profile sources: all resolution presets, invalid saved
indices, 4/6/8/10/12/24 GiB and unknown VRAM, selected versus automatic adapters, opt-in behavior,
serialization, sanitization, repeat application, preservation of unrelated preferences and conflicting
inherited upscaler/FG/Reflex choices. The pull-request workflow also builds the full WPF launcher
and runs the existing Windows regression suite.

No RTX 30 gameplay benchmark has been collected for this change. Do not interpret a 60 FPS
ceiling, source-level checks or previous RTX 5060 measurements as measured Ampere performance.

For a useful A/B run, record the exact GPU/VRAM/driver, CPU, game version and resolution. Use the
same save, camera and route in Sky Garden (including underwater bubbles and cloth), warm shader
caches, identical VSync and no frame generation in both cases. Compare at least two alternating
control/candidate/control triplets. Set `KYTY_FRAME_TIMES_LOG` to a different CSV for each run;
report native average FPS, slowest-1%-average FPS, frame-time p99 and peak VRAM. Test the profile
as a whole first, then isolate the internal-resolution cap and preset K independently. Keep raw
logs/CSVs and label any quality/resolution differences alongside the results.

Full launcher/runtime builds and in-game visual validation remain required before release.

Local validation on 2026-11-29: **107 profile/environment cases passed**; patch 0098 applies to `dlss.cpp`
reconstructed from the complete preceding canonical patches; the inserted preset block compiles
with MSVC C++20 `/W4 /WX` against NVIDIA's official NGX headers. The full Windows test project
could not restore its existing NuGet dependencies in this environment. These focused checks
do not establish a full WPF build, a linked GPU runtime or rendering correctness in game.
