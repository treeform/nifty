#!/usr/bin/env python3
"""Check Nifty-derived JSON assembly with two C oracles and guarded inputs."""

import argparse
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tempfile

import test_json_hand_asm as tree_asm
import test_json_straight as straight


Root = Path(__file__).resolve().parent
Allocators = straight.Harness.split('#define JSON_MALLOC')[0]
Reference = r'''
#define JSON_MALLOC trackedMalloc
#define JSON_REALLOC trackedRealloc
#define JSON_FREE trackedFree
#define JSON_DOCUMENT_NO_MAIN
#undef JSON_HAND_ASM
#define jsonParse referenceTreeParse
#define jsonDigest referenceTreeDigest
#define jsonDrop referenceTreeDrop
#define jsonDocumentParse oracleParse
#define jsonDocumentDigest oracleDigest
#define jsonDocumentDrop oracleDrop
#include "json_document_hand.c"
#undef jsonParse
#undef jsonDigest
#undef jsonDrop
#undef jsonDocumentParse
#undef jsonDocumentDigest
#undef jsonDocumentDrop
extern bool jsonDocumentParse(const unsigned char *, size_t,
                              JsonDocument *, JsonError *);
extern uint64_t jsonDocumentDigest(const JsonDocument *);
extern void jsonDocumentDrop(JsonDocument *);
/* The frozen generated-C adapter is compiled in a separate translation unit. */
extern bool referenceParse(const unsigned char *, size_t,
                           JsonDocument *, JsonError *);
extern uint64_t referenceDigest(const JsonDocument *);
extern void referenceDrop(JsonDocument *);
'''

