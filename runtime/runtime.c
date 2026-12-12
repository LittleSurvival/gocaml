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
        panic("string reference count overflow");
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
unsigned char *gc_encode(uint64_t value, uint64_t *length) {
    if (value > 0x10ffff || (value >= 0xd800 && value <= 0xdfff))
        value = 0xfffd;
    uint64_t n = value < 0x80 ? 1 : value < 0x800 ? 2 : value < 0x10000 ? 3 : 4;
    static const unsigned char lead[] = {0, 0, 0xc0, 0xe0, 0xf0};
    unsigned char *data = allocate(n);
    *length = n;
    for (uint64_t k = n - 1; k > 0; --k) {
        data[k] = 0x80 | (value & 0x3f);
        value >>= 6;
    }
    data[0] = lead[n] | value;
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
