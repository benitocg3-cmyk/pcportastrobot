"""Compare execution-tested baseline/candidate conversion reports, not game FPS."""
import json
from pathlib import Path
import sys

baseline = json.loads(Path(sys.argv[1]).read_text(encoding='utf-8'))
candidate = json.loads(Path(sys.argv[2]).read_text(encoding='utf-8'))
assert len(baseline) == len(candidate) > 0
savings = []
unchanged = 0
for before, after in zip(baseline, candidate):
    assert before['case'] == after['case'], 'Reports describe different fixtures'
    difference = before['tls_code_bytes'] - after['tls_code_bytes']
    if after['stackless_expected']:
        assert difference > 0, (after['case'], 'Optimized code did not shrink')
        savings.append(difference)
    else:
        assert difference == 0, (after['case'], 'Conservative fallback changed')
        unchanged += 1
summary = dict(executed_cases=len(candidate), shorter_stubs=len(savings), unchanged_fallbacks=unchanged,
               bytes_saved_per_eligible_stub=sorted(set(savings)), game_fps_measured=False)
print(json.dumps(summary, indent=2))
