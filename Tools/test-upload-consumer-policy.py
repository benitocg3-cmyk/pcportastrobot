"""Compile the actual new scheduling helper and its tests from the native patch."""
import argparse
from pathlib import Path
import shutil
import subprocess

FILES = {
    'src/graphics/host_gpu/renderer/cache/uploadConsumerBoundary.h',
    'tests/UploadConsumerBoundaryTests.cpp',
}


def extract(patch, output):
    current = None
    contents = {}
    in_hunk = False
    for line in patch.read_text(encoding='utf-8-sig').splitlines(keepends=True):
        if line.startswith('diff --git '):
            name = line.rstrip().split(' b/', 1)[1]
            current = name if name in FILES else None
            in_hunk = False
        elif current and line.startswith('@@ '):
            in_hunk = True
            contents.setdefault(current, [])
        elif current and in_hunk:
            if line.startswith('+'):
                contents[current].append(line[1:])
            elif line.startswith((' ', '-')):
                raise ValueError('Expected added-only scheduling helper/test files')
    if set(contents) != FILES:
        raise ValueError('Scheduling files missing from native patch')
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
    output = repo / 'Build/upload-consumer-policy'
    extract(repo / 'Source/kyty-hybrid/0101-perf-upload-dma-consumer-boundaries.patch', output)
    if args.extract_only:
        print('Extracted the exact helper and seven native policy tests; no compiler or game started.')
        return
    compiler = shutil.which(args.cxx)
    if not compiler:
        raise SystemExit('C++ compiler not found: ' + args.cxx)
    binary = output / 'upload-consumer-policy-tests'
    subprocess.run([compiler, '-std=c++20', '-O2', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I', str(output / 'src'), str(output / 'tests/UploadConsumerBoundaryTests.cpp'),
                    '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True, timeout=30)


if __name__ == '__main__':
    main()
