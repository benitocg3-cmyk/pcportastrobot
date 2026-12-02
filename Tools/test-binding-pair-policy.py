"""Compile the actual new binding-pair selection helper and its tests from the native patch."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess

FILES = {
    'src/graphics/host_gpu/renderer/cache/bindingPairPolicy.h',
    'tests/BindingPairPolicyTests.cpp',
}


def extract(patch, output):
    current = None
    contents = {}
    remaining = 0
    for line in patch.read_text(encoding='utf-8-sig').splitlines(keepends=True):
        if line.startswith('diff --git '):
            name = line.rstrip().split(' b/', 1)[1]
            current = name if name in FILES else None
            remaining = 0
        elif current and line.startswith('@@ '):
            if remaining:
                raise ValueError('Truncated binding-pair hunk')
            match = re.match(r'@@ -0,0 \+1,(\d+) @@', line)
            if not match:
                raise ValueError('Expected one complete added-file hunk')
            remaining = int(match.group(1))
            contents.setdefault(current, [])
        elif current and remaining:
            if line.startswith('+'):
                contents[current].append(line[1:])
                remaining -= 1
            elif line.startswith((' ', '-')):
                raise ValueError('Expected added-only binding-pair selection helper/test files')
    if remaining or set(contents) != FILES:
        raise ValueError('Binding-pair files missing from native patch')
    for name, lines in contents.items():
        target = output / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(''.join(lines), encoding='utf-8', newline='\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cxx', default='g++')
    parser.add_argument('--extract-only', action='store_true')
    args = parser.parse_args()
    repo = Path(__file__).resolve().parents[1]
    output = repo / 'Build/binding-pair-policy'
    extract(repo / 'Source/kyty-hybrid/0103-perf-read-binding-pair-reuse.patch', output)
    if args.extract_only:
        print('Extracted the exact helper and six native policy tests; no compiler or game started.')
        return
    compiler = shutil.which(args.cxx)
    if not compiler:
        raise SystemExit('C++ compiler not found: ' + args.cxx)
    binary = output / 'binding-pair-policy-tests'
    subprocess.run([compiler, '-std=c++20', '-O2', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I', str(output / 'src'), str(output / 'tests/BindingPairPolicyTests.cpp'),
                    '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True, timeout=30)


if __name__ == '__main__':
    main()
