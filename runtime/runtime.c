/* C ABI for the single-threaded amd64 runtime. String values carry
 * (data, byte length). The eight bytes preceding data hold a reference
 * count. A zero count denotes immutable static storage. NULL denotes empty.
 * memcpy avoids imposing a C alignment or effective-type constraint on LLVM
 * constant byte arrays. Substrings cannot point into the middle of a buffer.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <fcntl.h>
#include <io.h>
#endif

_Static_assert(sizeof(size_t) == 8 && sizeof(void *) == 8, "requires 64-bit pointers and size_t");

static _Noreturn void panic(const char *message) {
    fprintf(stderr, "panic: runtime error: %s\n", message);
    exit(2);
}

_Noreturn void gc_divzero(void) { panic("integer divide by zero"); }
_Noreturn void gc_negshift(void) { panic("negative shift amount"); }
_Noreturn void gc_panic_exit(void) { exit(2); }
_Noreturn void gc_nil(void) { panic("invalid memory address or nil pointer dereference"); }

/* Native pointers may point inside an object or form cycles. Keep each
 * address stable until program exit. Its destructor drops owned string
 * fields, never other cells. This is separate from the SDK handle table. */
typedef struct gc_cell {
    struct gc_cell *next;
    void (*drop)(void *);
    unsigned char data[];
} gc_cell;

static gc_cell *cells;

static void dispose_cells(void) {
    while (cells) {
        gc_cell *cell = cells;
        cells = cell->next;
        if (cell->drop)
            cell->drop(cell->data);
        free(cell);
    }
}

void *gc_alloc_cell(uint64_t bytes, void (*drop)(void *)) {
    if (!cells && atexit(dispose_cells) != 0)
        panic("cannot register cell cleanup");
    if (bytes > SIZE_MAX - sizeof(gc_cell))
        panic("allocation too large");
    gc_cell *cell = calloc(1, sizeof(gc_cell) + (bytes ? bytes : 1));
    if (!cell)
        panic("out of memory");
    cell->next = cells;
    cell->drop = drop;
    cells = cell;
    return cell->data;
}

_Noreturn void gc_bounds(uint64_t index, uint64_t size, int32_t is_signed) {
    if (is_signed && index > INT64_MAX) {
        fprintf(stderr, "panic: runtime error: index out of range [-%" PRIu64 "]\n",
                (uint64_t)0 - index);
    } else {
        fprintf(stderr, "panic: runtime error: index out of range [%" PRIu64
                "] with length %" PRIu64 "\n", index, size);
    }
    exit(2);
}

static unsigned char *allocate(uint64_t len) {
    if (len > INT64_MAX - sizeof(uint64_t))
        panic("string too long");
    if (len == 0)
        return NULL;
    unsigned char *base = malloc(sizeof(uint64_t) + len);
    if (!base)
        panic("out of memory");
    const uint64_t count = 1;
    memcpy(base, &count, sizeof count);
    return base + sizeof count;
}

/* External slice data has no reference-count word before its first byte.
 * Keep a separate table, keyed by the exact pinned Go data address. No Go
 * symbol is required when linking the runtime alone. The wrapper supplies
 * the unpin function only when importing a slice. This table, like all
 * other owner counts in this runtime, is used by a single program thread. */
typedef void (*unpin_fn)(uint64_t);
typedef struct pinned_owner {
    unsigned char *data;
    uint64_t refs;
    unpin_fn unpin;
    struct pinned_owner *next;
} pinned_owner;

static pinned_owner **pins;
static size_t pin_count, pin_capacity;

static size_t pin_index(const unsigned char *data, size_t capacity) {
    uint64_t key = (uintptr_t)data;
    key ^= key >> 33;
    key *= UINT64_C(0xff51afd7ed558ccd);
    key ^= key >> 33;
    return key & (capacity - 1);
}

static pinned_owner **find_pin(const unsigned char *data) {
    pinned_owner **entry = &pins[pin_index(data, pin_capacity)];
    while (*entry && (*entry)->data != data)
        entry = &(*entry)->next;
    return entry;
}

