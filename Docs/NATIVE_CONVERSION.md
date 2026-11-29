# Native PS5-to-Windows conversion optimization

Patch `Source/anyps5/0041-perf-relinker-windows-tls-counter-liveness.patch` changes
AnyPS5's ELF-to-PE code generator, not launcher graphics settings. It targets the
generated `mov rax, fs:[0]` thread-pointer stubs. Existing conversions must be
rebuilt to use the new sequences; replacing `AstroHybrid.exe` alone has no effect.

The original path saves RCX below the guest's 128-byte red zone, looks up the
Windows TLS block, then restores RCX and RSP. When RCX is overwritten before any
read in a bounded, decoded straight-line path, its save/restore and the two stack
adjustments are omitted. The TLS lookup, thread-pointer layout and CPU flags stay
the same. Unknown opcodes, prefixes, partial writes, control flow, implicit CL
uses and RCX-based effective addresses retain the original path.

The analysis only considers eight instructions and a small whitelist. It does
not approximate reciprocals, change floating-point precision, remove game draws,
change output/internal resolution or disable synchronization or existing fixes.

`Tools/build-native-converter.ps1` builds the pinned AnyPS5 source plus the existing
canonical patches as a baseline, then applies 0041 and rebuilds the candidate.
Synthetic ELF fixtures are converted by both real executables and executed using
the Windows PE loader. They cover full register values, flags, stack restoration,
red-zone canaries, high-register aliases, RCX-based SIB addresses, partial writes,
implicit CL reads and the conservative lookahead boundary. Reports compare the
generated `.gtcode` sizes; existing TLS, decoder and trampoline regressions run too.

The complete preview replaces `tools/relinker.exe` in the SHA256-verified official
1.2.33 package. The launcher and GPU/runtime binaries remain the official ones.
The converter source tree, compiler, SHA256 and patch are included or identified
in `CONVERTER-BUILD-INFO.txt`.

No game conversion or gameplay run is performed by CI. An equal-settings A/B run
on the RTX 3080 is still required to determine a game FPS benefit. Reduced emitted
code or a passing synthetic test is not a measured FPS increase.
