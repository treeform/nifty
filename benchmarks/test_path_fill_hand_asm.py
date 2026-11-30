#!/usr/bin/env python3
"""Check frozen ARM64 path filling against sanitized C and guarded buffers."""
import argparse
from pathlib import Path
import platform
import subprocess
import tempfile

from test_ray_hand_asm import abi_probe

Root = Path(__file__).resolve().parent

Harness = r'''
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
extern int pathFill(uint8_t *, const Edge *, int, int);
extern int64_t pathDigest(const uint8_t *, int);
extern int pathAbiProbe(void (*)(void), uintptr_t, uintptr_t, uintptr_t,
  uintptr_t, uint64_t);
static uint32_t state = 2181;
static uint32_t randomWord(void) {
  state = state * 1664525u + 1013904223u;
  return state;
}
static void makeGlyph(Edge *edges, int size) {
  const int points[11][4] = {
    {25,4,4,60}, {25,4,39,4}, {39,4,60,60}, {60,60,47,60},
    {42,46,47,60}, {42,46,22,46}, {22,46,17,60}, {17,60,4,60},
    {32,17,26,35}, {32,17,38,35}, {38,35,26,35}
  };
  for (int i = 0; i < 11; ++i) {
    const int *p = points[i];
    edges[i] = (Edge){p[0]*size, p[1]*size,
      (p[2]-p[0])*size, (p[3]-p[1])*size};
  }
}
static void compareFill(uint8_t *actual, uint8_t *expected, const Edge *edges,
  int phase, int size) {
  size_t count = (size_t)size * size;
  memset(actual, 0xa5, count);
  memset(expected, 0xa5, count);
  int want = ref_pathFill(expected, edges, phase, size);
  int got = pathFill(actual, edges, phase, size);
  assert(got == want);
  assert(!memcmp(actual, expected, count));
  assert(pathDigest(actual, size) == ref_pathDigest(expected, size));
}
int main(void) {
  const int sizes[] = {1,2,3,4,5,7,15,16,17,31,63,64,65,127,128,129,255,256,511,512};
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t edgeSpan = page;
  uint8_t *edgeMap = mmap(NULL, 3*page, PROT_READ|PROT_WRITE,
    MAP_PRIVATE|MAP_ANON, -1, 0);
  assert(edgeMap != MAP_FAILED);
  assert(!mprotect(edgeMap, page, PROT_NONE));
  assert(!mprotect(edgeMap+2*page, page, PROT_NONE));
  Edge *edges = (Edge *)(edgeMap+page+edgeSpan-sizeof(Edge)*11);
  for (size_t trial = 0; trial < sizeof sizes / sizeof *sizes; ++trial) {
    int size = sizes[trial];
    size_t count = (size_t)size * size;
    size_t span = (count+page-1)/page*page;
    uint8_t *map = mmap(NULL, span+2*page, PROT_READ|PROT_WRITE,
      MAP_PRIVATE|MAP_ANON, -1, 0);
    assert(map != MAP_FAILED);
    assert(!mprotect(map, page, PROT_NONE));
    assert(!mprotect(map+page+span, page, PROT_NONE));
    uint8_t *expected = malloc(count);
    assert(expected);
    makeGlyph(edges, size);
    for (int side = 0; side < 2; ++side) {
      memset(map+page, 0xa5, span);
      uint8_t *actual = side ? map+page+span-count : map+page;
      for (int phase = 0; phase < 16; ++phase)
        compareFill(actual, expected, edges, phase, size);
      for (uint8_t *p = map+page; p < actual; ++p) assert(*p == 0xa5);
      for (uint8_t *p = actual+count; p < map+page+span; ++p) assert(*p == 0xa5);
      for (int pattern = 0; pattern < 4; ++pattern) {
        for (size_t i = 0; i < count; ++i)
          actual[i] = pattern == 0 ? 16 : pattern == 1 ? 255 :
            pattern == 2 ? (uint8_t)randomWord() : (uint8_t)(randomWord()%17);
        assert(pathDigest(actual, size) == ref_pathDigest(actual, size));
        if (pattern == 0)
          assert(pathDigest(actual, size) == 8*(int64_t)count*(count+1));
      }
    }
    free(expected);
    munmap(map, span+2*page);
  }
  /* Bounded arbitrary edges also exercise odd crossing counts and partial output. */
  uint8_t actual[64*64], expected[64*64];
  for (int trial = 0; trial < 2400; ++trial) {
    int size = (int)(randomWord()%64)+1;
    int range = size*128;
    for (int i = 0; i < 11; ++i) {
      edges[i].x = (int)(randomWord()%(range*2+1))-range;
      edges[i].y = (int)(randomWord()%(range*2+1))-range;
      edges[i].dx = (int)(randomWord()%(range*2+1))-range;
      edges[i].dy = (int)(randomWord()%(range*2+1))-range;
    }
    compareFill(actual, expected, edges, trial%16, size);
  }
  /* Paired edges cover all even crossing counts, clipping, ties and span tails. */
  for (int trial = 0; trial < 1200; ++trial) {
    int size = (int)(randomWord()%64)+1;
    memset(edges, 0, sizeof(Edge)*11);
    int pairs = trial%5+1;
    for (int i = 0; i < pairs; ++i) {
      int range = size*96;
      int64_t y = (int)(randomWord()%(range+1))-range/2;
      int64_t dy = (int)(randomWord()%(range+1))+1;
      int64_t dx = (int)(randomWord()%(range+1))-range/2;
      edges[i*2] = (Edge){(int)(randomWord()%(range+1))-range/2,y,dx,dy};
      edges[i*2+1] = (Edge){(int)(randomWord()%(range+1))-range/2,y,dx,dy};
    }
    compareFill(actual, expected, edges, trial%16, size);
  }
  assert(!pathFill(NULL, NULL, 0, 0));
  assert(!pathFill(NULL, NULL, 0, -1));
  assert(!pathFill(NULL, NULL, 0, 513));
  assert(!pathFill(NULL, NULL, 0, INT32_MIN));
  assert(!pathFill(NULL, NULL, -1, 16));
  assert(!pathFill(NULL, NULL, 16, 16));
  assert(!pathDigest(NULL, 0));
  assert(!pathDigest(NULL, -1));
  assert(!pathDigest(NULL, 513));
  makeGlyph(edges, 16);
  assert(!pathAbiProbe((void (*)(void))pathFill, (uintptr_t)actual,
    (uintptr_t)edges, 7, 16, 0));
  assert(!pathAbiProbe((void (*)(void))pathDigest, (uintptr_t)actual, 16, 0, 0, 0));
  munmap(edgeMap, 3*page);
  puts("Path Hand ASM: differential coverage, digest, guards and ABI passed");
  return 0;
}
'''


