# 標準庫逐套件驗證

以 go1.22.12 Linux amd64、CGO_ENABLED=0 為基準。下列 162 個公開套件均通過單獨匯入檢查及聯合執行。
連結指向通過 Go、gocaml -O0 及 -O2 對照的個別案例。最後一欄是套件本身全部 GoFiles 的靜態檢查。
空白處代表該類沒有案例。完整判定方式見 [驗證說明](TESTING.md)。

| 套件 | 呼叫案例 | 常量 | Go 官方範例 | 原始碼 --check |
| --- | --- | --- | --- | --- |
| archive/tar | [archive_tar](../../tests/stdlib/calls/archive_tar.go) |  |  | 拒絕 |
| archive/zip | [archive_zip](../../tests/stdlib/calls/archive_zip.go) |  |  | 拒絕 |
| bufio | [bufio](../../tests/stdlib/calls/bufio.go) |  |  | 拒絕 |
| bytes | [bytes](../../tests/stdlib/calls/bytes.go)、[bytes_buffer](../../tests/stdlib/calls/bytes_buffer.go)、[bytes_view](../../tests/stdlib/calls/bytes_view.go) |  | [ExampleBuffer_Bytes](https://github.com/golang/go/blob/go1.22.12/src/bytes/example_test.go#L34)、[ExampleBuffer_Next](https://github.com/golang/go/blob/go1.22.12/src/bytes/example_test.go#L80)、[ExampleClone](https://github.com/golang/go/blob/go1.22.12/src/bytes/example_test.go#L126) | 拒絕 |
| cmp | [cmp](../../tests/stdlib/calls/cmp.go) |  |  | 拒絕 |
| compress/bzip2 | [compress_bzip2](../../tests/stdlib/calls/compress_bzip2.go) |  |  | 拒絕 |
| compress/flate | [compress_flate](../../tests/stdlib/calls/compress_flate.go) |  |  | 拒絕 |
| compress/gzip | [compress_gzip](../../tests/stdlib/calls/compress_gzip.go) |  |  | 拒絕 |
| compress/lzw | [compress_lzw](../../tests/stdlib/calls/compress_lzw.go) |  |  | 拒絕 |
| compress/zlib | [compress_zlib](../../tests/stdlib/calls/compress_zlib.go) |  |  | 拒絕 |
| container/heap | [container_heap](../../tests/stdlib/calls/container_heap.go) |  |  | 拒絕 |
| container/list | [container_list](../../tests/stdlib/calls/container_list.go) |  |  | 拒絕 |
| container/ring | [container_ring](../../tests/stdlib/calls/container_ring.go) |  |  | 拒絕 |
| context | [context](../../tests/stdlib/calls/context.go) |  |  | 拒絕 |
| crypto | [crypto](../../tests/stdlib/calls/crypto.go) |  |  | 拒絕 |
| crypto/aes | [crypto_aes](../../tests/stdlib/calls/crypto_aes.go) |  |  | 拒絕 |
| crypto/cipher | [crypto_cipher](../../tests/stdlib/calls/crypto_cipher.go) |  |  | 拒絕 |
| crypto/des | [crypto_des](../../tests/stdlib/calls/crypto_des.go) |  |  | 拒絕 |
| crypto/dsa | [crypto_dsa](../../tests/stdlib/calls/crypto_dsa.go) | [crypto_dsa](../../tests/stdlib/constants/crypto_dsa.go) |  | 拒絕 |
| crypto/ecdh | [crypto_ecdh](../../tests/stdlib/calls/crypto_ecdh.go) |  |  | 拒絕 |
| crypto/ecdsa | [crypto_ecdsa](../../tests/stdlib/calls/crypto_ecdsa.go) |  |  | 拒絕 |
| crypto/ed25519 | [crypto_ed25519](../../tests/stdlib/calls/crypto_ed25519.go) | [crypto_ed25519](../../tests/stdlib/constants/crypto_ed25519.go) |  | 拒絕 |
| crypto/elliptic | [crypto_elliptic](../../tests/stdlib/calls/crypto_elliptic.go) |  |  | 拒絕 |
| crypto/hmac | [crypto_hmac](../../tests/stdlib/calls/crypto_hmac.go)、[crypto_hmac_new](../../tests/stdlib/calls/crypto_hmac_new.go) |  |  | 拒絕 |
| crypto/md5 | [crypto_md5](../../tests/stdlib/calls/crypto_md5.go) |  |  | 拒絕 |
| crypto/rand | [crypto_rand](../../tests/stdlib/calls/crypto_rand.go) |  |  | 拒絕 |
| crypto/rc4 | [crypto_rc4](../../tests/stdlib/calls/crypto_rc4.go) |  |  | 拒絕 |
| crypto/rsa | [crypto_rsa](../../tests/stdlib/calls/crypto_rsa.go) | [crypto_rsa](../../tests/stdlib/constants/crypto_rsa.go) |  | 拒絕 |
| crypto/sha1 | [crypto_sha1](../../tests/stdlib/calls/crypto_sha1.go) |  |  | 拒絕 |
| crypto/sha256 | [crypto_sha256](../../tests/stdlib/calls/crypto_sha256.go) |  | [ExampleSum256](https://github.com/golang/go/blob/go1.22.12/src/crypto/sha256/example_test.go#L15) | 拒絕 |
| crypto/sha512 | [crypto_sha512](../../tests/stdlib/calls/crypto_sha512.go) |  |  | 拒絕 |
| crypto/subtle | [crypto_subtle](../../tests/stdlib/calls/crypto_subtle.go) |  |  | 拒絕 |
| crypto/tls | [crypto_tls](../../tests/stdlib/calls/crypto_tls.go) |  |  | 拒絕 |
| crypto/x509 | [crypto_x509](../../tests/stdlib/calls/crypto_x509.go) |  |  | 拒絕 |
| crypto/x509/pkix | [crypto_x509_pkix](../../tests/stdlib/calls/crypto_x509_pkix.go) |  |  | 拒絕 |
| database/sql | [database_sql](../../tests/stdlib/calls/database_sql.go) |  |  | 拒絕 |
| database/sql/driver | [database_sql_driver](../../tests/stdlib/calls/database_sql_driver.go) |  |  | 拒絕 |
| debug/buildinfo | [debug_buildinfo](../../tests/stdlib/calls/debug_buildinfo.go) |  |  | 拒絕 |
| debug/dwarf | [debug_dwarf](../../tests/stdlib/calls/debug_dwarf.go) |  |  | 拒絕 |
| debug/elf | [debug_elf](../../tests/stdlib/calls/debug_elf.go) |  |  | 拒絕 |
| debug/gosym | [debug_gosym](../../tests/stdlib/calls/debug_gosym.go) |  |  | 拒絕 |
| debug/macho | [debug_macho](../../tests/stdlib/calls/debug_macho.go) |  |  | 拒絕 |
| debug/pe | [debug_pe](../../tests/stdlib/calls/debug_pe.go) | [debug_pe](../../tests/stdlib/constants/debug_pe.go) |  | 拒絕 |
| debug/plan9obj | [debug_plan9obj](../../tests/stdlib/calls/debug_plan9obj.go) | [debug_plan9obj](../../tests/stdlib/constants/debug_plan9obj.go) |  | 拒絕 |
| embed | [embed](../../tests/stdlib/calls/embed.go) |  |  | 拒絕 |
| encoding | [encoding](../../tests/stdlib/calls/encoding.go) |  |  | 拒絕 |
| encoding/ascii85 | [encoding_ascii85](../../tests/stdlib/calls/encoding_ascii85.go) |  |  | 拒絕 |
| encoding/asn1 | [encoding_asn1](../../tests/stdlib/calls/encoding_asn1.go) |  |  | 拒絕 |
| encoding/base32 | [encoding_base32](../../tests/stdlib/calls/encoding_base32.go) |  |  | 拒絕 |
| encoding/base64 | [encoding_base64](../../tests/stdlib/calls/encoding_base64.go) | [encoding_base64](../../tests/stdlib/constants/encoding_base64.go) | [ExampleEncoding_EncodeToString](https://github.com/golang/go/blob/go1.22.12/src/encoding/base64/example_test.go#L30) | 拒絕 |
| encoding/binary | [encoding_binary](../../tests/stdlib/calls/encoding_binary.go) |  |  | 拒絕 |
| encoding/csv | [encoding_csv](../../tests/stdlib/calls/encoding_csv.go) |  |  | 拒絕 |
| encoding/gob | [encoding_gob](../../tests/stdlib/calls/encoding_gob.go) |  |  | 拒絕 |
| encoding/hex | [encoding_hex](../../tests/stdlib/calls/encoding_hex.go)、[hex_writeback](../../tests/stdlib/calls/hex_writeback.go) |  | [ExampleEncodeToString](https://github.com/golang/go/blob/go1.22.12/src/encoding/hex/example_test.go#L90) | 拒絕 |
| encoding/json | [encoding_json](../../tests/stdlib/calls/encoding_json.go) |  | [ExampleValid](https://github.com/golang/go/blob/go1.22.12/src/encoding/json/example_test.go#L295) | 拒絕 |
| encoding/pem | [encoding_pem](../../tests/stdlib/calls/encoding_pem.go) |  |  | 拒絕 |
| encoding/xml | [encoding_xml](../../tests/stdlib/calls/encoding_xml.go) |  |  | 拒絕 |
| errors | [errors](../../tests/stdlib/calls/errors.go) |  | [ExampleNew](https://github.com/golang/go/blob/go1.22.12/src/errors/example_test.go#L39) | 拒絕 |
| expvar | [expvar](../../tests/stdlib/calls/expvar.go) |  |  | 拒絕 |
| flag | [flag](../../tests/stdlib/calls/flag.go) |  |  | 拒絕 |
| fmt | [fmt](../../tests/stdlib/calls/fmt.go) |  |  | 拒絕 |
| go/ast | [go_ast](../../tests/stdlib/calls/go_ast.go) |  |  | 拒絕 |
| go/build | [go_build](../../tests/stdlib/calls/go_build.go) |  |  | 拒絕 |
| go/build/constraint | [go_build_constraint](../../tests/stdlib/calls/go_build_constraint.go) |  |  | 拒絕 |
| go/constant | [go_constant](../../tests/stdlib/calls/go_constant.go) |  |  | 拒絕 |
| go/doc | [go_doc](../../tests/stdlib/calls/go_doc.go) |  |  | 拒絕 |
| go/doc/comment | [go_doc_comment](../../tests/stdlib/calls/go_doc_comment.go) |  |  | 拒絕 |
| go/format | [go_format](../../tests/stdlib/calls/go_format.go) |  |  | 拒絕 |
| go/importer | [go_importer](../../tests/stdlib/calls/go_importer.go) |  |  | 拒絕 |
| go/parser | [go_parser](../../tests/stdlib/calls/go_parser.go) |  |  | 拒絕 |
| go/printer | [go_printer](../../tests/stdlib/calls/go_printer.go) | [go_printer](../../tests/stdlib/constants/go_printer.go) |  | 拒絕 |
| go/scanner | [go_scanner](../../tests/stdlib/calls/go_scanner.go) | [go_scanner](../../tests/stdlib/constants/go_scanner.go) |  | 拒絕 |
| go/token | [go_token](../../tests/stdlib/calls/go_token.go) |  |  | 拒絕 |
| go/types | [go_types](../../tests/stdlib/calls/go_types.go) |  |  | 拒絕 |
| go/version | [go_version](../../tests/stdlib/calls/go_version.go) |  |  | 拒絕 |
| hash | [hash](../../tests/stdlib/calls/hash.go) |  |  | 拒絕 |
| hash/adler32 | [hash_adler32](../../tests/stdlib/calls/hash_adler32.go) |  |  | 拒絕 |
| hash/crc32 | [hash_crc32](../../tests/stdlib/calls/hash_crc32.go) |  | [ExampleMakeTable](https://github.com/golang/go/blob/go1.22.12/src/hash/crc32/example_test.go#L12) | 拒絕 |
| hash/crc64 | [hash_crc64](../../tests/stdlib/calls/hash_crc64.go) |  |  | 拒絕 |
| hash/fnv | [hash_fnv](../../tests/stdlib/calls/hash_fnv.go) |  |  | 拒絕 |
| hash/maphash | [hash_maphash](../../tests/stdlib/calls/hash_maphash.go) |  |  | 拒絕 |
| html | [html](../../tests/stdlib/calls/html.go) |  | [ExampleEscapeString](https://github.com/golang/go/blob/go1.22.12/src/html/example_test.go#L12) | 拒絕 |
| html/template | [html_template](../../tests/stdlib/calls/html_template.go) |  |  | 拒絕 |
| image | [image](../../tests/stdlib/calls/image.go) |  |  | 拒絕 |
| image/color | [image_color](../../tests/stdlib/calls/image_color.go) |  |  | 拒絕 |
| image/color/palette | [image_color_palette](../../tests/stdlib/calls/image_color_palette.go) |  |  | 拒絕 |
| image/draw | [image_draw](../../tests/stdlib/calls/image_draw.go) | [image_draw](../../tests/stdlib/constants/image_draw.go) |  | 拒絕 |
| image/gif | [image_gif](../../tests/stdlib/calls/image_gif.go) | [image_gif](../../tests/stdlib/constants/image_gif.go) |  | 拒絕 |
| image/jpeg | [image_jpeg](../../tests/stdlib/calls/image_jpeg.go) | [image_jpeg](../../tests/stdlib/constants/image_jpeg.go) |  | 拒絕 |
| image/png | [image_png](../../tests/stdlib/calls/image_png.go) | [image_png](../../tests/stdlib/constants/image_png.go) |  | 拒絕 |
| index/suffixarray | [index_suffixarray](../../tests/stdlib/calls/index_suffixarray.go) |  |  | 拒絕 |
| io | [io](../../tests/stdlib/calls/io.go) |  |  | 拒絕 |
| io/fs | [io_fs](../../tests/stdlib/calls/io_fs.go)、[io_fs_patherror](../../tests/stdlib/calls/io_fs_patherror.go) |  |  | 拒絕 |
| io/ioutil | [io_ioutil](../../tests/stdlib/calls/io_ioutil.go) |  |  | 拒絕 |
| log | [log](../../tests/stdlib/calls/log.go) |  |  | 拒絕 |
| log/slog | [log_slog](../../tests/stdlib/calls/log_slog.go) |  |  | 拒絕 |
| log/syslog | [log_syslog](../../tests/stdlib/calls/log_syslog.go) | [log_syslog](../../tests/stdlib/constants/log_syslog.go) |  | 拒絕 |
| maps | [maps](../../tests/stdlib/calls/maps.go)、[maps_delete_func](../../tests/stdlib/calls/maps_delete_func.go)、[maps_equal_func](../../tests/stdlib/calls/maps_equal_func.go)、[maps_int](../../tests/stdlib/calls/maps_int.go)、[maps_make](../../tests/stdlib/calls/maps_make.go) |  |  | 拒絕 |
| math | [math](../../tests/stdlib/calls/math.go) | [math](../../tests/stdlib/constants/math.go) |  | 拒絕 |
| math/big | [math_big](../../tests/stdlib/calls/math_big.go) |  |  | 拒絕 |
| math/bits | [math_bits](../../tests/stdlib/calls/math_bits.go) |  | [ExampleAdd64](https://github.com/golang/go/blob/go1.22.12/src/math/bits/example_math_test.go#L37)、[ExampleOnesCount16](https://github.com/golang/go/blob/go1.22.12/src/math/bits/example_test.go#L74) | 拒絕 |
| math/cmplx | [math_cmplx](../../tests/stdlib/calls/math_cmplx.go) |  |  | 拒絕 |
| math/rand | [math_rand](../../tests/stdlib/calls/math_rand.go) |  |  | 拒絕 |
| math/rand/v2 | [math_rand_v2](../../tests/stdlib/calls/math_rand_v2.go) |  |  | 拒絕 |
| mime | [mime](../../tests/stdlib/calls/mime.go) |  |  | 拒絕 |
| mime/multipart | [mime_multipart](../../tests/stdlib/calls/mime_multipart.go) |  |  | 拒絕 |
| mime/quotedprintable | [mime_quotedprintable](../../tests/stdlib/calls/mime_quotedprintable.go) |  |  | 拒絕 |
| net | [net](../../tests/stdlib/calls/net.go) |  |  | 拒絕 |
| net/http | [net_http](../../tests/stdlib/calls/net_http.go) | [net_http](../../tests/stdlib/constants/net_http.go) |  | 拒絕 |
| net/http/cgi | [net_http_cgi](../../tests/stdlib/calls/net_http_cgi.go) |  |  | 拒絕 |
| net/http/cookiejar | [net_http_cookiejar](../../tests/stdlib/calls/net_http_cookiejar.go) |  |  | 拒絕 |
| net/http/fcgi | [net_http_fcgi](../../tests/stdlib/calls/net_http_fcgi.go) |  |  | 拒絕 |
| net/http/httptest | [net_http_httptest](../../tests/stdlib/calls/net_http_httptest.go) |  |  | 拒絕 |
| net/http/httptrace | [net_http_httptrace](../../tests/stdlib/calls/net_http_httptrace.go) |  |  | 拒絕 |
| net/http/httputil | [net_http_httputil](../../tests/stdlib/calls/net_http_httputil.go) |  |  | 拒絕 |
| net/http/pprof | [net_http_pprof](../../tests/stdlib/calls/net_http_pprof.go) |  |  | 拒絕 |
| net/mail | [net_mail](../../tests/stdlib/calls/net_mail.go) |  |  | 拒絕 |
| net/netip | [net_netip](../../tests/stdlib/calls/net_netip.go) |  |  | 拒絕 |
| net/rpc | [net_rpc](../../tests/stdlib/calls/net_rpc.go) |  |  | 拒絕 |
| net/rpc/jsonrpc | [net_rpc_jsonrpc](../../tests/stdlib/calls/net_rpc_jsonrpc.go) |  |  | 拒絕 |
| net/smtp | [net_smtp](../../tests/stdlib/calls/net_smtp.go) |  |  | 拒絕 |
| net/textproto | [net_textproto](../../tests/stdlib/calls/net_textproto.go) |  |  | 拒絕 |
| net/url | [net_url](../../tests/stdlib/calls/net_url.go) |  | [ExampleQueryEscape](https://github.com/golang/go/blob/go1.22.12/src/net/url/example_test.go#L35) | 拒絕 |
| os | [os](../../tests/stdlib/calls/os.go) | [os](../../tests/stdlib/constants/os.go) |  | 拒絕 |
| os/exec | [os_exec](../../tests/stdlib/calls/os_exec.go) |  |  | 拒絕 |
| os/signal | [os_signal](../../tests/stdlib/calls/os_signal.go) |  |  | 拒絕 |
| os/user | [os_user](../../tests/stdlib/calls/os_user.go) |  |  | 拒絕 |
| path | [path](../../tests/stdlib/calls/path.go) |  | [ExampleExt](https://github.com/golang/go/blob/go1.22.12/src/path/example_test.go#L63)、[ExampleSplit](https://github.com/golang/go/blob/go1.22.12/src/path/example_test.go#L109) | 拒絕 |
| path/filepath | [path_filepath](../../tests/stdlib/calls/path_filepath.go) | [path_filepath](../../tests/stdlib/constants/path_filepath.go) |  | 拒絕 |
| plugin | [plugin](../../tests/stdlib/calls/plugin.go) |  |  | 拒絕 |
| reflect | [reflect](../../tests/stdlib/calls/reflect.go)、[reflect_type_for](../../tests/stdlib/calls/reflect_type_for.go) |  |  | 拒絕 |
| regexp | [regexp](../../tests/stdlib/calls/regexp.go) |  | [ExampleQuoteMeta](https://github.com/golang/go/blob/go1.22.12/src/regexp/example_test.go#L56)、[ExampleRegexp_FindString](https://github.com/golang/go/blob/go1.22.12/src/regexp/example_test.go#L104) | 拒絕 |
| regexp/syntax | [regexp_syntax](../../tests/stdlib/calls/regexp_syntax.go) |  |  | 拒絕 |
| runtime | [runtime](../../tests/stdlib/calls/runtime.go) | [runtime](../../tests/stdlib/constants/runtime.go) |  | 拒絕 |
| runtime/coverage | [runtime_coverage](../../tests/stdlib/calls/runtime_coverage.go) |  |  | 拒絕 |
| runtime/debug | [runtime_debug](../../tests/stdlib/calls/runtime_debug.go) |  |  | 拒絕 |
| runtime/metrics | [runtime_metrics](../../tests/stdlib/calls/runtime_metrics.go) |  |  | 拒絕 |
| runtime/pprof | [runtime_pprof](../../tests/stdlib/calls/runtime_pprof.go) |  |  | 拒絕 |
| runtime/race | 僅匯入 |  |  | 拒絕 |
| runtime/trace | [runtime_trace](../../tests/stdlib/calls/runtime_trace.go) |  |  | 拒絕 |
| slices | [slices](../../tests/stdlib/calls/slices.go)、[slices_delete_func](../../tests/stdlib/calls/slices_delete_func.go)、[slices_sort_float64](../../tests/stdlib/calls/slices_sort_float64.go)、[slices_sort_func](../../tests/stdlib/calls/slices_sort_func.go)、[slices_strings](../../tests/stdlib/calls/slices_strings.go) |  | [ExampleBinarySearch](https://github.com/golang/go/blob/go1.22.12/src/slices/example_test.go#L15) | 拒絕 |
| sort | [sort](../../tests/stdlib/calls/sort.go)、[sort_mutation](../../tests/stdlib/calls/sort_mutation.go)、[sort_search](../../tests/stdlib/calls/sort_search.go)、[sort_strings](../../tests/stdlib/calls/sort_strings.go) |  | [ExampleInts](https://github.com/golang/go/blob/go1.22.12/src/sort/example_test.go#L13) | 拒絕 |
| strconv | [strconv](../../tests/stdlib/calls/strconv.go)、[strconv_error](../../tests/stdlib/calls/strconv_error.go) | [strconv](../../tests/stdlib/constants/strconv.go) | [ExampleAppendBool](https://github.com/golang/go/blob/go1.22.12/src/strconv/example_test.go#L13) | 拒絕 |
| strings | [strings](../../tests/stdlib/calls/strings.go)、[strings_join](../../tests/stdlib/calls/strings_join.go)、[strings_map](../../tests/stdlib/calls/strings_map.go)、[strings_reader](../../tests/stdlib/calls/strings_reader.go)、[strings_word_count](../../tests/stdlib/calls/strings_word_count.go) |  | [ExampleCount](https://github.com/golang/go/blob/go1.22.12/src/strings/example_test.go#L94)、[ExampleCut](https://github.com/golang/go/blob/go1.22.12/src/strings/example_test.go#L102) | 拒絕 |
| sync | [sync](../../tests/stdlib/calls/sync.go)、[sync_once_value](../../tests/stdlib/calls/sync_once_value.go)、[sync_once_values](../../tests/stdlib/calls/sync_once_values.go) |  |  | 拒絕 |
| sync/atomic | [sync_atomic](../../tests/stdlib/calls/sync_atomic.go) |  |  | 拒絕 |
| syscall | [syscall](../../tests/stdlib/calls/syscall.go) |  |  | 拒絕 |
| testing | [testing](../../tests/stdlib/calls/testing.go) |  |  | 拒絕 |
| testing/fstest | [testing_fstest](../../tests/stdlib/calls/testing_fstest.go) |  |  | 拒絕 |
| testing/iotest | [testing_iotest](../../tests/stdlib/calls/testing_iotest.go) |  |  | 拒絕 |
| testing/quick | [testing_quick](../../tests/stdlib/calls/testing_quick.go) |  |  | 拒絕 |
| testing/slogtest | [testing_slogtest](../../tests/stdlib/calls/testing_slogtest.go) |  |  | 拒絕 |
| text/scanner | [text_scanner](../../tests/stdlib/calls/text_scanner.go) |  |  | 拒絕 |
| text/tabwriter | [text_tabwriter](../../tests/stdlib/calls/text_tabwriter.go) |  |  | 拒絕 |
| text/template | [text_template](../../tests/stdlib/calls/text_template.go) |  |  | 拒絕 |
| text/template/parse | [text_template_parse](../../tests/stdlib/calls/text_template_parse.go) |  |  | 拒絕 |
| time | [time](../../tests/stdlib/calls/time.go) | [time](../../tests/stdlib/constants/time.go) | [ExampleDuration_Hours](https://github.com/golang/go/blob/go1.22.12/src/time/example_test.go#L111) | 拒絕 |
| time/tzdata | 僅匯入 |  |  | 拒絕 |
| unicode | [unicode](../../tests/stdlib/calls/unicode.go) |  | [ExampleToUpper](https://github.com/golang/go/blob/go1.22.12/src/unicode/example_test.go#L168) | 拒絕 |
| unicode/utf16 | [unicode_utf16](../../tests/stdlib/calls/unicode_utf16.go) |  |  | 通過 |
| unicode/utf8 | [unicode_utf8](../../tests/stdlib/calls/unicode_utf8.go) | [unicode_utf8](../../tests/stdlib/constants/unicode_utf8.go) | [ExampleDecodeRuneInString](https://github.com/golang/go/blob/go1.22.12/src/unicode/utf8/example_test.go#L76) | 通過 |
| unsafe | [unsafe](../../tests/stdlib/calls/unsafe.go) |  |  | 拒絕 |
