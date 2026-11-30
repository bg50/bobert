/*
 * boot.c - the only C in the system.
 *
 * It plays the role a real OS gives to its assembly boot stub and HAL:
 *
 *   1. Device ports.  Every `extern "hw"` function the March kernel declares
 *      (lib/hw.march) is defined here and forwarded to a WebAssembly import
 *      in the "hw" module, which the host machine (host/machine.mjs) supplies.
 *   2. Kernel entry.  The kernel hands us its state and its interrupt handler
 *      once (hw_install); the machine then raises interrupts by calling the
 *      exported kernel_irq(), which runs `state = handler(state)`.
 *   3. Garbage collection.  Between interrupts no March frame is live, so the
 *      kernel state and handler are the only roots: we collect there.
 *   4. Runtime gaps.  March 0.8.0's freestanding wasm runtime does not define
 *      a few symbols the compiler emits; they are provided at the bottom.
 */
#include <stddef.h>
#include <stdint.h>

/* March heap string, as laid out by runtime/march_runtime_wasm.c. */
typedef struct {
    int64_t rc;
    int32_t tag;
    int32_t pad;
    int64_t length;
    char *data;
} march_string;

void *march_alloc(int64_t size);
void march_wasm_heap_collect(void *const *roots, size_t count);
uint32_t march_wasm_heap_live_bytes(void);

#define HW_IMPORT(name) __attribute__((import_module("hw"), import_name(name)))

HW_IMPORT("con_write") void host_con_write(const char *bytes, int32_t len);
HW_IMPORT("kbd_read") int32_t host_kbd_read(void);
HW_IMPORT("clock_ms") double host_clock_ms(void);
HW_IMPORT("rtc_secs") double host_rtc_secs(void);
HW_IMPORT("disk_size") int32_t host_disk_size(void);
HW_IMPORT("disk_read") void host_disk_read(char *into);
HW_IMPORT("disk_write") void host_disk_write(const char *bytes, int32_t len);
HW_IMPORT("power") void host_power(int32_t action);
HW_IMPORT("panic") void host_panic(const char *bytes, int32_t len);

static march_string *new_string(int64_t len) {
    char *data = march_alloc(len + 1);
    march_string *s = march_alloc(sizeof(march_string));
    s->length = len;
    s->data = data;
    return s;
}

/* ── Kernel entry ───────────────────────────────────────────────────── */

enum { ROOT_STATE, ROOT_HANDLER, ROOT_COUNT };
static void *roots[ROOT_COUNT];
static int64_t irq_line;   /* why the kernel was entered */
static int64_t wake_ms;    /* when it wants to be entered again */
static int64_t entries;
static uint32_t live_bytes;

typedef void *(*handler_fn)(void *closure, void *state);

void hw_install(void *state, void *handler) {
    roots[ROOT_STATE] = state;
    roots[ROOT_HANDLER] = handler;
}

/* Raise an interrupt. Returns how long the machine may sleep before the next
 * timer interrupt: 0 = re-enter at once, n = in n ms, -1 = until a device
 * interrupt. */
__attribute__((export_name("kernel_irq"))) int32_t kernel_irq(int32_t line) {
    if (!roots[ROOT_HANDLER]) return -1;
    irq_line = line;
    wake_ms = -1;
    /* A March closure keeps its apply function at offset 16. */
    handler_fn apply = *(handler_fn *)((char *)roots[ROOT_HANDLER] + 16);
    roots[ROOT_STATE] = apply(roots[ROOT_HANDLER], roots[ROOT_STATE]);
    entries++;
    march_wasm_heap_collect(roots, ROOT_COUNT);
    live_bytes = march_wasm_heap_live_bytes();
    return (int32_t)wake_ms;
}

/* ── Device ports (lib/hw.march) ────────────────────────────────────── */

int64_t hw_irq(void) { return irq_line; }
void hw_set_wake(int64_t ms) { wake_ms = ms; }

void hw_con_write(void *s) {
    march_string *str = s;
    if (str->length > 0) host_con_write(str->data, (int32_t)str->length);
}

int64_t hw_kbd_read(void) { return host_kbd_read(); }
int64_t hw_clock_ms(void) { return (int64_t)host_clock_ms(); }
int64_t hw_rtc_secs(void) { return (int64_t)host_rtc_secs(); }

void *hw_disk_load(void) {
    int32_t size = host_disk_size();
    march_string *s = new_string(size > 0 ? size : 0);
    if (size > 0) host_disk_read(s->data);
    return s;
}

void hw_disk_save(void *s) {
    march_string *str = s;
    host_disk_write(str->data, (int32_t)str->length);
}

void hw_power(int64_t action) { host_power((int32_t)action); }

int64_t hw_mem_live(void) { return live_bytes; }
int64_t hw_mem_total(void) { return (int64_t)__builtin_wasm_memory_size(0) * 65536; }
int64_t hw_irq_count(void) { return entries; }

/* ── String primitives the kernel's Str library is built on ─────────── */

/* A one-byte string. */
void *hw_chr(int64_t byte) {
    march_string *s = new_string(1);
    s->data[0] = (char)byte;
    return s;
}

/* The byte at index i, or -1 outside the string. */
int64_t hw_byte_at(void *s, int64_t i) {
    march_string *str = s;
    if (i < 0 || i >= str->length) return -1;
    return (unsigned char)str->data[i];
}

/* First index >= from of the byte, or -1. */
int64_t hw_find_byte(void *s, int64_t byte, int64_t from) {
    march_string *str = s;
    for (int64_t i = from < 0 ? 0 : from; i < str->length; i++)
        if ((unsigned char)str->data[i] == (unsigned char)byte) return i;
    return -1;
}

/* ── Symbols March 0.8.0's wasm runtime leaves undefined ────────────── */

void march_panic_user(void *s) {
    march_string *str = s;
    host_panic(str->data, (int32_t)str->length);
    __builtin_trap();
}

int64_t march_string_byte_at(void *s, int64_t i) { return hw_byte_at(s, i); }

/* Capability checks guard IO the freestanding kernel never performs through
 * the standard library; all its authority comes from the "hw" imports. */
int64_t march_cap_check_raw(void *kind, void *target) { (void)kind; (void)target; return 1; }
void *march_cap_layers(void) { return 0; }
void *march_cap_cwd(void) { return 0; }

/* The type-erased `to_string` needs runtime type tables this runtime lacks.
 * The kernel only ever renders Int and String, which are statically typed. */
void *march_value_to_string(void *v) { return v; }
