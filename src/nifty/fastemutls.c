/* Thread-local storage lookups for MinGW builds.
 *
 * MinGW GCC implements thread-local variables through libgcc's emulated TLS,
 * whose lookup goes through winpthreads (a once-guard, a spin lock, and a key
 * lookup) on every access. Nim reads a thread-local error flag in nearly every
 * procedure, so that path dominated calls into the native runtime.
 *
 * This file defines the same two entry points with one Win32 TLS slot holding a
 * per-thread table. The common case reads the slot from the thread block and
 * indexes the table. Objects keep libgcc's layout, so no caller changes.
 */
#if defined(_WIN32) && defined(__GNUC__) && defined(__x86_64__)
#include <windows.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

typedef struct {
  size_t size;
  size_t align;
  union { size_t offset; void *pointer; } location;
  void *initial;
} EmutlsObject;

typedef struct {
  size_t count;
  void *items[];
} EmutlsTable;

static DWORD tableSlot = TLS_OUT_OF_INDEXES;
static volatile LONG guard;
static size_t objectCount;

static inline EmutlsTable *currentTable(void) {
  /* Reading the slot directly leaves the thread's last error code intact. */
  if (tableSlot < 64)
    return (EmutlsTable *)__readgsqword(0x1480 + 8 * tableSlot);
  DWORD saved = GetLastError();
  EmutlsTable *table = (EmutlsTable *)TlsGetValue(tableSlot);
  SetLastError(saved);
  return table;
}

static void lockGuard(void) {
  while (InterlockedExchange(&guard, 1) != 0)
    Sleep(0);
}

static void unlockGuard(void) {
  InterlockedExchange(&guard, 0);
}

static void *createObject(EmutlsObject *object) {
  size_t align = object->align < sizeof(void *) ? sizeof(void *) : object->align;
  void *memory = _aligned_malloc(object->size ? object->size : 1, align);
  if (memory == NULL)
    abort();
  if (object->initial)
    memcpy(memory, object->initial, object->size);
  else
    memset(memory, 0, object->size);
  return memory;
}

static __attribute__((noinline)) void *slowAddress(EmutlsObject *object) {
  DWORD saved = GetLastError();
  lockGuard();
  if (tableSlot == TLS_OUT_OF_INDEXES) {
    tableSlot = TlsAlloc();
    if (tableSlot == TLS_OUT_OF_INDEXES)
      abort();
  }
  size_t offset = object->location.offset;
  if (offset == 0) {
    offset = ++objectCount;
    __atomic_store_n(&object->location.offset, offset, __ATOMIC_RELEASE);
  }
  unlockGuard();
  EmutlsTable *table = (EmutlsTable *)TlsGetValue(tableSlot);
  if (table == NULL || table->count < offset) {
    size_t previous = table ? table->count : 0;
    size_t count = offset + 32;
    table = (EmutlsTable *)realloc(table,
      sizeof(EmutlsTable) + count * sizeof(void *));
    if (table == NULL)
      abort();
    memset(table->items + previous, 0, (count - previous) * sizeof(void *));
    table->count = count;
    TlsSetValue(tableSlot, table);
  }
  void *memory = table->items[offset - 1];
  if (memory == NULL) {
    memory = createObject(object);
    table->items[offset - 1] = memory;
  }
  SetLastError(saved);
  return memory;
}

void *__emutls_get_address(EmutlsObject *object) {
  size_t offset = __atomic_load_n(&object->location.offset, __ATOMIC_ACQUIRE);
  if (__builtin_expect(offset != 0, 1)) {
    EmutlsTable *table = currentTable();
    if (__builtin_expect(table != NULL && offset <= table->count, 1)) {
      void *memory = table->items[offset - 1];
      if (__builtin_expect(memory != NULL, 1))
        return memory;
    }
  }
  return slowAddress(object);
}

void __emutls_register_common(EmutlsObject *object, size_t size, size_t align,
    void *initial) {
  if (object->size < size) {
    object->size = size;
    object->initial = NULL;
  }
  if (object->align < align)
    object->align = align;
  if (initial && size == object->size)
    object->initial = initial;
}

/* Release a finished thread's table. A later lookup on the same thread simply
 * builds a new one. */
static void NTAPI threadDetached(PVOID module, DWORD reason, PVOID reserved) {
  (void)module;
  (void)reserved;
  if (reason != DLL_THREAD_DETACH || tableSlot == TLS_OUT_OF_INDEXES)
    return;
  EmutlsTable *table = (EmutlsTable *)TlsGetValue(tableSlot);
  if (table == NULL)
    return;
  TlsSetValue(tableSlot, NULL);
  for (size_t i = 0; i < table->count; i++)
    if (table->items[i])
      _aligned_free(table->items[i]);
  free(table);
}

__attribute__((section(".CRT$XLF"), used))
static PIMAGE_TLS_CALLBACK emutlsThreadCallback = threadDetached;
#endif