Harness = r'''
struct Case {
  const unsigned char *data;
  size_t size;
  int valid;
  uint64_t digest;
};
CASES
static size_t failureChecks, digestFailureChecks, differentialChecks, guardChecks;

/* Compare fields rather than structure padding, including all decoded bytes. */
static void sameDocument(const JsonDocument *expected,
                         const JsonDocument *actual) {
  assert(expected->length == actual->length);
  assert(expected->capacity == actual->capacity);
  assert(expected->byteLength == actual->byteLength);
  assert(expected->byteCapacity == actual->byteCapacity);
  assert(!expected->byteLength ||
         !memcmp(expected->bytes, actual->bytes, expected->byteLength));
  for (size_t i = 0; i < expected->length; ++i) {
    const JsonDocumentNode *a = &expected->nodes[i], *b = &actual->nodes[i];
    assert(a->kind == b->kind && a->boolean == b->boolean);
    assert(a->offset == b->offset && a->limit == b->limit);
    assert(a->nameOffset == b->nameOffset && a->nameLimit == b->nameLimit);
    assert(a->after == b->after);
  }
}

/* Diagnostic storage differs between C translation units; compare its text. */
static void sameError(const JsonError *expected, const JsonError *actual) {
  assert(expected->offset == actual->offset);
  assert(!!expected->message == !!actual->message);
  if (expected->message) assert(!strcmp(expected->message, actual->message));
}

/* Failed parses and repeated drops must leave no owned allocation. */
static void emptyDocument(const JsonDocument *doc) {
  assert(!doc->nodes && !doc->length && !doc->capacity);
  assert(!doc->bytes && !doc->byteLength && !doc->byteCapacity);
}

/* Compare success, owned data, checksum, and precise syntax diagnostics. */
static int differential(const unsigned char *data, size_t size) {
  JsonDocument expected = {0}, actual = {0}, oracle = {0};
  JsonError expectedError = {0}, actualError = {0}, oracleError = {0};
  failAt = 0;
  attempts = 0;
  int valid = referenceParse(data, size, &expected, &expectedError);
  size_t parseAllocations = attempts;
  attempts = 0;
  assert(jsonDocumentParse(data, size, &actual, &actualError) == valid);
  assert(attempts == parseAllocations);
  sameError(&expectedError, &actualError);
  /* Hand C independently checks JSON semantics, not layout or diagnostics. */
  assert(oracleParse(data, size, &oracle, &oracleError) == valid);
  if (valid) {
    sameDocument(&expected, &actual);
    attempts = 0;
    uint64_t digest = referenceDigest(&expected);
    size_t digestAllocations = attempts;
    attempts = 0;
    assert(jsonDocumentDigest(&actual) == digest);
    assert(attempts == digestAllocations);
    assert(oracleDigest(&oracle) == digest);
    assert(oracleDigest(&actual) == digest);
  }
  else {
    emptyDocument(&expected);
    emptyDocument(&actual);
    assert(expectedError.message && actualError.message);
  }
  referenceDrop(&expected);
  jsonDocumentDrop(&actual);
  oracleDrop(&oracle);
  emptyDocument(&actual);
  assert(live == 0);
  ++differentialChecks;
  return valid;
}

/* The generated digest owns a temporary stack and can fail independently. */
static void digestFailures(JsonDocument *doc, uint64_t digest) {
  JsonDocument before = *doc;
  size_t owned = live;
  attempts = 0;
  failAt = 0;
  assert(jsonDocumentDigest(doc) == digest);
  size_t allocations = attempts;
  attempts = 0;
  assert(referenceDigest(doc) == digest);
  assert(attempts == allocations && live == owned);
  for (size_t failure = 1; failure <= allocations; ++failure) {
    attempts = 0;
    failAt = failure;
    assert(jsonDocumentDigest(doc) == UINT64_MAX);
    size_t failedAttempts = attempts;
    assert(live == owned && !memcmp(&before, doc, sizeof(before)));
    attempts = 0;
    assert(referenceDigest(doc) == UINT64_MAX);
    assert(attempts == failedAttempts && live == owned);
    assert(!memcmp(&before, doc, sizeof(before)));
    failAt = 0;
    assert(oracleDigest(doc) == digest);
    assert(jsonDocumentDigest(doc) == digest);
    assert(live == owned);
    ++digestFailureChecks;
  }
  failAt = 0;
}

/* Exercise the corpus against Python and every allocation failure point. */
static void check(struct Case test, size_t index) {
  JsonDocument doc = {0};
  JsonError error = {0};
  unsigned char *input = malloc(test.size ? test.size : 1);
  assert(input);
  memcpy(input, test.data, test.size);
  attempts = 0;
  failAt = 0;
  int result = jsonDocumentParse(input, test.size, &doc, &error);
  size_t allocations = attempts;
  if (result != test.valid) {
    fprintf(stderr, "case %zu: expected %d, got %d at %zu: %s\n",
      index, test.valid, result, error.offset,
      error.message ? error.message : "");
    abort();
  }
  /* A successful document owns both numeric spelling and decoded strings. */
  memset(input, 0xa5, test.size);
  free(input);
  if (result) digestFailures(&doc, test.digest);
  else {
    emptyDocument(&doc);
    assert(error.message && error.offset <= test.size);
  }
  jsonDocumentDrop(&doc);
  jsonDocumentDrop(&doc);
  emptyDocument(&doc);
  assert(live == 0);
  assert(differential(test.data, test.size) == test.valid);

  /* Raw assembly cannot be ASan-instrumented, so protect both input ends. */
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t span = ((test.size + page - 1) / page + 1) * page;
  unsigned char *mapping = mmap(NULL, span + 2 * page,
    PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  assert(mapping != MAP_FAILED);
  assert(!mprotect(mapping, page, PROT_NONE));
  assert(!mprotect(mapping + page + span, page, PROT_NONE));
  for (int side = 0; side < 2; ++side) {
    unsigned char *bounded = side ? mapping + page + span - test.size
                                  : mapping + page;
    memcpy(bounded, test.data, test.size);
    assert(differential(bounded, test.size) == test.valid);
    ++guardChecks;
  }
  assert(!munmap(mapping, span + 2 * page));

  for (size_t failure = 1; failure <= allocations; ++failure) {
    attempts = 0;
    failAt = failure;
    assert(!jsonDocumentParse(test.data, test.size, &doc, &error));
    size_t failedAttempts = attempts;
    emptyDocument(&doc);
    assert(error.message && error.offset <= test.size);
    jsonDocumentDrop(&doc);
    assert(live == 0);
    JsonDocument reference = {0};
    JsonError expected = {0};
    attempts = 0;
    assert(!referenceParse(test.data, test.size, &reference, &expected));
    assert(attempts == failedAttempts);
    emptyDocument(&reference);
    sameError(&expected, &error);
    referenceDrop(&reference);
    assert(live == 0);
    ++failureChecks;
  }
  failAt = 0;
}

/* Keep malformed and mutated JSON against guard pages in both directions. */
static void randomCases(void) {
  unsigned state = 17;
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  unsigned char *mapping = mmap(NULL, 3 * page, PROT_READ | PROT_WRITE,
    MAP_PRIVATE | MAP_ANON, -1, 0);
  assert(mapping != MAP_FAILED);
  assert(!mprotect(mapping, page, PROT_NONE));
  assert(!mprotect(mapping + 2 * page, page, PROT_NONE));
  static const unsigned char seed[] =
    "{\"s\":\"ASCII string \\u00e9 \\n \\uD83D\\uDE03\","
    "\"a\":[1.20e-3,true,false,null,{\"x\":\"a\\u0000b\"}]}";
  for (size_t trial = 0; trial < 20000; ++trial) {
    state = state * 1664525u + 1013904223u;
    size_t size = trial % 4 == 0 ? sizeof(seed) - 1 : state % 2048;
    unsigned char *data = trial & 1 ? mapping + page
                                    : mapping + 2 * page - size;
    if (trial % 4 == 0) {
      memcpy(data, seed, size);
      size_t edits = 1 + (state >> 16) % 4;
      for (size_t i = 0; i < edits; ++i) {
        state = state * 1664525u + 1013904223u;
        data[state % size] = state >> 24;
      }
    } else {
      for (size_t i = 0; i < size; ++i) {
        state = state * 1664525u + 1013904223u;
        data[i] = trial % 3 == 0 ? 32 + state % 96 : state >> 24;
      }
      if (size && trial % 3 != 0) {
        data[0] = '"';
        if (trial % 2) data[size - 1] = '"';
      }
    }
    differential(data, size);
    ++guardChecks;
  }
  assert(!munmap(mapping, 3 * page));
}

/* Check reused documents, nullable diagnostics, and the exported ARM64 ABI. */
static void lifecycle(void) {
  JsonDocument doc = {0}, reference = {0};
  JsonError error = {0}, expected = {0};
  const unsigned char input[] = "{\"a\":[\"owned\",1,{}]}";
  assert(jsonDocumentParse(input, sizeof(input) - 1, &doc, NULL));
  assert(referenceParse(input, sizeof(input) - 1, &reference, NULL));
  sameDocument(&reference, &doc);
  assert(jsonDocumentParse((const unsigned char *)"true", 4, &doc, &error));
  assert(referenceParse((const unsigned char *)"true", 4, &reference, &expected));
  sameDocument(&reference, &doc);
  sameError(&expected, &error);
  assert(doc.length == 1 && doc.nodes[0].kind == JsonBool);
  assert(jsonDocumentParse(input, sizeof(input) - 1, &doc, &error));
  assert(referenceParse(input, sizeof(input) - 1, &reference, &expected));
  sameDocument(&reference, &doc);
  assert(!jsonDocumentParse((const unsigned char *)"[", 1, &doc, NULL));
  assert(!referenceParse((const unsigned char *)"[", 1, &reference, NULL));
  emptyDocument(&reference);
  emptyDocument(&doc);
  assert(live == 0);
  assert(!jsonDocumentParse(NULL, 1, &doc, &error));
  assert(!referenceParse(NULL, 1, &reference, &expected));
  sameError(&expected, &error);
  assert(error.message && !strcmp(error.message, "Null input"));
  assert(!jsonDocumentParse(NULL, 0, &doc, &error));
  assert(!referenceParse(NULL, 0, &reference, &expected));
  sameError(&expected, &error);
  assert(!jsonDocumentParse(input, SIZE_MAX, &doc, &error));
  assert(!referenceParse(input, SIZE_MAX, &reference, &expected));
  sameError(&expected, &error);
  assert(error.offset == 0 && error.message);
  emptyDocument(&reference);
  emptyDocument(&doc);
  referenceDrop(&reference);
  assert(live == 0);
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentParse,
    (uintptr_t)input, sizeof(input) - 1, (uintptr_t)&doc, (uintptr_t)&error));
  assert(doc.length);
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentDigest,
    (uintptr_t)&doc, 0, 0, 0));
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentDrop,
    (uintptr_t)&doc, 0, 0, 0));
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentParse,
    (uintptr_t)"[", 1, (uintptr_t)&doc, (uintptr_t)&error));
  emptyDocument(&doc);
  assert(live == 0);
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentDrop,
    (uintptr_t)&doc, 0, 0, 0));
}

int main(void) {
  for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i)
    check(cases[i], i);
  randomCases();
  lifecycle();
  assert(live == 0);
  printf("%zu Python-oracle cases; %zu dual-C differential checks; "
         "%zu guarded inputs; %zu parse and %zu digest allocation failures passed\n",
         sizeof(cases) / sizeof(cases[0]), differentialChecks,
         guardChecks, failureChecks, digestFailureChecks);
  puts("Moving allocations, ownership, exact nodes/bytes/errors "
       "and ARM64 ABI passed");
  return 0;
}
'''


