# Texture collection and deferred unprotects

The RTX 3080 movement/destruction trace from 2026-12-01 contains 14.816 seconds
of reliable scheduling data without reported ETW losses. The three previously
identified native spin sites account for 11,442 of 111,267 process samples
(10.28%). Physical reads from the game drive total about 1.01 GB during that
interval. Neither figure is a measured FPS gain or proof of the hitch cause.

A sampled command-processor stack crosses texture retirement, image untracking,
page watcher removal and Windows VirtualProtect. The cache's collector holds
its mutex while releasing those watchers. This is a concrete path to investigate;
one sample does not establish how long that call took or that it caused the
surrounding scheduling gap. This trace has no per-frame presentation markers.

Patch 0100 opens the existing PageManager deferred-unprotect scope before the
texture-cache lock. Watcher counts and image retirement still update at the same
points. Pending write-unprotects can merge, then normally reach the host after
the cache lock is released. Tightening/read watches, shared-page protection,
fault reconciliation and the bounded-batch overflow fallback retain their
existing behavior. Overflow may still make synchronous calls under the caller's
lock; this patch does not guarantee their complete removal.

The regression models eight adjacent image releases with another live watcher
on the fourth page. It checks final host permissions, requires host updates to
leave the simulated cache lock in deferred/verify modes, and expects two
protection calls instead of seven. Existing watcher-race, overflow, stress and
GC-policy tests are also included in the CI targets.

KYTY_GC_BATCH_UNPROTECT=0 restores the previous GC release path in this build.
The switch affects host scheduling, not shader generation or graphics settings.
Canonical patches 0001-0097 and mesh experiment 0099 remain included; no earlier
runtime fix is removed.

This is an experimental candidate. Native compilation and CPU tests must pass
before distribution. Gameplay correctness, frame-time improvement and FPS gains
have not been established. Keep the candidate separate from the installed game
until an explicit manual comparison is arranged. The older Comparer_GPU_*
scripts toggle mesh reuse and are not a GC comparison.
