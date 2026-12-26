#!/bin/sh
# Run with Blood 0.0.22 and Clang 16+ on PATH. Only the temporary package is built.
set -eu
umask 077
unset BLOOD_DB BLOOD_DAEMON
here=$(CDPATH= cd -P "$(dirname "$0")" && pwd)
tmp=$(mktemp -d /tmp/leaf-reader-XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' INT HUP TERM
cd -P "$tmp"
mkdir package outside shelf shelf/notes shelf/.drafts files bytes entries
cp "$here"/../reader/*.blood package/

# The fixture tree sits outside the Blood package so the compiler never loads it.
printf '# First' > shelf/a.md
printf '# 第二篇' > shelf/notes/中文.MARKDOWN
printf '# Outside' > outside/other.md
printf '# Shared' > outside/shared.md
ln -s ../outside/other.md shelf/link.md
ln -s ../outside shelf/alias
ln outside/shared.md shelf/hard.md
mkfifo shelf/pipe.md
for name in '.private.md' '.drafts/hidden.md' 'ignore.txt' 'bad:name.md' 'bad\name.md'; do
    printf '# Excluded' > "shelf/$name"
done
: > shelf/empty.md
printf ' \n' > shelf/blank.md
printf '\377\376' > shelf/broken.md
printf 'a\000b' > shelf/binary.md
deep=shelf/z/z/z/z/z/z/z/z/z/z/z/z
mkdir -p "$deep/z"
printf '# At limit' > "$deep/ok.md"
printf '# Too deep' > "$deep/z/skip.md"

# Each oversized collection has at least one valid file to avoid false positives.
dd if=/dev/zero bs=1048576 count=1 2>/dev/null | tr '\000' 'a' > bytes/1.md
cp bytes/1.md shelf/large.md
printf x >> shelf/large.md
i=2
while [ "$i" -le 17 ]; do cp bytes/1.md "bytes/$i.md"; i=$((i+1)); done
i=1
while [ "$i" -le 257 ]; do printf x > "files/$i.md"; i=$((i+1)); done
printf '# Valid' > entries/start.md
i=1
while [ "$i" -le 4096 ]; do : > "entries/$i.txt"; i=$((i+1)); done

printf 'namespace reader\n\npriv const BASE: str = "%s"\n' "$(pwd -P)" > package/posix_tests.blood
cat >> package/posix_tests.blood <<'BLOOD'

test "only readable Markdown inside the chosen directory is returned" {
    provide { std.sys.Host, std.os.Libc } {
        let root = "$BASE/shelf"
        let docs = collect(root)?
        assert docs.len() == 3
        assert docs[0].path == "a.md"
        assert docs[0].source == "# First"
        assert docs[1].path == "notes/中文.MARKDOWN"
        assert docs[1].source == "# 第二篇"
        assert docs[2].path == "z/z/z/z/z/z/z/z/z/z/z/z/ok.md"
        let replaced: Option<Vec<File>> = try collect_as(root, true)
        assert replaced.is_none()
        let single = collect_as("$root/notes/中文.MARKDOWN", true)?
        assert single.len() == 1
        assert single[0].path == "中文.MARKDOWN"
        for bad in ["../outside/other.md", "link.md", "alias", "alias/other.md", "hard.md", "pipe.md", ".private.md", ".drafts/hidden.md", "ignore.txt", "bad:name.md", "large.md", "broken.md", "binary.md", "blank.md", "empty.md", "missing.md"] {
            let result: Option<Vec<File>> = try collect("$root/$bad")
            assert result.is_none()
        }
    }
}

test "file count, aggregate input and directory entry limits reject whole selections" {
    provide { std.sys.Host, std.os.Libc } {
        let full = collect("$BASE/bytes/1.md")?
        assert full[0].source.len() == 1_048_576
        for folder in ["files", "bytes", "entries"] {
            let result: Option<Vec<File>> = try collect("$BASE/$folder")
            assert result.is_none()
        }
    }
}
BLOOD
cd package
blood test --engine native
