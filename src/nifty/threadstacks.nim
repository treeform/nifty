## Measures the machine stack left on the calling thread.

when defined(windows):
  proc currentThreadStackLimits(low, high: ptr uint)
      {.stdcall, importc: "GetCurrentThreadStackLimits", dynlib: "kernel32",
        raises: [], gcsafe.}
elif defined(macosx):
  type PthreadHandle {.importc: "pthread_t", header: "<pthread.h>".} = object
  proc pthreadSelf(): PthreadHandle
      {.importc: "pthread_self", header: "<pthread.h>", raises: [].}
  proc pthreadStackAddress(thread: PthreadHandle): pointer
      {.importc: "pthread_get_stackaddr_np", header: "<pthread.h>", raises: [].}
  proc pthreadStackSize(thread: PthreadHandle): csize_t
      {.importc: "pthread_get_stacksize_np", header: "<pthread.h>", raises: [].}
else:
  # Declared here because headers hide this extension without _GNU_SOURCE.
  {.emit: """/*INCLUDESECTION*/
#include <pthread.h>
extern int pthread_getattr_np(pthread_t thread, pthread_attr_t *attributes);
""".}
  type
    PthreadHandle {.importc: "pthread_t", header: "<pthread.h>".} = object
    PthreadAttributes {.importc: "pthread_attr_t", header: "<pthread.h>".} = object
  proc pthreadSelf(): PthreadHandle
      {.importc: "pthread_self", header: "<pthread.h>", raises: [].}
  proc pthreadAttributes(thread: PthreadHandle,
      attributes: ptr PthreadAttributes): cint
      {.importc: "pthread_getattr_np", nodecl, raises: [].}
  proc pthreadStack(attributes: ptr PthreadAttributes, address: ptr pointer,
      size: ptr csize_t): cint
      {.importc: "pthread_attr_getstack", header: "<pthread.h>", raises: [].}
  proc destroyAttributes(attributes: ptr PthreadAttributes): cint
      {.importc: "pthread_attr_destroy", header: "<pthread.h>",
        raises: [], discardable.}

proc remainingStack*(): int64 =
  ## Bytes between the current frame and the end of this thread's stack.
  ## Returns zero when the operating system cannot report the limits.
  var marker {.volatile.}: byte
  let current = cast[uint](addr marker)
  var lowest: uint
  when defined(windows):
    var highest: uint
    currentThreadStackLimits(addr lowest, addr highest)
  elif defined(macosx):
    let thread = pthreadSelf()
    lowest = cast[uint](pthreadStackAddress(thread)) - uint(pthreadStackSize(thread))
  else:
    var attributes: PthreadAttributes
    if pthreadAttributes(pthreadSelf(), addr attributes) != 0: return 0
    var address: pointer
    var size: csize_t
    if pthreadStack(addr attributes, addr address, addr size) == 0:
      lowest = cast[uint](address)
    destroyAttributes(addr attributes)
  if lowest == 0 or current <= lowest: 0'i64 else: int64(current - lowest)