def main():
  """Compile the C oracle with sanitizers and execute assembly comparisons."""
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument('--assembly', type=Path,
                      default=Root / 'arm64/path_fill_hand.S')
  args = parser.parse_args()
  if platform.system() != 'Darwin' or platform.machine() != 'arm64':
    print('SKIP: path Hand ASM requires native macOS ARM64')
    return
  with tempfile.TemporaryDirectory(prefix='path-hand-test-') as temporary:
    folder = Path(temporary)
    source = folder / 'test.c'
    prefix = ('#define _DARWIN_C_SOURCE\n#define PATH_FILL_NO_MAIN\n'
              '#define pathFill ref_pathFill\n#define pathDigest ref_pathDigest\n'
              '#include "path_fill_hand.c"\n'
              '#undef pathFill\n#undef pathDigest\n')
    source.write_text(prefix + Harness)
    probe = folder / 'probe.S'
    probe.write_text(abi_probe().replace('rayAbiProbe', 'pathAbiProbe'))
    executable = folder / 'test'
    subprocess.run(['cc', '-O2', '-fno-strict-aliasing', '-ffp-contract=off',
                    '-fsanitize=address,undefined', '-fno-sanitize-recover=all',
                    '-I', str(Root), str(source), str(args.assembly.resolve()),
                    str(probe), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
  main()
