# 標準庫逐套件驗證

以 go1.22.12 Linux amd64、CGO_ENABLED=0 為基準。下列 162 個公開套件均通過單獨匯入檢查及聯合執行。
連結指向通過 Go、gocaml -O0 及 -O2 對照的個別案例。最後一欄是套件本身全部 GoFiles 的靜態檢查。
空白處代表該類沒有案例。完整判定方式見 [驗證說明](README.md)。

| 套件 | 呼叫案例 | 常量 | Go 官方範例 | 原始碼 --check |
| --- | --- | --- | --- | --- |
| archive/tar | [archive_tar](calls/archive_tar.go) |  |  | 拒絕 |
| archive/zip | [archive_zip](calls/archive_zip.go) |  |  | 拒絕 |
| bufio | [bufio](calls/bufio.go) |  |  | 拒絕 |
| bytes | [bytes](calls/bytes.go)、[bytes_buffer](calls/bytes_buffer.go)、[bytes_view](calls/bytes_view.go) |  | [ExampleBuffer_Bytes](https://github.com/golang/go/blob/go1.22.12/src/bytes/example_test.go#L34)、[ExampleBuffer_Next](https://github.com/golang/go/blob/go1.22.12/src/bytes/example_test.go#L80)、[ExampleClone](https://github.com/golang/go/blob/go1.22.12/src/bytes/example_test.go#L126) | 拒絕 |
| cmp | [cmp](calls/cmp.go) |  |  | 拒絕 |
| compress/bzip2 | [compress_bzip2](calls/compress_bzip2.go) |  |  | 拒絕 |
| compress/flate | [compress_flate](calls/compress_flate.go) |  |  | 拒絕 |
| compress/gzip | [compress_gzip](calls/compress_gzip.go) |  |  | 拒絕 |
| compress/lzw | [compress_lzw](calls/compress_lzw.go) |  |  | 拒絕 |
| compress/zlib | [compress_zlib](calls/compress_zlib.go) |  |  | 拒絕 |
| container/heap | [container_heap](calls/container_heap.go) |  |  | 拒絕 |
| container/list | [container_list](calls/container_list.go) |  |  | 拒絕 |
| container/ring | [container_ring](calls/container_ring.go) |  |  | 拒絕 |
| context | [context](calls/context.go) |  |  | 拒絕 |
| crypto | [crypto](calls/crypto.go) |  |  | 拒絕 |
| crypto/aes | [crypto_aes](calls/crypto_aes.go) |  |  | 拒絕 |
| crypto/cipher | [crypto_cipher](calls/crypto_cipher.go) |  |  | 拒絕 |
| crypto/des | [crypto_des](calls/crypto_des.go) |  |  | 拒絕 |
| crypto/dsa | [crypto_dsa](calls/crypto_dsa.go) | [crypto_dsa](constants/crypto_dsa.go) |  | 拒絕 |
| crypto/ecdh | [crypto_ecdh](calls/crypto_ecdh.go) |  |  | 拒絕 |
| crypto/ecdsa | [crypto_ecdsa](calls/crypto_ecdsa.go) |  |  | 拒絕 |
| crypto/ed25519 | [crypto_ed25519](calls/crypto_ed25519.go) | [crypto_ed25519](constants/crypto_ed25519.go) |  | 拒絕 |
| crypto/elliptic | [crypto_elliptic](calls/crypto_elliptic.go) |  |  | 拒絕 |
| crypto/hmac | [crypto_hmac](calls/crypto_hmac.go)、[crypto_hmac_new](calls/crypto_hmac_new.go) |  |  | 拒絕 |
| crypto/md5 | [crypto_md5](calls/crypto_md5.go) |  |  | 拒絕 |
| crypto/rand | [crypto_rand](calls/crypto_rand.go) |  |  | 拒絕 |
| crypto/rc4 | [crypto_rc4](calls/crypto_rc4.go) |  |  | 拒絕 |
| crypto/rsa | [crypto_rsa](calls/crypto_rsa.go) | [crypto_rsa](constants/crypto_rsa.go) |  | 拒絕 |
| crypto/sha1 | [crypto_sha1](calls/crypto_sha1.go) |  |  | 拒絕 |
| crypto/sha256 | [crypto_sha256](calls/crypto_sha256.go) |  | [ExampleSum256](https://github.com/golang/go/blob/go1.22.12/src/crypto/sha256/example_test.go#L15) | 拒絕 |
| crypto/sha512 | [crypto_sha512](calls/crypto_sha512.go) |  |  | 拒絕 |
| crypto/subtle | [crypto_subtle](calls/crypto_subtle.go) |  |  | 拒絕 |
| crypto/tls | [crypto_tls](calls/crypto_tls.go) |  |  | 拒絕 |
| crypto/x509 | [crypto_x509](calls/crypto_x509.go) |  |  | 拒絕 |
| crypto/x509/pkix | [crypto_x509_pkix](calls/crypto_x509_pkix.go) |  |  | 拒絕 |
| database/sql | [database_sql](calls/database_sql.go) |  |  | 拒絕 |
| database/sql/driver | [database_sql_driver](calls/database_sql_driver.go) |  |  | 拒絕 |
| debug/buildinfo | [debug_buildinfo](calls/debug_buildinfo.go) |  |  | 拒絕 |
| debug/dwarf | [debug_dwarf](calls/debug_dwarf.go) |  |  | 拒絕 |
| debug/elf | [debug_elf](calls/debug_elf.go) |  |  | 拒絕 |
| debug/gosym | [debug_gosym](calls/debug_gosym.go) |  |  | 拒絕 |
| debug/macho | [debug_macho](calls/debug_macho.go) |  |  | 拒絕 |
| debug/pe | [debug_pe](calls/debug_pe.go) | [debug_pe](constants/debug_pe.go) |  | 拒絕 |
| debug/plan9obj | [debug_plan9obj](calls/debug_plan9obj.go) | [debug_plan9obj](constants/debug_plan9obj.go) |  | 拒絕 |
| embed | [embed](calls/embed.go) |  |  | 拒絕 |
| encoding | [encoding](calls/encoding.go) |  |  | 拒絕 |
| encoding/ascii85 | [encoding_ascii85](calls/encoding_ascii85.go) |  |  | 拒絕 |
| encoding/asn1 | [encoding_asn1](calls/encoding_asn1.go) |  |  | 拒絕 |
| encoding/base32 | [encoding_base32](calls/encoding_base32.go) |  |  | 拒絕 |
| encoding/base64 | [encoding_base64](calls/encoding_base64.go) | [encoding_base64](constants/encoding_base64.go) | [ExampleEncoding_EncodeToString](https://github.com/golang/go/blob/go1.22.12/src/encoding/base64/example_test.go#L30) | 拒絕 |
| encoding/binary | [encoding_binary](calls/encoding_binary.go) |  |  | 拒絕 |
| encoding/csv | [encoding_csv](calls/encoding_csv.go) |  |  | 拒絕 |
| encoding/gob | [encoding_gob](calls/encoding_gob.go) |  |  | 拒絕 |
| encoding/hex | [encoding_hex](calls/encoding_hex.go)、[hex_writeback](calls/hex_writeback.go) |  | [ExampleEncodeToString](https://github.com/golang/go/blob/go1.22.12/src/encoding/hex/example_test.go#L90) | 拒絕 |
| encoding/json | [encoding_json](calls/encoding_json.go) |  | [ExampleValid](https://github.com/golang/go/blob/go1.22.12/src/encoding/json/example_test.go#L295) | 拒絕 |
| encoding/pem | [encoding_pem](calls/encoding_pem.go) |  |  | 拒絕 |
| encoding/xml | [encoding_xml](calls/encoding_xml.go) |  |  | 拒絕 |
| errors | [errors](calls/errors.go) |  | [ExampleNew](https://github.com/golang/go/blob/go1.22.12/src/errors/example_test.go#L39) | 拒絕 |
| expvar | [expvar](calls/expvar.go) |  |  | 拒絕 |
| flag | [flag](calls/flag.go) |  |  | 拒絕 |
| fmt | [fmt](calls/fmt.go) |  |  | 拒絕 |
| go/ast | [go_ast](calls/go_ast.go) |  |  | 拒絕 |
| go/build | [go_build](calls/go_build.go) |  |  | 拒絕 |
| go/build/constraint | [go_build_constraint](calls/go_build_constraint.go) |  |  | 拒絕 |
| go/constant | [go_constant](calls/go_constant.go) |  |  | 拒絕 |
| go/doc | [go_doc](calls/go_doc.go) |  |  | 拒絕 |
| go/doc/comment | [go_doc_comment](calls/go_doc_comment.go) |  |  | 拒絕 |
| go/format | [go_format](calls/go_format.go) |  |  | 拒絕 |
| go/importer | [go_importer](calls/go_importer.go) |  |  | 拒絕 |
| go/parser | [go_parser](calls/go_parser.go) |  |  | 拒絕 |
| go/printer | [go_printer](calls/go_printer.go) | [go_printer](constants/go_printer.go) |  | 拒絕 |
| go/scanner | [go_scanner](calls/go_scanner.go) | [go_scanner](constants/go_scanner.go) |  | 拒絕 |
| go/token | [go_token](calls/go_token.go) |  |  | 拒絕 |
| go/types | [go_types](calls/go_types.go) |  |  | 拒絕 |
| go/version | [go_version](calls/go_version.go) |  |  | 拒絕 |
| hash | [hash](calls/hash.go) |  |  | 拒絕 |
| hash/adler32 | [hash_adler32](calls/hash_adler32.go) |  |  | 拒絕 |
| hash/crc32 | [hash_crc32](calls/hash_crc32.go) |  | [ExampleMakeTable](https://github.com/golang/go/blob/go1.22.12/src/hash/crc32/example_test.go#L12) | 拒絕 |
| hash/crc64 | [hash_crc64](calls/hash_crc64.go) |  |  | 拒絕 |
| hash/fnv | [hash_fnv](calls/hash_fnv.go) |  |  | 拒絕 |
| hash/maphash | [hash_maphash](calls/hash_maphash.go) |  |  | 拒絕 |
| html | [html](calls/html.go) |  | [ExampleEscapeString](https://github.com/golang/go/blob/go1.22.12/src/html/example_test.go#L12) | 拒絕 |
| html/template | [html_template](calls/html_template.go) |  |  | 拒絕 |
| image | [image](calls/image.go) |  |  | 拒絕 |
| image/color | [image_color](calls/image_color.go) |  |  | 拒絕 |
| image/color/palette | [image_color_palette](calls/image_color_palette.go) |  |  | 拒絕 |
| image/draw | [image_draw](calls/image_draw.go) | [image_draw](constants/image_draw.go) |  | 拒絕 |
| image/gif | [image_gif](calls/image_gif.go) | [image_gif](constants/image_gif.go) |  | 拒絕 |
| image/jpeg | [image_jpeg](calls/image_jpeg.go) | [image_jpeg](constants/image_jpeg.go) |  | 拒絕 |
| image/png | [image_png](calls/image_png.go) | [image_png](constants/image_png.go) |  | 拒絕 |
| index/suffixarray | [index_suffixarray](calls/index_suffixarray.go) |  |  | 拒絕 |
| io | [io](calls/io.go) |  |  | 拒絕 |
| io/fs | [io_fs](calls/io_fs.go)、[io_fs_patherror](calls/io_fs_patherror.go) |  |  | 拒絕 |
| io/ioutil | [io_ioutil](calls/io_ioutil.go) |  |  | 拒絕 |
| log | [log](calls/log.go) |  |  | 拒絕 |
| log/slog | [log_slog](calls/log_slog.go) |  |  | 拒絕 |
| log/syslog | [log_syslog](calls/log_syslog.go) | [log_syslog](constants/log_syslog.go) |  | 拒絕 |
| maps | [maps](calls/maps.go)、[maps_delete_func](calls/maps_delete_func.go)、[maps_equal_func](calls/maps_equal_func.go)、[maps_int](calls/maps_int.go)、[maps_make](calls/maps_make.go) |  |  | 拒絕 |
| math | [math](calls/math.go) | [math](constants/math.go) |  | 拒絕 |
| math/big | [math_big](calls/math_big.go) |  |  | 拒絕 |
| math/bits | [math_bits](calls/math_bits.go) |  | [ExampleAdd64](https://github.com/golang/go/blob/go1.22.12/src/math/bits/example_math_test.go#L37)、[ExampleOnesCount16](https://github.com/golang/go/blob/go1.22.12/src/math/bits/example_test.go#L74) | 拒絕 |
| math/cmplx | [math_cmplx](calls/math_cmplx.go) |  |  | 拒絕 |
| math/rand | [math_rand](calls/math_rand.go) |  |  | 拒絕 |
| math/rand/v2 | [math_rand_v2](calls/math_rand_v2.go) |  |  | 拒絕 |
| mime | [mime](calls/mime.go) |  |  | 拒絕 |
| mime/multipart | [mime_multipart](calls/mime_multipart.go) |  |  | 拒絕 |
| mime/quotedprintable | [mime_quotedprintable](calls/mime_quotedprintable.go) |  |  | 拒絕 |
| net | [net](calls/net.go) |  |  | 拒絕 |
| net/http | [net_http](calls/net_http.go) | [net_http](constants/net_http.go) |  | 拒絕 |
| net/http/cgi | [net_http_cgi](calls/net_http_cgi.go) |  |  | 拒絕 |
| net/http/cookiejar | [net_http_cookiejar](calls/net_http_cookiejar.go) |  |  | 拒絕 |
| net/http/fcgi | [net_http_fcgi](calls/net_http_fcgi.go) |  |  | 拒絕 |
| net/http/httptest | [net_http_httptest](calls/net_http_httptest.go) |  |  | 拒絕 |
| net/http/httptrace | [net_http_httptrace](calls/net_http_httptrace.go) |  |  | 拒絕 |
| net/http/httputil | [net_http_httputil](calls/net_http_httputil.go) |  |  | 拒絕 |
| net/http/pprof | [net_http_pprof](calls/net_http_pprof.go) |  |  | 拒絕 |
| net/mail | [net_mail](calls/net_mail.go) |  |  | 拒絕 |
| net/netip | [net_netip](calls/net_netip.go) |  |  | 拒絕 |
| net/rpc | [net_rpc](calls/net_rpc.go) |  |  | 拒絕 |
| net/rpc/jsonrpc | [net_rpc_jsonrpc](calls/net_rpc_jsonrpc.go) |  |  | 拒絕 |
| net/smtp | [net_smtp](calls/net_smtp.go) |  |  | 拒絕 |
| net/textproto | [net_textproto](calls/net_textproto.go) |  |  | 拒絕 |
| net/url | [net_url](calls/net_url.go) |  | [ExampleQueryEscape](https://github.com/golang/go/blob/go1.22.12/src/net/url/example_test.go#L35) | 拒絕 |
| os | [os](calls/os.go) | [os](constants/os.go) |  | 拒絕 |
| os/exec | [os_exec](calls/os_exec.go) |  |  | 拒絕 |
| os/signal | [os_signal](calls/os_signal.go) |  |  | 拒絕 |
| os/user | [os_user](calls/os_user.go) |  |  | 拒絕 |
| path | [path](calls/path.go) |  | [ExampleExt](https://github.com/golang/go/blob/go1.22.12/src/path/example_test.go#L63)、[ExampleSplit](https://github.com/golang/go/blob/go1.22.12/src/path/example_test.go#L109) | 拒絕 |
| path/filepath | [path_filepath](calls/path_filepath.go) | [path_filepath](constants/path_filepath.go) |  | 拒絕 |
| plugin | [plugin](calls/plugin.go) |  |  | 拒絕 |
| reflect | [reflect](calls/reflect.go)、[reflect_type_for](calls/reflect_type_for.go) |  |  | 拒絕 |
| regexp | [regexp](calls/regexp.go) |  | [ExampleQuoteMeta](https://github.com/golang/go/blob/go1.22.12/src/regexp/example_test.go#L56)、[ExampleRegexp_FindString](https://github.com/golang/go/blob/go1.22.12/src/regexp/example_test.go#L104) | 拒絕 |
| regexp/syntax | [regexp_syntax](calls/regexp_syntax.go) |  |  | 拒絕 |
| runtime | [runtime](calls/runtime.go) | [runtime](constants/runtime.go) |  | 拒絕 |
| runtime/coverage | [runtime_coverage](calls/runtime_coverage.go) |  |  | 拒絕 |
| runtime/debug | [runtime_debug](calls/runtime_debug.go) |  |  | 拒絕 |
| runtime/metrics | [runtime_metrics](calls/runtime_metrics.go) |  |  | 拒絕 |
| runtime/pprof | [runtime_pprof](calls/runtime_pprof.go) |  |  | 拒絕 |
| runtime/race | 僅匯入 |  |  | 拒絕 |
| runtime/trace | [runtime_trace](calls/runtime_trace.go) |  |  | 拒絕 |
| slices | [slices](calls/slices.go)、[slices_delete_func](calls/slices_delete_func.go)、[slices_sort_float64](calls/slices_sort_float64.go)、[slices_sort_func](calls/slices_sort_func.go)、[slices_strings](calls/slices_strings.go) |  | [ExampleBinarySearch](https://github.com/golang/go/blob/go1.22.12/src/slices/example_test.go#L15) | 拒絕 |
| sort | [sort](calls/sort.go)、[sort_mutation](calls/sort_mutation.go)、[sort_search](calls/sort_search.go)、[sort_strings](calls/sort_strings.go) |  | [ExampleInts](https://github.com/golang/go/blob/go1.22.12/src/sort/example_test.go#L13) | 拒絕 |
| strconv | [strconv](calls/strconv.go)、[strconv_error](calls/strconv_error.go) | [strconv](constants/strconv.go) | [ExampleAppendBool](https://github.com/golang/go/blob/go1.22.12/src/strconv/example_test.go#L13) | 拒絕 |
| strings | [strings](calls/strings.go)、[strings_join](calls/strings_join.go)、[strings_map](calls/strings_map.go)、[strings_reader](calls/strings_reader.go)、[strings_word_count](calls/strings_word_count.go) |  | [ExampleCount](https://github.com/golang/go/blob/go1.22.12/src/strings/example_test.go#L94)、[ExampleCut](https://github.com/golang/go/blob/go1.22.12/src/strings/example_test.go#L102) | 拒絕 |
| sync | [sync](calls/sync.go)、[sync_once_value](calls/sync_once_value.go)、[sync_once_values](calls/sync_once_values.go) |  |  | 拒絕 |
| sync/atomic | [sync_atomic](calls/sync_atomic.go) |  |  | 拒絕 |
| syscall | [syscall](calls/syscall.go) |  |  | 拒絕 |
| testing | [testing](calls/testing.go) |  |  | 拒絕 |
| testing/fstest | [testing_fstest](calls/testing_fstest.go) |  |  | 拒絕 |
| testing/iotest | [testing_iotest](calls/testing_iotest.go) |  |  | 拒絕 |
| testing/quick | [testing_quick](calls/testing_quick.go) |  |  | 拒絕 |
| testing/slogtest | [testing_slogtest](calls/testing_slogtest.go) |  |  | 拒絕 |
| text/scanner | [text_scanner](calls/text_scanner.go) |  |  | 拒絕 |
| text/tabwriter | [text_tabwriter](calls/text_tabwriter.go) |  |  | 拒絕 |
| text/template | [text_template](calls/text_template.go) |  |  | 拒絕 |
| text/template/parse | [text_template_parse](calls/text_template_parse.go) |  |  | 拒絕 |
| time | [time](calls/time.go) | [time](constants/time.go) | [ExampleDuration_Hours](https://github.com/golang/go/blob/go1.22.12/src/time/example_test.go#L111) | 拒絕 |
| time/tzdata | 僅匯入 |  |  | 拒絕 |
| unicode | [unicode](calls/unicode.go) |  | [ExampleToUpper](https://github.com/golang/go/blob/go1.22.12/src/unicode/example_test.go#L168) | 拒絕 |
| unicode/utf16 | [unicode_utf16](calls/unicode_utf16.go) |  |  | 通過 |
| unicode/utf8 | [unicode_utf8](calls/unicode_utf8.go) | [unicode_utf8](constants/unicode_utf8.go) | [ExampleDecodeRuneInString](https://github.com/golang/go/blob/go1.22.12/src/unicode/utf8/example_test.go#L76) | 通過 |
| unsafe | [unsafe](calls/unsafe.go) |  |  | 拒絕 |
