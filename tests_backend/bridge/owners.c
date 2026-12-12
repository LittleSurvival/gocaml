/* Exercise both optional weak symbols without linking a Go toolchain.
 * There is deliberately no readable count word before each allocation. */
#include <assert.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    unsigned char *root;
    uint64_t offset, len, cap;
} slice;

void gc_make(slice *, uint64_t, uint64_t, uint64_t);
void gc_append(slice *, const unsigned char *, uint64_t, uint64_t);
void gc_retain(unsigned char *);
void gc_release(unsigned char *);
void gocaml_import(void *, const uint64_t *, uint64_t, uint64_t,
                   const uint64_t *, uint64_t, void (*)(uint64_t));

static size_t active;
static uint64_t last_size;

uint64_t gocaml_backing(uint64_t size) {
    assert(size);
    last_size = size;
    ++active;
    return (uintptr_t)calloc(1, size);
}

void gocaml_unpin(uint64_t data) {
    assert(data && active);
    --active;
    free((void *)(uintptr_t)data);
}

/* Invalid descriptors must fail before a header read, unpin or free. */
static void invalid(const char *kind) {
    uint64_t words[4] = {0};
    uint64_t addr = (uintptr_t)words;
    uint64_t input[] = {109,addr,2,4,addr};
    uint64_t result[] = {109,addr,1,2,addr};
    uint64_t tag = 109;
    slice out;
    if (!strcmp(kind, "cap"))
        gc_make(&out, 0, UINT64_MAX, 8);
    else if (!strcmp(kind, "tag"))
        result[0] = 110;
    else if (!strcmp(kind, "offset"))
        result[1] += 1;
    else if (!strcmp(kind, "length"))
        result[2] = 3;
    else if (!strcmp(kind, "alias"))
        result[1] += 3 * sizeof(uint64_t);
    else if (!strcmp(kind, "root"))
        result[4] = addr - sizeof(uint64_t);
    else if (!strcmp(kind, "string"))
        result[0] = tag = 13;
    else if (!strcmp(kind, "callback"))
        result[4] = 1;
    else if (!strcmp(kind, "alignment")) {
        result[1] += 1;
        result[4] = 1;
    } else
        abort();
    gocaml_import(&out, result, tag, 0, input, 1,
                   !strcmp(kind, "callback") ? NULL : gocaml_unpin);
    abort();
}

int main(int argc, char **argv) {
#ifdef _WIN32
    extern void gocaml_runtime_init(uint64_t (*)(uint64_t), void (*)(uint64_t));
    gocaml_runtime_init(gocaml_backing, gocaml_unpin);
#endif
    if (argc == 2)
        invalid(argv[1]);
    enum { N = 1024 };
    slice a[N];
    for (int i = 0; i < N; ++i) {
        gc_make(a+i, 1, 4, 8);
        assert(last_size == 32 && active == (size_t)i + 1);
        assert(!memcmp(a[i].root, (uint64_t[4]){0}, 32));
        gc_retain(a[i].root);
        memcpy(a[i].root, &i, sizeof i);
    }
    slice zero;
    gc_make(&zero, 0, 0, 8);
    assert(zero.root && active == N);
    gc_release(zero.root);

    /* Releasing nonconsecutive addresses stresses removal from chains. */
    for (int i = 0; i < N; i += 2) {
        gc_release(a[i].root);
        gc_release(a[i].root);
    }
    assert(active == N / 2);
    for (int i = 1; i < N; i += 2) {
        gc_release(a[i].root);
        uint64_t root = (uintptr_t)a[i].root;
        uint64_t args[] = {109,root,1,4,root};
        uint64_t view[] = {109,root + 8,1,3,root};
        slice alias;
        gocaml_import(&alias, view, 109, 0, args, 1, gocaml_unpin);
        assert(alias.root == a[i].root && alias.offset == 1);
        gc_append(a+i, a[i].root, 4, 8);
        assert(a[i].len == 5 && a[i].cap >= 5 && a[i].root != alias.root);
        assert(!memcmp(a[i].root + 8, &i, sizeof i));
        gc_release(alias.root);
        gc_release(a[i].root);
    }
    assert(!active);
    return 0;
}
