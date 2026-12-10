// Supplies preview1 and real-thread (worker_threads + SharedArrayBuffer)
// imports used by single-threaded and multi-threaded Nifty WASM64 modules.
import { Worker } from 'node:worker_threads';

export class WasiExit extends Error {
  constructor(status) {
    super(`WASM program exited with status ${status}`);
    this.status = status;
  }
}

export function makeWasiImports(getMemory, write) {
  return {
    proc_exit(status) {
      throw new WasiExit(status >>> 0);
    },
    clock_time_get(clock, precision, address) {
      address = Number(address) >>> 0;
      const memory = getMemory();
      const view = new DataView(memory.buffer);
      if (address + 8 > view.byteLength) return 21;
      let timestamp;
      switch (clock) {
        case 0:
          timestamp = BigInt(Date.now()) * 1000000n;
          break;
        case 1:
          timestamp = process.hrtime.bigint();
          break;
        case 2:
        case 3: {
          const usage = process.cpuUsage();
          timestamp = BigInt(usage.user + usage.system) * 1000n;
          break;
        }
        default:
          return 28;
      }
      view.setBigUint64(address, timestamp, true);
      return 0;
    },
    fd_write(fd, vectors, count, written) {
      if (fd !== 1 && fd !== 2) return 8;
      vectors = Number(vectors) >>> 0;
      count = Number(count) >>> 0;
      written = Number(written) >>> 0;
      const memory = getMemory();
      const view = new DataView(memory.buffer);
      if (vectors + count * 8 > view.byteLength ||
          written + 4 > view.byteLength) return 21;
      const spans = [];
      let total = 0;
      for (let i = 0; i < count; i++) {
        const start = view.getUint32(vectors + i * 8, true);
        const size = view.getUint32(vectors + i * 8 + 4, true);
        if (start + size > view.byteLength) return 21;
        total += size;
        if (total > 0xffffffff) return 61;
        const copy = new Uint8Array(size);
        copy.set(new Uint8Array(memory.buffer, start, size));
        spans.push(copy);
      }
      for (const span of spans) write(span, fd);
      view.setUint32(written, total, true);
      return 0;
    }
  };
}

function importsSharedMemory(module) {
  return WebAssembly.Module.imports(module).some(
    (item) => item.module === 'env' && item.name === 'memory' && item.kind === 'memory'
  );
}

// The WASI preview1 boundary uses 32-bit pointers, even with memory64 storage.
export function createInstance(module, write, options = {}) {
  let memory;
  const workers = [];
  let workerError = null;
  let workerExit = null;
  const shared = importsSharedMemory(module);
  const imports = {
    wasi_snapshot_preview1: makeWasiImports(() => memory, write)
  };
  if (shared) {
    // 16 MiB initial (256 pages), 2 GiB max (32768 pages), shared memory64.
    memory = new WebAssembly.Memory({
      initial: 256n,
      maximum: 32768n,
      shared: true,
      address: 'i64'
    });
    let nextTid = 1;
    const workerUrl = new URL('./worker.mjs', import.meta.url);
    imports.env = { memory };
    imports.wasi = {
      'thread-spawn'(arg) {
        const tid = nextTid++;
        const worker = new Worker(workerUrl, {
          workerData: {
            module,
            memory,
            tid,
            arg,
            directIo: Boolean(options.directIo)
          }
        });
        worker.on('message', (msg) => {
          if (msg.type === 'write') {
            write(msg.bytes, msg.fd);
          } else if (msg.type === 'exit' && workerExit === null) {
            workerExit = msg.status;
          }
        });
        worker.on('error', (err) => {
          if (workerError === null) workerError = err;
        });
        workers.push(worker);
        return tid;
      }
    };
  }
  const instance = new WebAssembly.Instance(module, imports);
  if (!shared) {
    memory = instance.exports.memory;
    if (!(memory instanceof WebAssembly.Memory)) {
      throw new Error('WASM module must export its linear memory as memory');
    }
  }
  instance._niftyWorkers = workers;
  instance._niftyWorkerState = () => ({ workerError, workerExit });
  instance._niftyMemory = memory;
  return instance;
}

// Compilation can be completed separately from execution and instantiation.
export async function runWasm(bytes, write, options = {}) {
  const module = await WebAssembly.compile(bytes);
  const instance = createInstance(module, write, options);
  try {
    instance.exports._start();
  } catch (error) {
    if (!(error instanceof WasiExit) || error.status !== 0) {
      await Promise.allSettled(instance._niftyWorkers.map((w) => w.terminate()));
      throw error;
    }
  }
  await Promise.all(
    instance._niftyWorkers.map(
      (w) =>
        new Promise((resolve, reject) => {
          w.on('exit', (code) => {
            if (code === 0) resolve();
            else reject(new Error(`WASM worker exited with code ${code}`));
          });
          w.on('error', reject);
        })
    )
  );
  const { workerError, workerExit } = instance._niftyWorkerState();
  if (workerError !== null) throw workerError;
  if (workerExit !== null && workerExit !== 0) throw new WasiExit(workerExit);
  return instance;
}
