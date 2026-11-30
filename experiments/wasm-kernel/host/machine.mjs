// machine.mjs - the "hardware" the kernel runs on.
//
// A Machine owns one WebAssembly instance of the kernel image and wires its
// device ports to whatever the embedder provides: a console sink, a disk
// image store, and a clock. It contains no OS logic. Its only jobs are to
// deliver interrupts and to honour the kernel's request for the next timer
// tick. The same class drives the Node terminal, the browser page and tests.

export const IRQ = { BOOT: 0, KEYBOARD: 1, TIMER: 2 };
export const POWER = { OFF: 0, REBOOT: 1 };

const encoder = new TextEncoder();

export class Machine {
  /**
   * @param {object} opts
   * @param {BufferSource} opts.image        compiled kernel (bobert.wasm)
   * @param {(bytes: Uint8Array) => void} opts.onConsole   screen output
   * @param {{load(): Uint8Array|null, save(bytes: Uint8Array): void}} [opts.disk]
   * @param {(action: number) => void} [opts.onPower]      halt / reboot request
   * @param {() => number} [opts.now]        monotonic ms (tests inject a fake)
   * @param {(fn: () => void, ms: number) => any} [opts.setTimer]
   * @param {(handle: any) => void} [opts.clearTimer]
   */
  constructor(opts) {
    this.opts = opts;
    this.kbd = [];
    this.timer = null;
    this.running = false;
    this.halted = false;
    this.now = opts.now ?? (() => performance.now());
    this.setTimer = opts.setTimer ?? ((fn, ms) => setTimeout(fn, ms));
    this.clearTimer = opts.clearTimer ?? ((h) => clearTimeout(h));
    this.disk = opts.disk ?? { load: () => null, save: () => {} };
  }

  async boot() {
    const t0 = this.now();
    let pendingDisk = null;
    const mem = () => new Uint8Array(this.instance.exports.memory.buffer);
    const hw = {
      con_write: (ptr, len) => this.opts.onConsole(mem().slice(ptr, ptr + len)),
      kbd_read: () => (this.kbd.length ? this.kbd.shift() : -1),
      clock_ms: () => this.now() - t0,
      rtc_secs: () => Math.floor(Date.now() / 1000),
      disk_size: () => {
        pendingDisk = this.disk.load();
        return pendingDisk ? pendingDisk.length : 0;
      },
      disk_read: (ptr) => {
        if (pendingDisk) mem().set(pendingDisk, ptr);
        pendingDisk = null;
      },
      disk_write: (ptr, len) => this.disk.save(mem().slice(ptr, ptr + len)),
      power: (action) => {
        this.halted = true;
        this.powerAction = action;
      },
      panic: (ptr, len) => {
        const msg = new TextDecoder().decode(mem().slice(ptr, ptr + len));
        this.opts.onConsole(encoder.encode(`\r\nKERNEL PANIC: ${msg}\r\n`));
        this.halted = true;
      },
    };
    const { instance } = await WebAssembly.instantiate(this.opts.image, { hw });
    this.instance = instance;
    instance.exports._start(); // runs the kernel's main, which installs it
    this.interrupt(IRQ.BOOT);
    return this;
  }

  /** Type on the keyboard. Accepts a string or raw bytes. */
  key(input) {
    const bytes = typeof input === "string" ? encoder.encode(input) : input;
    for (const b of bytes) this.kbd.push(b);
    this.interrupt(IRQ.KEYBOARD);
  }

  /** Enter the kernel on an interrupt line, then arm the timer it asks for. */
  interrupt(line) {
    if (this.halted || this.running) return;
    if (this.timer !== null) {
      this.clearTimer(this.timer);
      this.timer = null;
    }
    this.running = true;
    let wake;
    try {
      wake = this.instance.exports.kernel_irq(line);
    } catch (err) {
      this.halted = true;
      this.opts.onConsole(encoder.encode(`\r\nMACHINE CHECK: ${err.message}\r\n`));
      this.running = false;
      this.opts.onPower?.(POWER.OFF);
      return;
    }
    this.running = false;
    if (this.halted) {
      this.opts.onPower?.(this.powerAction ?? POWER.OFF);
      return;
    }
    if (wake >= 0) {
      this.timer = this.setTimer(() => {
        this.timer = null;
        this.interrupt(IRQ.TIMER);
      }, wake);
    }
  }

  /** True when the kernel is waiting for a device, with no timer pending. */
  get idle() {
    return this.timer === null && !this.running;
  }
}