static void grow_pins(void) {
    if (pin_capacity > SIZE_MAX / sizeof(*pins) / 2)
        panic("too many pinned buffers");
    size_t capacity = pin_capacity ? pin_capacity * 2 : 16;
    pinned_owner **buckets = calloc(capacity, sizeof(*pins));
    if (!buckets)
        panic("out of memory");
    for (size_t i = 0; i < pin_capacity; ++i) {
        pinned_owner *owner = pins[i];
        while (owner) {
            pinned_owner *next = owner->next;
            size_t index = pin_index(owner->data, capacity);
            owner->next = buckets[index];
            buckets[index] = owner;
            owner = next;
        }
    }
    free(pins);
    pins = buckets;
    pin_capacity = capacity;
}

static void retain_pin(pinned_owner *owner) {
    if (owner->refs == UINT64_MAX)
        panic("reference count overflow");
    ++owner->refs;
}

static void import_pin(unsigned char *data, unpin_fn unpin) {
    if (!data || !unpin)
        panic("invalid pinned bridge result");
    if (pin_count) {
        pinned_owner *owner = *find_pin(data);
        if (owner) {
            /* Each export carries one pin. Keep a single pin until all
             * imported descriptors sharing this address have gone away. */
            retain_pin(owner);
            unpin((uintptr_t)data);
            return;
        }
    }
    if (pin_count == pin_capacity)
        grow_pins();
    size_t index = pin_index(data, pin_capacity);
    pinned_owner *owner = malloc(sizeof(*owner));
    if (!owner)
        panic("out of memory");
    *owner = (pinned_owner){data, 1, unpin, pins[index]};
    pins[index] = owner;
    ++pin_count;
}

static void release_pin(pinned_owner **entry) {
    pinned_owner *owner = *entry;
    if (--owner->refs)
        return;
    *entry = owner->next;
    if (--pin_count == 0) {
        free(pins);
        pins = NULL;
        pin_capacity = 0;
    }
    owner->unpin((uintptr_t)owner->data);
    free(owner);
}

void gc_retain(unsigned char *data) {
    if (!data)
        return;
    if (pin_count) {
        pinned_owner *owner = *find_pin(data);
        if (owner) {
            retain_pin(owner);
            return;
        }
    }
    uint64_t count;
    unsigned char *base = data - sizeof count;
    memcpy(&count, base, sizeof count);
    if (count == UINT64_MAX)
        panic("reference count overflow");
    if (count != 0) {
        ++count;
        memcpy(base, &count, sizeof count);
    }
}

void gc_release(unsigned char *data) {
    if (!data)
        return;
    if (pin_count) {
        pinned_owner **entry = find_pin(data);
        if (*entry) {
            release_pin(entry);
            return;
        }
    }
    uint64_t count;
    unsigned char *base = data - sizeof count;
    memcpy(&count, base, sizeof count);
    if (count == 1) {
        free(base);
    } else if (count > 1) {
        --count;
        memcpy(base, &count, sizeof count);
    }
}

unsigned char *gc_concat(const unsigned char *a, uint64_t alen,
                         const unsigned char *b, uint64_t blen) {
    if (alen > INT64_MAX || blen > INT64_MAX - alen)
        panic("string concatenation too long");
    unsigned char *data = allocate(alen + blen);
    if (alen)
        memcpy(data, a, alen);
    if (blen)
        memcpy(data + alen, b, blen);
    return data;
}

/* Validate the upper bound first (as in Go's bounds checks). A copied
 * substring keeps data immediately after its own reference count. */
unsigned char *gc_slice(const unsigned char *s, uint64_t len,
                        uint64_t lo, uint64_t hi, int32_t signed_lo, int32_t signed_hi) {
    const char *prefix = "panic: runtime error: slice bounds out of range ";
    if (hi > len) {
        if (signed_hi && hi > INT64_MAX)
            fprintf(stderr, "%s[:-%" PRIu64 "]\n", prefix, (uint64_t)0 - hi);
        else
            fprintf(stderr, "%s[:%" PRIu64 "] with length %" PRIu64 "\n", prefix, hi, len);
        exit(2);
    }
    if (lo > hi) {
        if (signed_lo && lo > INT64_MAX)
            fprintf(stderr, "%s[-%" PRIu64 ":]\n", prefix, (uint64_t)0 - lo);
        else
            fprintf(stderr, "%s[%" PRIu64 ":%" PRIu64 "]\n", prefix, lo, hi);
        exit(2);
    }
    unsigned char *result = allocate(hi - lo);
    if (hi != lo)
        memcpy(result, s + lo, hi - lo);
    return result;
}

