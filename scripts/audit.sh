#!/usr/bin/env bash
# Audit a built ScrollSwitch.app: dependencies, forbidden source patterns,
# linked libraries, undefined symbols, signature/entitlements and Info.plist.
# Usage: scripts/audit.sh path/to/ScrollSwitch.app
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-}"
if [ -z "$APP" ] || [ ! -d "$APP" ]; then
    echo "usage: $0 path/to/ScrollSwitch.app" >&2
    exit 2
fi
APP="$(cd "$APP" && pwd)"
EXE="$APP/Contents/MacOS/ScrollSwitch"
PLIST="$APP/Contents/Info.plist"
[ -x "$EXE" ] || { echo "missing executable: $EXE" >&2; exit 2; }

SDK="$(xcrun --show-sdk-path)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FAILED=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }
indent() { sed 's/^/        /'; }

# 1. No external dependencies.
echo "== 1. External dependencies"
ok=1
if rg -n --fixed-strings '.package(' "$ROOT/Package.swift" >"$TMP/pkg.txt"; then
    fail "Package.swift declares package dependencies"
    indent <"$TMP/pkg.txt"
    ok=0
fi
if [ -e "$ROOT/Package.resolved" ]; then
    fail "Package.resolved exists"
    ok=0
fi
[ "$ok" = 1 ] && pass "no package dependencies"

# 2. Forbidden patterns in sources.
echo "== 2. Forbidden source patterns"
forbidden=(
    dlopen dlsym NSClassFromString NSSelectorFromString @_silgen_name
    PrivateFrameworks swipescrolldirection URLSession NWConnection
    "import Network" CFNetwork
)
: >"$TMP/forbidden-args.txt"
for p in "${forbidden[@]}"; do printf '%s\n' "$p" >>"$TMP/forbidden-args.txt"; done
if rg -n -i --fixed-strings -f "$TMP/forbidden-args.txt" "$ROOT/Sources" >"$TMP/hits.txt"; then
    fail "forbidden patterns found in Sources/"
    indent <"$TMP/hits.txt"
else
    pass "no forbidden patterns in Sources/"
fi

# 3. Linked libraries.
echo "== 3. Linked libraries"
otool -L "$EXE" | awk 'NR > 1 { print $1 }' | sort -u >"$TMP/libs.txt"
if rg -v '^(/System/Library/Frameworks/|/usr/lib/)' "$TMP/libs.txt" >"$TMP/badlibs.txt" \
    || rg -F 'PrivateFrameworks' "$TMP/libs.txt" >"$TMP/badlibs.txt"; then
    fail "linked libraries outside /System/Library/Frameworks and /usr/lib"
    indent <"$TMP/badlibs.txt"
else
    pass "$(wc -l <"$TMP/libs.txt" | tr -d ' ') libraries, all under /System/Library/Frameworks or /usr/lib"
fi

# 4. Undefined symbols.
echo "== 4. Undefined symbols"
nm -u -j "$EXE" | rg '^_' | sort -u >"$TMP/undef.txt"
total="$(wc -l <"$TMP/undef.txt" | tr -d ' ')"
echo "        $total undefined symbols"

# 4a. Every symbol is exported by an SDK .tbd (private frameworks excluded).
# Class symbols are listed in .tbd files as "Foo" under objc-classes.
awk '{ print; if (match($0, /^_OBJC_(META)?CLASS_\$_/)) print substr($0, RLENGTH + 1) }' \
    "$TMP/undef.txt" | sort -u >"$TMP/tbd-patterns.txt"
rg --no-ignore -F -w -o -N --no-filename -f "$TMP/tbd-patterns.txt" \
    -g '*.tbd' -g '!**/PrivateFrameworks/**' \
    "$SDK/System/Library/Frameworks" "$SDK/usr/lib" | sort -u >"$TMP/tbd-found.txt"
