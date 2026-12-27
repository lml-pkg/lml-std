"""Guard standalone runtime leaves against builtin reintroduction at codegen."""
from pathlib import Path
import re
import subprocess
import tempfile

CORE = Path(__file__).resolve().parents[1] / 'core/core.ll'
LEAVES = ('memcpy', 'memmove', 'memset')


def check(code):
    # A relocation can also be a tail call. Local loop branches use +offset,
    # whereas a jump back to a primitive's entry would restart the operation.
    labels = set(re.findall(r'^\w+ <(memcpy|memmove|memset)>:', code, re.M))
    if labels != set(LEAVES):
        raise ValueError(f'missing runtime leaves: {set(LEAVES) - labels}')
    for line in code.splitlines():
        if re.search(r'\bR_\w+\s+_?mem(?:cpy|set|move)\b|'
                     r':\s+(?:callq?|bl|blr)\s|'
                     r':\s+(?:jmpq?|b)\s+.*<mem(?:cpy|set|move)>$', line):
            raise ValueError(f'unexpected runtime call or tail recursion: {line}')


def main():
    with tempfile.TemporaryDirectory() as tmp:
        bc = Path(tmp) / 'mem.bc'
        obj = Path(tmp) / 'mem.o'
        subprocess.run(['llvm-extract', *(f'--func={f}' for f in LEAVES), CORE,
                        '-o', bc], check=True)
        for arch in ('x86_64', 'aarch64'):
            for level in ('-O2', '-O3'):
                subprocess.run(['clang', '-target', arch + '-unknown-linux-gnu',
                                '-Wno-override-module', level, '-c', bc, '-o', obj], check=True)
                check(subprocess.check_output(['llvm-objdump', '-dr', '--no-show-raw-insn', obj],
                                              text=True))
                print(f'PASS: {arch} {level} memory leaves')


if __name__ == '__main__':
    main()