def cases():
  """Extend the JSON grammar corpus across ASCII copy and pool boundaries."""
  result = straight.cases()
  sizes = list(range(41)) + [63, 64, 65, 127, 128, 129, 255, 256, 257,
                              511, 512, 513, 4095, 4096, 4097, 65535]
  for size in sizes:
    text = b'a' * size
    for suffix in (b'', br'\n', br'\u0000', 'é😃'.encode()):
      data = b'{"' + text + b'":"' + text + suffix + b'"}'
      result.append((f'boundary-{size}-{suffix.hex()}', data,
                     straight.checksum(data)))
  data = b'[' + b','.join([straight.oracle.RecordText.encode()] * 128) + b']'
  result.append(('benchmark-fixture', data, straight.checksum(data)))
  for depth in (1, 2, 5, 16, 128):
    # Close several nested containers before processing the next sibling.
    for data in (
        b'[' + b'[' * depth + b'"tail"' + b']' * depth +
        b',true,[],{},[false]]',
        b'{"chain":' + b'{"k":' * depth + b'[]' + b'}' * depth +
        b',"after":[{},[],null]}'):
      result.append((f'closing-stack-{depth}-{len(data)}', data,
                     straight.checksum(data)))
  return result


def main():
  """Build the sanitized C oracle and harness with the selected assembly."""
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument('--assembly', type=Path,
                      default=Root / 'arm64/json_document_hand.S')
  parser.add_argument('--reference-c', type=Path,
                      default=Root / 'arm64/json_document_nifty_adapter.c',
                      help='Frozen generated-C adapter for exact comparison')
  parser.add_argument('--suite', type=Path,
                      help='Optional JSONTestSuite test_parsing directory')
  options = parser.parse_args()
  if platform.system() != 'Darwin' or platform.machine() != 'arm64':
    print('SKIP: JSON document assembly tests require macOS ARM64')
    return
  tests = cases()
  if options.suite:
    paths = sorted(options.suite.glob('*.json'))
    if not paths:
      parser.error('--suite contains no JSON files')
    for path in paths:
      data = path.read_bytes()
      if path.name.startswith('y_'):
        tests.append((path.name, data, straight.checksum(data)))
      elif path.name.startswith('n_'):
        tests.append((path.name, data, None))
  rows = []
  for name, data, expected in tests:
    encoded = ','.join(str(byte) for byte in data) or '0'
    rows.append(f'{{(const unsigned char[]){{{encoded}}}, {len(data)}, '
                f'{int(expected is not None)}, {expected or 0}}}, /* {name} */')
  source = Allocators + Reference + tree_asm.abi_probe() + Harness.replace(
    'CASES', 'static struct Case cases[] = {\n' + '\n'.join(rows) + '\n};')
  compiler = os.environ.get('CC') or shutil.which('cc')
  if not compiler:
    raise RuntimeError('A C compiler is required (set CC)')
  with tempfile.TemporaryDirectory(prefix='json-document-asm-') as temporary:
    directory = Path(temporary)
    harness = directory / 'harness.c'
    harness.write_text(source, encoding='utf-8')
    assembly = directory / 'implementation.s'
    contents = options.assembly.read_text(encoding='utf-8')
    for original, replacement in (('malloc', 'jsonAsmTestMalloc'),
                                   ('realloc', 'jsonAsmTestRealloc'),
                                   ('free', 'jsonAsmTestFree')):
      contents = re.sub(r'(?m)(\b(?:bl|b)\s+)_' + original + r'\b',
                        r'\1_' + replacement, contents)
    assembly.write_text(contents, encoding='utf-8')
    object_path = directory / 'implementation.o'
    subprocess.run([compiler, '-c', str(assembly), '-o', str(object_path)],
                   check=True, timeout=60)
    reference_object = directory / 'reference.o'
    reference_command = [compiler, '-std=c11', '-O1', '-g',
                         '-fsanitize=address,undefined',
                         '-fno-omit-frame-pointer', '-fno-strict-aliasing',
                         '-DjsonDocumentParse=referenceParse',
                         '-DjsonDocumentDigest=referenceDigest',
                         '-DjsonDocumentDrop=referenceDrop',
                         '-Dmalloc=jsonAsmTestMalloc',
                         '-Drealloc=jsonAsmTestRealloc',
                         '-Dfree=jsonAsmTestFree',
                         '-c', str(options.reference_c),
                         '-o', str(reference_object)]
    subprocess.run(reference_command, check=True, timeout=120)
    executable = directory / 'harness'
    command = [compiler, '-std=c11', '-O1', '-g', '-Wall', '-Wextra',
               '-DJSON_HAND_ASM', '-D_DARWIN_C_SOURCE', '-I', str(Root),
               '-fsanitize=address,undefined', '-fno-omit-frame-pointer',
               str(harness), str(object_path), str(reference_object),
               '-o', str(executable)]
    subprocess.run(command, check=True, timeout=120)
    result = subprocess.run([str(executable)], capture_output=True,
                            text=True, timeout=120)
    if result.returncode or result.stderr:
      raise AssertionError(f'harness exited {result.returncode}:\n' +
                           result.stdout + result.stderr)
    print(result.stdout.strip())
    print('Address/undefined sanitizers: enabled for both C oracles and harness')


if __name__ == '__main__':
  main()