awk 'NR == FNR { found[$0] = 1; next }
     {
         cls = ""
         if (match($0, /^_OBJC_(META)?CLASS_\$_/)) cls = substr($0, RLENGTH + 1)
         if (!($0 in found) && !(cls != "" && (cls in found))) print
     }' "$TMP/tbd-found.txt" "$TMP/undef.txt" >"$TMP/tbd-missing.txt"
if [ -s "$TMP/tbd-missing.txt" ]; then
    fail "symbols not found in any SDK .tbd"
    indent <"$TMP/tbd-missing.txt"
else
    pass "all $total symbols are exported by SDK .tbd files"
fi

# 4b. C/ObjC symbols appear as words in public SDK headers. Swift mangled names,
# the Swift runtime (including its _Tt-mangled classes), compiler-emitted ARC
# entry points (not declared in any public header), and compiler/linker reserved
# names (leading "__") are skipped.
awk '
    /^_\$s/ { next }
    /^_swift/ { next }
    /^_OBJC_(META)?CLASS_\$__Tt/ { next }
    /^_objc_(retain|release|autorelease|unsafeClaim|opt_)/ { next }
    /^__/ { next }
    {
        name = $0
        if (match(name, /^_OBJC_(META)?CLASS_\$_/)) name = substr(name, RLENGTH + 1)
        else name = substr(name, 2)
        print $0 "\t" name
    }' "$TMP/undef.txt" >"$TMP/c-symbols.tsv"
cut -f2 "$TMP/c-symbols.tsv" | sort -u >"$TMP/hdr-patterns.txt"
shopt -s nullglob
hdr_dirs=("$SDK"/System/Library/Frameworks/*/Headers "$SDK/usr/include")
shopt -u nullglob
rg --no-ignore -F -w -o -N --no-filename -f "$TMP/hdr-patterns.txt" \
    "${hdr_dirs[@]}" | sort -u >"$TMP/hdr-found.txt"
awk -F'\t' 'NR == FNR { found[$0] = 1; next } !($2 in found) { print $1 }' \
    "$TMP/hdr-found.txt" "$TMP/c-symbols.tsv" >"$TMP/hdr-missing.txt"
if [ -s "$TMP/hdr-missing.txt" ]; then
    fail "C/ObjC symbols not found in public SDK headers"
    indent <"$TMP/hdr-missing.txt"
else
    pass "all $(wc -l <"$TMP/c-symbols.tsv" | tr -d ' ') C/ObjC symbols appear in public SDK headers"
fi
echo "        Note: these checks cannot fully prove that only public API is used."

# 5. Signature and entitlements.
echo "== 5. Signature and entitlements"
codesign -d --entitlements - --xml "$APP" >"$TMP/ent.txt" 2>/dev/null || true
if rg -q -F '<key>' "$TMP/ent.txt"; then
    fail "entitlements are not empty"
    indent <"$TMP/ent.txt"
else
    pass "entitlements are empty"
fi
codesign -dv "$APP" >"$TMP/sig.txt" 2>&1 || true
if rg -q 'flags=.*\(.*runtime.*\)' "$TMP/sig.txt"; then
    pass "hardened runtime enabled"
else
    fail "hardened runtime flag missing"
    rg 'flags=' "$TMP/sig.txt" | indent
fi

# 6. Info.plist.
echo "== 6. Info.plist"
if [ "$(plutil -extract LSUIElement raw -o - "$PLIST" 2>/dev/null)" = "true" ]; then
    pass "LSUIElement is true"
else
    fail "LSUIElement is not true"
fi
if [ "$(plutil -extract CFBundleIdentifier raw -o - "$PLIST" 2>/dev/null)" = "io.github.hytfjwr.ScrollSwitch" ]; then
    pass "CFBundleIdentifier is io.github.hytfjwr.ScrollSwitch"
else
    fail "CFBundleIdentifier mismatch"
fi

echo
if [ "$FAILED" = 0 ]; then
    echo "AUDIT PASSED"
else
    echo "AUDIT FAILED"
    exit 1
fi