int32_t gc_compare(const unsigned char *a, uint64_t alen,
                   const unsigned char *b, uint64_t blen) {
    uint64_t shorter = alen < blen ? alen : blen;
    int order = shorter ? memcmp(a, b, shorter) : 0;
    return order ? order : (alen > blen) - (alen < blen);
}

/* Signed negatives are passed sign-extended, so their unsigned value also
 * falls outside the Unicode range. Go substitutes U+FFFD for invalid runes. */
static uint32_t scalar(uint64_t value) {
    if (value > 0x10ffff || (value >= 0xd800 && value <= 0xdfff))
        return 0xfffd;
    return (uint32_t)value;
}

static unsigned encoded_size(uint32_t value) {
    return value < 0x80 ? 1 : value < 0x800 ? 2 : value < 0x10000 ? 3 : 4;
}

static unsigned encode_into(unsigned char *data, uint32_t value) {
    unsigned n = encoded_size(value);
    static const unsigned char lead[] = {0, 0, 0xc0, 0xe0, 0xf0};
    for (unsigned k = n - 1; k > 0; --k) {
        data[k] = 0x80 | (value & 0x3f);
        value >>= 6;
    }
    data[0] = lead[n] | value;
    return n;
}

unsigned char *gc_encode(uint64_t value, uint64_t *length) {
    uint32_t rune = scalar(value);
    unsigned char *data = allocate(encoded_size(rune));
    *length = encode_into(data, rune);
    return data;
}

/* The caller bounds-checks the offset, so len is nonzero. Go range consumes
 * exactly one byte on any malformed or truncated sequence. */
uint64_t gc_decode(const unsigned char *p, uint64_t len, int32_t width_only) {
    const uint64_t bad = width_only ? 1 : 0xfffd;
    if (p[0] < 0x80)
        return width_only ? 1 : p[0];
    if (p[0] < 0xc2 || p[0] > 0xf4)
        return bad;
    unsigned n = p[0] < 0xe0 ? 2 : p[0] < 0xf0 ? 3 : 4;
    if (n > len)
        return bad;
    uint32_t rune = p[0] & (0x7f >> n);
    for (unsigned i = 1; i < n; ++i) {
        if ((p[i] & 0xc0) != 0x80)
            return bad;
        rune = (rune << 6) | (p[i] & 0x3f);
    }
    if ((n == 3 && rune < 0x800) || (n == 4 && rune < 0x10000) ||
        (rune >= 0xd800 && rune <= 0xdfff) || rune > 0x10ffff)
        return bad;
    return width_only ? n : rune;
}

static FILE *stream(int32_t err) { return err ? stderr : stdout; }

#ifdef _WIN32
/* PE does not use the ELF weak SDK hooks. The module entry supplies either
 * both callbacks or neither, before even the first global allocation. */
typedef uint64_t (*backing_fn)(uint64_t);
static backing_fn gocaml_backing;
static unpin_fn gocaml_unpin;
static HANDLE console[2];

void gocaml_runtime_init(backing_fn alloc, unpin_fn unpin) {
    if (!!alloc != !!unpin)
        panic("incomplete SDK allocation hooks");
    gocaml_backing = alloc;
    gocaml_unpin = unpin;
    for (int err = 0; err <= 1; ++err) {
        FILE *file = stream(err);
        int fd = _fileno(file);
        if (fd < 0)
            continue; /* A process can start without this standard handle. */
        if (_setmode(fd, _O_BINARY) == -1)
            panic("cannot set binary output mode");
        HANDLE h = (HANDLE)_get_osfhandle(fd);
        DWORD mode;
        if (GetConsoleMode(h, &mode)) {
            /* Keep ASCII stdio writes ordered with direct Unicode writes. */
            if (setvbuf(file, NULL, _IONBF, 0))
                panic("cannot configure console output");
            console[err] = h;
        }
    }
}

/* Only real consoles accept WriteConsoleW. Decode whole UTF-8 sequences
 * and never split a surrogate pair at a chunk boundary. Pipes and files
 * receive the original bytes, including malformed UTF-8, NUL and LF. */
