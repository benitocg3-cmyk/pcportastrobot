# Consumer-directed upload batching

This changes native DMA scheduling, not game assets or rendering quality. It is an opt-in experimental path, disabled by default: `KYTY_UPLOAD_DMA_CONSUMER_CUT=1` enables it; unset or `0` keeps ordinary batching. No FPS improvement or gameplay validation is claimed.

## The wait that remains necessary

The engine already submits uploads on a dedicated transfer queue. A graphics batch carries the corresponding timeline wait, but its host submission also waits until the producer's transfer submission has returned. `queueSubmission.h` documents why allowing an unsent signal ahead of presentation can freeze Windows systems. This change retains that guard. It does not enable `KYTY_SUBMIT_WAIT_BEFORE_SIGNAL` or move host-only texture-copy completion onto a host-signalled GPU wait.

## Work that can precede unrelated copies

The DMA worker normally takes all currently queued jobs, applies their deferred protections, makes their host copies, then submits the entire batch. An earlier graphics consumer may need only a prefix, while later host copies in the same worker batch delay publication of that prefix.

When a caller actually waits for DMA value N, it requests a publication boundary. After each complete host-copy job, the worker can publish an already prepared contiguous prefix that satisfies the earliest outstanding request. It then continues later host copies. Requests arriving during a copy take effect after that job completes. The final suffix always drains even without another request.

Example with synthetic values: a graphics consumer needs uploads 1 and 2, while the worker holds jobs 1 through 4. With a request for 2, the worker can copy 1/2, submit 1/2, then copy 3/4 and submit 3/4. It does not reorder jobs or publish a partially copied job. The consumer may proceed after the first native submit returns and still waits on the original GPU semaphore before reading the data.

## Invariants and limits

- The existing protection pass still precedes host copies; host-copy FIFO and write-drain arbitration are unchanged.
- Only the existing DMA worker submits to the transfer queue. The original host-before-signal guard and GPU wait stages remain intact.
- `m_submitted` advances only after `vkQueueSubmit2` returns. Existing ring retirement, reuse waits, command-buffer reuse waits and teardown remain authoritative.
- Boundary hints may be stale; they never replace completion tracking. Waiters re-request after progress. Publication clears fulfilled hints without clearing a newer request.
- No extra staging or VRAM allocation is introduced. Native submit count can increase, so workloads with cheap copies may become slower. No cut is made unless a consumer requested progress and a later job remains in that worker batch.
- An in-progress copy is not interrupted. The policy cannot fix true GPU execution time, guest CPU simulation, waits for actual CPU-visible readback, or a worker batch without unrelated later work.

Shutdown logging separates DMA publication host-wait count/total/maximum from the older combined dependency log, and reports the number of early batches. These are scheduling observations, not frame times or recoverable FPS. No shader code-generation options change and no cache deletion is required by this patch.

## Validation

The new header contains the scheduling policy and the batch traversal actually used by `UploadDma::Worker`. Seven CPU tests exercise default/off grouping even with a request, exact prefix publication, requests arriving during copies, multiple consumers, stale/future/empty work, concurrent waiters and progress while a later copy is deliberately held. Payload and FIFO checks use synthetic data only.

`Tools/test-upload-consumer-policy.py` extracts these exact added files from patch 0101 and compiles/runs them independently on CI. The native build additionally applies all preserved runtime patches, compiles the modified Vulkan translation unit, links the complete DLL and runs existing shader/memory/page-manager/binding/command-processor/device compatibility suites. CPU tests and compilation do not validate device behavior or visual correctness.

The first approved gameplay trial must retain the existing graphics settings and content, confirm the native log reports the chosen mode, check water/cloth/bubbles and compare warmed movement/destruction runs with the same DLL in modes 0 and 1. No installation, game launch, new capture or Steam/input change is performed by the build. A mode with zero useful cuts has not established the intended opportunity.

Original project: [AstroHybrid](https://github.com/imnotsharingmyname/pcportastrobot). Native base and matching patch provenance are recorded in the build manifest; existing F01-F17 mechanisms are retained.
