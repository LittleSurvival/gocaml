/* Direct runtime ABI probes without an SDK or an installed OCaml compiler. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <string.h>

void gocaml_runtime_init(uint64_t (*)(uint64_t), void (*)(uint64_t));
void gc_print_string(int32_t, const unsigned char *, uint64_t);
void gc_print_uint(int32_t, uint64_t);
void gc_print_int(int32_t, int64_t);
void gc_print_char(int32_t, int32_t);
void gc_flush(int32_t);
_Noreturn void gc_bounds(uint64_t, uint64_t, int32_t);

static int console_test(unsigned err) {
    HANDLE h = GetStdHandle(err ? STD_ERROR_HANDLE : STD_OUTPUT_HANDLE);
    CONSOLE_SCREEN_BUFFER_INFO info;
    if (!GetConsoleScreenBufferInfo(h, &info))
        return 10;
    /* Ordering must survive interleaving numeric and Unicode output.
     * Read the hidden test console as Unicode, independent of its code page. */
    const unsigned char text[] = {0xc3, 0xa9, 0xe7, 0x95, 0x8c, 0xf0, 0x9f, 0x99, 0x83};
    gc_print_int(err, 31);
    gc_print_string(err, text, sizeof text);
    gc_print_char(err, '\n');
    gc_flush(err);
    WCHAR actual[8], expected[8];
    DWORD n, count;
    if (!ReadConsoleOutputCharacterW(h, actual, 8, info.dwCursorPosition, &n) || n < 4)
        return 11;
    /* Some legacy hosts cannot display supplementary characters. Compare
     * with the same host's native UTF-16 output in the following row. */
    WCHAR wide[] = {'3', '1', 0x00e9, 0x754c, 0xd83d, 0xde43, '\n'};
    if (!GetConsoleScreenBufferInfo(h, &info) || info.dwCursorPosition.X != 0)
        return 12;
    if (!WriteConsoleW(h, wide, 7, &count, NULL) || count != 7)
        return 14;
    if (!ReadConsoleOutputCharacterW(h, expected, 8, info.dwCursorPosition, &count) ||
        count != n || memcmp(actual, expected, n * sizeof(WCHAR)))
        return 15;
    return 0;
}

int main(int argc, char **argv) {
    UINT cp = GetConsoleOutputCP();
    gocaml_runtime_init(NULL, NULL);
    if (argc == 2 && !strcmp(argv[1], "console")) {
        int first = console_test(0);
        if (first)
            return first;
        int second = console_test(1);
        return cp == GetConsoleOutputCP() ? second : 13;
    }
    if (argc == 2 && !strcmp(argv[1], "bounds"))
        gc_bounds(UINT64_MAX, 4, 0);
    const unsigned char payload[] = {0xe7, 0x95, 0x8c, 0, 0xf0, 0x9f, 0x99, 0x83, 0xff, '\n'};
    for (int err = 0; err <= 1; ++err) {
        gc_print_string(err, payload, sizeof payload);
        gc_print_int(err, INT64_MIN);
        gc_print_char(err, ' ');
        gc_print_uint(err, UINT64_MAX);
        gc_print_char(err, '\n');
        gc_flush(err);
    }
    return 0;
}
