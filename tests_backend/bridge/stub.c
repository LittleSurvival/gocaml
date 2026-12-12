/* Test double for a separately linked library. Only the external ABI is
 * visible. No strings, slices or object references are kept after return. */
#include <assert.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint64_t tag, value, len, cap, root;
} Slot;

_Static_assert(sizeof(Slot) == sizeof(uint64_t) * 5, "bad test slot layout");
static unsigned live = 0;
static int16_t pinned[] = {75,12};
static unsigned pin_count;

void gocaml_unpin(uint64_t address) {
    assert(address == (uintptr_t)pinned && pin_count);
    --pin_count;
}

void gocaml_retain(uint64_t id) {
    if (!id)
        return;
    assert(id == 707 && live);
    ++live;
}

void gocaml_release(uint64_t id) {
    if (!id)
        return;
    assert(id == 707 && live);
    --live;
}

static uint64_t allocate_copy(const void *src, size_t n) {
    void *dst = malloc(n ? n : 1);
    assert(dst);
    if (n)
        memcpy(dst, src, n);
    return (uintptr_t)dst;
}

void gocaml_call(const char *key, uint64_t keylen, uint64_t *args,
                 uint64_t argc, uint64_t *results, uint64_t resultc) {
    Slot *a = (Slot *)args, *r = (Slot *)results;
    if (keylen == 9 && !memcmp(key,"callbacks",9)) {
        assert(argc == 2 && !resultc && !live && a[0].tag == 11 && a[1].tag == 11);
        typedef uint64_t (*Factory)(void);
        typedef uint64_t (*Weighted)(uint64_t, uint64_t, uint64_t);
        Factory factory = (Factory)(uintptr_t)a[0].value;
        Weighted weighted = (Weighted)(uintptr_t)a[1].value;
        uint64_t result = factory();
        assert(result == 707 && live == 1);
        gocaml_release(result);
        assert(weighted(31, 17, 5) == 532);
        assert(weighted(UINT64_MAX, 2, 4) == 2);
        return;
    }
    if (keylen == 7 && !memcmp(key,"acquire",7)) {
        assert(!argc && resultc == 1 && r[0].tag == 16 && !live);
        live = 1;
        r[0].value = 707;
        return;
    }
    if (keylen == 4 && !memcmp(key,"pins",4)) {
        assert(!argc && resultc == 2 && !pin_count);
        pin_count = 2;
        r[0] = r[1] = (Slot){105,(uintptr_t)pinned,2,2,1};
        return;
    }
    if (keylen == 4 && !memcmp(key,"live",4)) {
        assert(argc == 1 && !resultc && pin_count == 1);
        assert(a[0].root == (uintptr_t)pinned && pinned[0] == 77);
        return;
    }
    if (keylen == 4 && !memcmp(key,"done",4)) {
        assert(!argc && !resultc && !args && !results && !live && !pin_count);
        return;
    }
    if (keylen == 3 && !memcmp(key,"use",3)) {
        assert(argc == 4 && !resultc && !results && live == 2);
        assert(a[0].value == 707 && a[1].tag == 105);
        assert(a[1].value == a[1].root + 4 && *(int16_t *)a[1].value == 35);
        assert(a[2].value == 0xc0200000 && a[3].value == UINT64_C(0x4015000000000000));
        return;
    }
    assert(keylen == 8 && !memcmp(key,"exchange",8));
    assert(argc == 20 && resultc == 9 && !live);
    for (int i = 0; i < 16; ++i)
        assert(a[i].tag == (uint64_t)i + 1);
    for (int i = 0; i < 11; ++i) {
        int64_t n = i + 1;
        assert(a[i].value == (uint64_t)(n % 2 && n != 11 ? -n : n));
    }
    assert(a[11].value == 1 && a[12].len == 3 && !memcmp((void *)a[12].value,"a\0b",3));
    assert(a[13].value == 0x3fa00000 && a[14].value == UINT64_C(0xc004000000000000));
    assert(!a[15].value && a[16].tag == 105 && a[16].value == a[16].root + 2);
    assert(a[16].len == 2 && a[16].cap == 3 && a[17].tag == 204);
    assert(!memcmp((void *)a[17].value,"\052\000\377",3));
    assert(a[18].tag == 112 && *(uint8_t *)a[18].value == 1 && !a[19].value);
    const uint64_t tags[] = {16,13,105,105,112,112,204,14,15};
    for (unsigned i = 0; i < resultc; ++i)
        assert(r[i].tag == tags[i] && !r[i].value && !r[i].root);
    assert(r[6].len == 3);
    live = 1;
    r[0].value = 707;
    r[1].value = allocate_copy("x\0y",3);
    r[1].len = 3;
    int16_t *src = (int16_t *)a[16].value;
    src[1] = 33;
    r[2] = (Slot){105,(uintptr_t)(src+1),1,2,a[16].root};
    int16_t fresh[] = {11,22,66};
    r[3] = (Slot){105,allocate_copy(fresh,sizeof fresh),1,3,0};
    r[4].value = allocate_copy(NULL,0);
    r[6].value = allocate_copy("abc",3);
    r[7].value = 0xc0200000;
    r[8].value = UINT64_C(0x4015000000000000);
}
