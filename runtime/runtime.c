/* C ABI for the single-threaded Linux/amd64 runtime. String values carry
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

_Static_assert(sizeof(size_t) == 8 && sizeof(void *) == 8, "requires LP64");

static _Noreturn void panic(const char *message) {
    fprintf(stderr, "panic: runtime error: %s\n", message);
    exit(2);
}

_Noreturn void gc_divzero(void) { panic("integer divide by zero"); }
_Noreturn void gc_negshift(void) { panic("negative shift amount"); }
_Noreturn void gc_panic_exit(void) { exit(2); }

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

void gc_retain(unsigned char *data) {
    if (!data)
        return;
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

void gc_print_string(int32_t err, const unsigned char *data, uint64_t len) {
    if (len)
        fwrite(data, 1, len, stream(err));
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

static unsigned char *backing(uint64_t capacity, uint64_t width) {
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