static void console_string(HANDLE h, const unsigned char *data, uint64_t len) {
    WCHAR text[1024];
    while (len) {
        DWORD n = 0;
        while (len && n < 1023) {
            uint32_t rune = (uint32_t)gc_decode(data, len, 0);
            uint64_t width = rune < 0x80 ? 1 : gc_decode(data, len, 1);
            data += width;
            len -= width;
            if (rune >= 0x10000) {
                rune -= 0x10000;
                text[n++] = (WCHAR)(0xd800 + (rune >> 10));
                rune = 0xdc00 + (rune & 0x3ff);
            }
            text[n++] = (WCHAR)rune;
        }
        for (DWORD pos = 0; pos < n;) {
            DWORD written;
            if (!WriteConsoleW(h, text + pos, n - pos, &written, NULL) || !written)
                panic("cannot write to console");
            pos += written;
        }
    }
}
#endif

void gc_print_string(int32_t err, const unsigned char *data, uint64_t len) {
#ifdef _WIN32
    if (console[!!err]) {
        console_string(console[!!err], data, len);
        return;
    }
#endif
    if (len)
        fwrite(data, 1, len, stream(err));
}

void gc_print_pointer(int32_t err, const void *p) {
    if (p || err)
        fprintf(stream(err), "0x%" PRIxPTR, (uintptr_t)p);
    else
        fputs("<nil>", stream(err));
}

void gc_print_int(int32_t err, int64_t n) {
    fprintf(stream(err), "%" PRId64, n);
}

void gc_print_uint(int32_t err, uint64_t n) {
    fprintf(stream(err), "%" PRIu64, n);
}

void gc_print_bool(int32_t err, int32_t b) {
    fputs(b ? "true" : "false", stream(err));
}

void gc_print_char(int32_t err, int32_t c) { fputc(c, stream(err)); }
void gc_flush(int32_t err) { fflush(stream(err)); }

/* Single-dimensional slices of pointer-free scalars. An LLVM %slice is
 * passed indirectly, never as a C aggregate. Each owned descriptor retains
 * exactly one reference to root, including when its visible length is zero.
 * offset, len and cap are measured in elements, not bytes. */
typedef struct {
    unsigned char *root;
    uint64_t offset, len, cap;
} gc_header;

_Static_assert(sizeof(gc_header) == 32, "invalid slice ABI");

static uint64_t max_elements(uint64_t width) {
    if (width != 1 && width != 2 && width != 4 && width != 8)
        panic("invalid scalar width");
    return (UINT64_C(1) << 48) / width;
}

/* Programs linked without the library archive use only the local allocator.
 * Library-enabled programs may lend this backing to a Go object that retains
 * it after the call. A zeroed pinned allocation keeps that lifetime visible
 * to the Go collector even after the last native reference goes away. */
#ifndef _WIN32
extern uint64_t gocaml_backing(uint64_t nbytes) __attribute__((weak));
extern void gocaml_unpin(uint64_t data) __attribute__((weak));
#endif

static unsigned char *backing(uint64_t capacity, uint64_t width) {
    if (capacity > max_elements(width))
        panic("slice allocation too large");
    if (capacity && gocaml_backing && gocaml_unpin) {
        unsigned char *data = (unsigned char *)(uintptr_t)gocaml_backing(capacity * width);
        if (!data || (uintptr_t)data % width)
            panic("invalid bridge backing allocation");
        import_pin(data, gocaml_unpin);
        return data;
    }
    /* Even make([]T,0) is non-nil. The extra byte gives empty slices
     * a valid, distinct-from-null root. Leave capacity slack zeroed. */
    uint64_t bytes = capacity ? capacity * width : 1;
    unsigned char *base = calloc(1, sizeof(uint64_t) + bytes);
    if (!base)
        panic("out of memory");
    const uint64_t count = 1;
    memcpy(base, &count, sizeof count);
    return base + sizeof count;
}

void gc_make(gc_header *out, uint64_t len, uint64_t cap, uint64_t width) {
    uint64_t max = max_elements(width);
    if (len > max)
        panic("makeslice: len out of range");
    if (cap > max || len > cap)
        panic("makeslice: cap out of range");
    *out = (gc_header){backing(cap, width), 0, len, cap};
}

/* A new block declaration or Go 1.22 loop iteration has new storage.
 * Copying the old value is required for the loop post statement. The
 * descriptor initially owns an all-zero array created by gc_make. */
void gc_fresh(gc_header *s, uint64_t width) {
    gc_header old = *s;
    gc_make(s, old.len, old.len, width);
    if (old.len)
        memcpy(s->root, old.root, old.len * width);
    gc_release(old.root);
}

