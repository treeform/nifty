// Worker thread entry for multi-threaded Nifty WASM64 modules.
import { parentPort, workerData } from 'node:worker_threads';
import { writeSync } from 'node:fs';
import { makeWasiImports, WasiExit } from './host.mjs';

const { module, memory, tid, arg, directIo } = workerData;

function writeBytes(span, fd) {
  const copy = new Uint8Array(span.byteLength);
  copy.set(span);
  if (directIo) {
    let offset = 0;
    while (offset < copy.length) {
      const written = writeSync(fd, copy, offset, copy.length - offset);
      if (written <= 0) throw new Error('Output write made no progress');
      offset += written;
    }
  } else {
    parentPort.postMessage({ type: 'write', fd, bytes: copy }, [copy.buffer]);
  }
}

try {
  const instance = new WebAssembly.Instance(module, {
    env: { memory },
    wasi_snapshot_preview1: makeWasiImports(() => memory, writeBytes),
    wasi: {
      'thread-spawn'() {
        return -1;
      }
    }
  });
  const cStackTop = instance.exports.nf_thread_c_stack(arg);
  instance.exports._emscripten_stack_restore(cStackTop);
  instance.exports.wasi_thread_start(tid, arg);
} catch (error) {
  if (error instanceof WasiExit) {
    parentPort.postMessage({ type: 'exit', status: error.status });
  } else {
    writeSync(2, `nifty wasm64 worker error: ${error?.stack || error}\n`);
    throw error;
  }
}
