#!/bin/sh
# Run from the project root via make. DESTDIR is a staging root only.
set -eu
umask 022
action=$1
prefix=$2
stage=$3

fail() { printf '%s\n' "gocaml: $*" >&2; exit 1; }
case "$prefix" in /*) ;; *) fail 'PREFIX must be absolute' ;; esac
case "$stage" in ''|/*) ;; *) fail 'DESTDIR must be absolute' ;; esac
root=$stage$prefix
bin=$root/bin
cmd=$bin/gocaml
lib=$root/lib/gocaml
target=../lib/gocaml/gocaml
sdk='catalog.tsv catalog-cgo.tsv libgocamlstd.a'

# Only manage our relative link. A pre-existing program may belong to another
# package manager, and the private SDK directory must not redirect writes.
for path in "$lib" "$lib/_stdlib"; do
    [ ! -L "$path" ] || fail "refusing to follow symlink $path"
done
if [ -L "$cmd" ]; then
    [ "$(readlink "$cmd")" = "$target" ] || fail "unrelated link at $cmd"
elif [ -e "$cmd" ]; then
    fail "another command already exists at $cmd"
elif [ "$action" = uninstall ]; then
    exit 0
else
    for file in gocaml _stdlib/catalog.tsv _stdlib/catalog-cgo.tsv _stdlib/libgocamlstd.a; do
        if [ -e "$lib/$file" ] || [ -L "$lib/$file" ]; then
            fail "existing installation without a matching link at $cmd"
        fi
    done
fi

case "$action" in
    install)
        mkdir -p "$bin" "$lib"
        # Stage every file before replacing a working compiler or SDK.
        tmp=$(mktemp -d "$lib/.install.XXXXXXXX")
        trap 'rm -f "$tmp/gocaml" "$tmp/catalog.tsv" "$tmp/catalog-cgo.tsv" "$tmp/libgocamlstd.a"; rmdir "$tmp"' EXIT
        install -m 755 gocaml "$tmp/gocaml"
        for file in $sdk; do
            install -m 644 "_stdlib/$file" "$tmp/$file"
        done
        mkdir -p "$lib/_stdlib"
        for file in $sdk; do
            mv -fT "$tmp/$file" "$lib/_stdlib/$file"
        done
        mv -fT "$tmp/gocaml" "$lib/gocaml"
        if [ ! -L "$cmd" ]; then ln -sT "$target" "$cmd"; fi
        printf 'Installed %s\n' "$cmd"
        case ":$PATH:" in
            *":$prefix/bin:"*) ;;
            *) if [ -z "$stage" ]; then printf 'Add %s/bin to your PATH.\n' "$prefix"; fi ;;
        esac
        ;;
    uninstall)
        rm -f "$cmd" "$lib/gocaml"
        for file in $sdk; do rm -f "$lib/_stdlib/$file"; done
        for path in "$lib/_stdlib" "$lib"; do
            if [ -d "$path" ]; then rmdir --ignore-fail-on-non-empty "$path"; fi
        done
        printf 'Removed %s\n' "$cmd"
        ;;
    *) fail 'expected install or uninstall' ;;
esac