/* Conversion always copies. Sharing storage with mutable slices would let
 * subsequent writes change an immutable Go string. Even "" yields a
 * non-nil slice. Unlike byte conversion, rune conversion transcodes UTF-8. */
void gc_to_slice(gc_header *out, const unsigned char *s, uint64_t n, uint64_t width) {
    if (width == 1) {
        gc_make(out, n, n, 1);
        if (n)
            memcpy(out->root, s, n);
        return;
    }
    if (width != 4)
        panic("invalid string conversion");
    uint64_t count = 0;
    for (uint64_t i = 0; i < n; i += gc_decode(s + i, n - i, 1))
        ++count;
    gc_make(out, count, count, 4);
    uint64_t pos = 0;
    for (uint64_t i = 0; i < n; i += gc_decode(s + i, n - i, 1)) {
        uint32_t rune = (uint32_t)gc_decode(s + i, n - i, 0);
        memcpy(out->root + pos, &rune, sizeof rune);
        pos += sizeof rune;
    }
}

static uint32_t read_rune(const unsigned char *ptr) {
    uint32_t bits;
    memcpy(&bits, ptr, sizeof bits);
    return scalar(bits);
}

unsigned char *gc_from_slice(const unsigned char *s, uint64_t count,
                             uint64_t width, uint64_t *length) {
    if (width == 1) {
        *length = count;
        unsigned char *bytes = allocate(count);
        if (count)
            memcpy(bytes, s, count);
        return bytes;
    }
    if (width != 4 || count > max_elements(4))
        panic("invalid slice conversion");
    uint64_t bytes = 0;
    for (uint64_t i = 0; i < count; ++i)
        bytes += encoded_size(read_rune(s + 4*i));
    unsigned char *data = allocate(bytes);
    uint64_t pos = 0;
    for (uint64_t i = 0; i < count; ++i)
        pos += encode_into(data + pos, read_rune(s + 4*i));
    *length = bytes;
    return data;
}

static _Noreturn void view_error(uint64_t value, uint64_t bound, int negative,
                                 const char *before, const char *after,
                                 const char *limit) {
    fprintf(stderr, "panic: runtime error: slice bounds out of range [%s", before);
    if (negative) {
        fprintf(stderr, "-%" PRIu64 "%s]\n", (uint64_t)0 - value, after);
    } else if (limit) {
        fprintf(stderr, "%" PRIu64 "] with %s %" PRIu64 "\n", value, limit, bound);
    } else {
        const char *suffix = strcmp(after, "::") == 0 ? ":" : "";
        fprintf(stderr, "%" PRIu64 ":%" PRIu64 "%s]\n", value, bound, suffix);
    }
    exit(2);
}

/* flags bits 0..2 mark signed lo, hi and max. Bit 3 is full-slice syntax.
 * Bit 4 selects an array source, so a bound error reports length.
 * Validation proceeds from the highest bound to the lowest. */
void gc_view(gc_header *s, uint64_t lo, uint64_t hi, uint64_t max, int32_t flags) {
    int full = flags & 8;
    const char *limit = (flags & 16) ? "length" : "capacity";
    if (max > s->cap)
        view_error(max, s->cap, (flags & 4) && max > INT64_MAX, "::", "", limit);
    if (hi > max)
        view_error(hi, max, (flags & 2) && hi > INT64_MAX, ":", full ? ":" : "", full ? NULL : limit);
    if (lo > hi)
        view_error(lo, hi, (flags & 1) && lo > INT64_MAX, "", full ? "::" : ":", NULL);
    s->offset += lo;
    s->len = hi - lo;
    s->cap = max - lo;
}

void gc_append(gc_header *s, const unsigned char *src, uint64_t n, uint64_t width) {
    if (!n)
        return;
    uint64_t max = max_elements(width);
    if (n > max - s->len)
        panic("growslice: len out of range");
    uint64_t len = s->len + n;
    if (len > s->cap) {
        /* Growth factor is implementation-defined. Allocate at least len.
         * Keep the old reference alive until all aliased reads finish. */
        uint64_t cap = 2 * s->cap;
        if (cap < len || cap > max)
            cap = len;
        unsigned char *data = backing(cap, width);
        if (s->len)
            memcpy(data, s->root + s->offset * width, s->len * width);
        memcpy(data + s->len * width, src, n * width);
        gc_release(s->root);
        *s = (gc_header){data, 0, len, cap};
    } else {
        memmove(s->root + (s->offset + s->len) * width, src, n * width);
        s->len = len;
    }
}

uint64_t gc_copy(unsigned char *dst, uint64_t dlen,
                 const unsigned char *src, uint64_t slen, uint64_t width) {
    uint64_t count = dlen < slen ? dlen : slen;
    if (count)
        memmove(dst, src, count * width);
    return count;
}

void gc_clear(unsigned char *data, uint64_t count, uint64_t width) {
    if (count)
        memset(data, 0, count * width);
}

/* Standard library result slots are [tag, data, length, capacity, owner].
 * The bridge copies newly returned strings/arrays/slices into malloc storage.
 * An aliased slice names an input owner and must stay within the mirrored
 * backing. The sentinel owner 1 indicates a Go-pinned external slice. */
static uint64_t bridge_width(uint64_t tag) {
    switch (tag) {
    case 3: case 4: case 12: return 1;
    case 5: case 6: return 2;
    case 7: case 8: case 14: return 4;
    case 1: case 2: case 9: case 10: case 11: case 15: case 16: return 8;
    default: panic("invalid bridge scalar tag");
    }
}

static void import_alias(gc_header *out, const uint64_t *s, uint64_t width,
                         const uint64_t *args, uint64_t argc) {
    uint64_t root = s[4];
    if (s[1] < root || (s[1] - root) % width)
        panic("invalid bridge slice offset");
    uint64_t offset = (s[1] - root) / width;
    for (uint64_t i = 0; i < argc; ++i) {
        const uint64_t *arg = args + 5 * i;
        if (arg[0] != s[0] || arg[4] != root)
            continue;
        uint64_t end = (arg[1] - root) / width + arg[3];
        if (offset <= end && s[3] <= end - offset) {
            unsigned char *owner = (unsigned char *)(uintptr_t)root;
            gc_retain(owner);
            *out = (gc_header){owner, offset, s[2], s[3]};
            return;
        }
    }
    panic("invalid bridge slice alias");
}

void gocaml_import(void *out, const uint64_t *s, uint64_t tag, uint64_t array_len,
                   const uint64_t *args, uint64_t argc, unpin_fn unpin) {
    if (s[0] != tag)
        panic("invalid bridge result tag");
    if (s[4] && (tag < 100 || tag >= 200))
        panic("unexpected bridge owner");
    if (tag < 100 && tag != 13) {
        /* amd64 is little-endian. The low bytes are the integer
         * representation or the original IEEE-754 bits. A handle arrives
         * with one owned reference, so there is no retain here. */
        if (tag == 12 && s[1] > 1)
            panic("invalid bridge boolean");
        memcpy(out, s + 1, bridge_width(tag));
        return;
    }
    unsigned char *data = (unsigned char *)(uintptr_t)s[1];
    uint64_t len = s[2], cap = s[3];
    if (len && !data)
        panic("missing bridge data");
    if (!s[4] && pin_count && *find_pin(data))
        panic("missing pinned bridge owner");
    if (tag == 13) {
        unsigned char *copy = allocate(len);
        if (len)
            memcpy(copy, data, len);
        unsigned char *dst = out;
        memcpy(dst, &copy, sizeof copy);
        memcpy(dst + sizeof copy, &len, sizeof len);
    } else if (tag >= 200) {
        uint64_t width = bridge_width(tag - 200);
        if (len != array_len || len > max_elements(width))
            panic("invalid bridge array size");
        if (len)
            memcpy(out, data, len * width);
    } else {
        uint64_t width = bridge_width(tag - 100);
        if (len > cap || cap > max_elements(width) || (cap && !data))
            panic("invalid bridge slice size");
        if (s[4] == 1) {
            if (!cap || s[1] % width)
                panic("invalid pinned bridge slice");
            import_pin(data, unpin);
            *(gc_header *)out = (gc_header){data, 0, len, cap};
            return;
        }
        if (s[4]) {
            import_alias(out, s, width, args, argc);
            return;
        }
        gc_header *slice = out;
        if (!data) {
            *slice = (gc_header){0};
            return;
        }
        gc_make(slice, len, cap, width);
        if (cap)
            memcpy(slice->root, data, cap * width);
    }
    free(data);
}
