#!/usr/bin/env bash
# Audit a built ScrollSwitch.app: dependencies, forbidden source patterns,
# linked libraries, undefined symbols, signature/entitlements and Info.plist.
# Usage: scripts/audit.sh path/to/ScrollSwitch.app
#
# Every check fails closed: a missing tool, an empty input list or a failing
# command is reported as FAIL, never as PASS.
set -uo pipefail

# Symbols that are not looked up in SDK headers. Each entry is "label::regex"
# (ripgrep syntax, matched against `nm` output) and is applied in order, so a
# symbol is counted under the first entry that matches it. Excluded counts are
# printed so that the exclusion list cannot silently grow.
EXCLUDES=(
    'Swift mangled names::^_\$s'
    'Swift runtime::^_swift'
    'Swift runtime classes::^_OBJC_(META)?CLASS_\$__Tt'
    'compiler-emitted ARC entry points::^_objc_(retain|release|autorelease|unsafeClaim|opt_)'
    'reserved names (leading "__")::^__'
)

# Source patterns that must not appear in Sources/. The *(rawValue forms stop
# event fields, types and masks from being spelled as numbers that the SDK
# headers do not declare.
FORBIDDEN=(
    dlopen dlsym NSClassFromString NSSelectorFromString @_silgen_name
    PrivateFrameworks swipescrolldirection URLSession NWConnection
    "import Network" CFNetwork
    "CGEventField(rawValue" "CGEventType(rawValue" "CGEventMask(rawValue"
)

FAILED=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }
indent() { sed 's/^/        /'; }
die() { echo "FAIL  $1"; echo "AUDIT FAILED"; exit 1; }

# 0. Prerequisites.
for tool in xcrun nm otool codesign plutil rg awk; do
    command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-}"
if [ -z "$APP" ]; then
    echo "usage: $0 path/to/ScrollSwitch.app" >&2
    exit 2
fi
[ -d "$APP" ] || die "app bundle not found: $APP"
APP="$(cd "$APP" && pwd)"
EXE="$APP/Contents/MacOS/ScrollSwitch"
PLIST="$APP/Contents/Info.plist"
[ -x "$EXE" ] || die "missing executable: $EXE"
[ -f "$PLIST" ] || die "missing Info.plist: $PLIST"

SDK="$(xcrun --show-sdk-path 2>/dev/null)" || die "xcrun --show-sdk-path failed"
for d in "$SDK/System/Library/Frameworks" "$SDK/usr/lib" "$SDK/usr/include"; do
    [ -d "$d" ] || die "SDK directory not found: $d"
done

TMP="$(mktemp -d)" || die "mktemp failed"
trap 'rm -rf "$TMP"' EXIT

# Run ripgrep with stdout in a file. Returns 0 (match), 1 (no match) or
# 2 (error, already reported as FAIL).
# Usage: run_rg OUTFILE DESCRIPTION rg-args...
run_rg() {
    local out="$1" desc="$2"
    shift 2
    rg "$@" >"$out" 2>"$TMP/rg.err"
    local rc=$?
    if [ "$rc" -ge 2 ]; then
        fail "ripgrep failed ($desc)"
        indent <"$TMP/rg.err"
        return 2
    fi
    return "$rc"
}

# Count lines of a file as a bare number.
count_lines() { wc -l <"$1" | tr -d ' '; }

# 1. No external dependencies.
echo "== 1. External dependencies"
ok=1
run_rg "$TMP/pkg.txt" "Package.swift" -n --fixed-strings '.package(' "$ROOT/Package.swift"
case $? in
    0) fail "Package.swift declares package dependencies"; indent <"$TMP/pkg.txt"; ok=0 ;;
    1) ;;
    *) ok=0 ;;
esac
if [ -e "$ROOT/Package.resolved" ]; then
    fail "Package.resolved exists"
    ok=0
fi
[ "$ok" = 1 ] && pass "no package dependencies"

# 2. Forbidden patterns in sources.
echo "== 2. Forbidden source patterns"
[ -d "$ROOT/Sources" ] || die "Sources directory not found: $ROOT/Sources"
printf '%s\n' "${FORBIDDEN[@]}" >"$TMP/forbidden-args.txt"
run_rg "$TMP/hits.txt" "Sources" -n -i --fixed-strings -f "$TMP/forbidden-args.txt" "$ROOT/Sources"
case $? in
    0) fail "forbidden patterns found in Sources/"; indent <"$TMP/hits.txt" ;;
    1) pass "no forbidden patterns in Sources/" ;;
esac

# 3. Linked libraries.
echo "== 3. Linked libraries"
if ! otool -L "$EXE" >"$TMP/otool.txt" 2>"$TMP/otool.err"; then
    fail "otool -L failed"
    indent <"$TMP/otool.err"
else
    awk 'NR > 1 { print $1 }' "$TMP/otool.txt" | sort -u >"$TMP/libs.txt"
    if [ ! -s "$TMP/libs.txt" ]; then
        fail "otool -L listed no libraries"
    else
        bad=0
        run_rg "$TMP/badlibs.txt" "libraries" -v '^(/System/Library/Frameworks/|/usr/lib/)' "$TMP/libs.txt"
        case $? in
            0) bad=1 ;;
            1) ;;
            *) bad=2 ;;
        esac
        if [ "$bad" = 0 ]; then
            run_rg "$TMP/badlibs2.txt" "libraries" -F 'PrivateFrameworks' "$TMP/libs.txt"
            case $? in
                0) bad=1; cp "$TMP/badlibs2.txt" "$TMP/badlibs.txt" ;;
                1) ;;
                *) bad=2 ;;
            esac
        fi
        if [ "$bad" = 1 ]; then
            fail "linked libraries outside /System/Library/Frameworks and /usr/lib"
            indent <"$TMP/badlibs.txt"
        elif [ "$bad" = 0 ]; then
            pass "$(count_lines "$TMP/libs.txt") libraries, all under /System/Library/Frameworks or /usr/lib"
        fi
    fi
fi

# 4. Undefined symbols.
echo "== 4. Undefined symbols"
audit_symbols() {
    if ! nm -u -j "$EXE" >"$TMP/nm.txt" 2>"$TMP/nm.err"; then
        fail "nm -u failed"
        indent <"$TMP/nm.err"
        return
    fi
    run_rg "$TMP/undef.raw" "undefined symbols" '^_' "$TMP/nm.txt"
    case $? in
        0) ;;
        1) fail "nm -u listed no undefined symbols"; return ;;
        *) return ;;
    esac
    sort -u "$TMP/undef.raw" >"$TMP/undef.txt"
    local total
    total="$(count_lines "$TMP/undef.txt")"
    echo "        $total undefined symbols"

    # 4a. Every symbol is exported by an SDK .tbd (private frameworks excluded).
    # Class symbols are listed in .tbd files as "Foo" under objc-classes.
    awk '{ print; if (match($0, /^_OBJC_(META)?CLASS_\$_/)) print substr($0, RLENGTH + 1) }' \
        "$TMP/undef.txt" | sort -u >"$TMP/tbd-patterns.txt"
    run_rg "$TMP/tbd-found.raw" "SDK .tbd files" --no-ignore -F -w -o -N --no-filename \
        -f "$TMP/tbd-patterns.txt" -g '*.tbd' -g '!**/PrivateFrameworks/**' \
        "$SDK/System/Library/Frameworks" "$SDK/usr/lib"
    case $? in
        0|1) ;;
        *) return ;;
    esac
    sort -u "$TMP/tbd-found.raw" >"$TMP/tbd-found.txt"
    # Match by file name, not NR == FNR: that would pass everything through when
    # the first file is empty.
    awk 'FILENAME == ARGV[1] { found[$0] = 1; next }
         {
             cls = ""
             if (match($0, /^_OBJC_(META)?CLASS_\$_/)) cls = substr($0, RLENGTH + 1)
             if (!($0 in found) && !(cls != "" && (cls in found))) print
         }' "$TMP/tbd-found.txt" "$TMP/undef.txt" >"$TMP/tbd-missing.txt"
    if [ -s "$TMP/tbd-missing.txt" ]; then
        fail "symbols not found in any SDK .tbd"
        indent <"$TMP/tbd-missing.txt"
    else
        pass "all $total symbols are exported by SDK .tbd files (heuristic)"
    fi

    # 4b. C/ObjC symbols appear as words in public SDK headers. Symbols matching
    # EXCLUDES (see top of file) are skipped; the counts are printed.
    cp "$TMP/undef.txt" "$TMP/remaining.txt"
    local summary="" entry label re n
    for entry in "${EXCLUDES[@]}"; do
        label="${entry%%::*}"
        re="${entry#*::}"
        run_rg "$TMP/excluded.txt" "exclusion: $label" "$re" "$TMP/remaining.txt"
        case $? in
            0) n="$(count_lines "$TMP/excluded.txt")" ;;
            1) n=0 ;;
            *) return ;;
        esac
        run_rg "$TMP/remaining.next" "exclusion: $label" -v "$re" "$TMP/remaining.txt"
        case $? in
            0|1) mv "$TMP/remaining.next" "$TMP/remaining.txt" ;;
            *) return ;;
        esac
        summary="$summary${summary:+, }$label: $n"
    done
    echo "        excluded from header check -> $summary"

    awk '{
        name = $0
        if (match(name, /^_OBJC_(META)?CLASS_\$_/)) name = substr(name, RLENGTH + 1)
        else name = substr(name, 2)
        print $0 "\t" name
    }' "$TMP/remaining.txt" >"$TMP/c-symbols.tsv"
    local csym
    csym="$(count_lines "$TMP/c-symbols.tsv")"
    if [ "$csym" = 0 ]; then
        pass "no C/ObjC symbols left to look up in headers"
    else
        cut -f2 "$TMP/c-symbols.tsv" | sort -u >"$TMP/hdr-patterns.txt"
        # Nested frameworks keep their headers below the outer framework, so
        # collect every real Headers directory instead of globbing one level.
        if ! find "$SDK/System/Library/Frameworks" -name Headers -type d >"$TMP/hdr-dirs.txt" 2>"$TMP/find.err"; then
            fail "listing SDK header directories failed"
            indent <"$TMP/find.err"
            return
        fi
        echo "$SDK/usr/include" >>"$TMP/hdr-dirs.txt"
        if [ "$(count_lines "$TMP/hdr-dirs.txt")" -lt 2 ]; then
            fail "no SDK header directories found"
            return
        fi
        local dirs=() d
        while IFS= read -r d; do dirs+=("$d"); done <"$TMP/hdr-dirs.txt"
        run_rg "$TMP/hdr-found.raw" "SDK headers" --no-ignore -F -w -o -N --no-filename \
            -f "$TMP/hdr-patterns.txt" "${dirs[@]}"
        case $? in
            0|1) ;;
            *) return ;;
        esac
        sort -u "$TMP/hdr-found.raw" >"$TMP/hdr-found.txt"
        awk -F'\t' 'FILENAME == ARGV[1] { found[$0] = 1; next } !($2 in found) { print $1 }' \
            "$TMP/hdr-found.txt" "$TMP/c-symbols.tsv" >"$TMP/hdr-missing.txt"
        if [ -s "$TMP/hdr-missing.txt" ]; then
            fail "C/ObjC symbols not found in public SDK headers"
            indent <"$TMP/hdr-missing.txt"
        else
            pass "all $csym C/ObjC symbols appear in public SDK headers (heuristic)"
        fi
    fi
    echo "        Note: these checks cannot fully prove that only public API is used."
}
audit_symbols

# 5. Signature and entitlements.
echo "== 5. Signature and entitlements"
if codesign --verify --strict "$APP" >"$TMP/verify.txt" 2>&1; then
    pass "code signature verifies (--strict)"
else
    fail "codesign --verify --strict failed"
    indent <"$TMP/verify.txt"
fi
if codesign -d --entitlements - --xml "$APP" >"$TMP/ent.txt" 2>"$TMP/ent.err"; then
    run_rg "$TMP/ent.hit" "entitlements" -F '<key>' "$TMP/ent.txt"
    case $? in
        0) fail "entitlements are not empty"; indent <"$TMP/ent.txt" ;;
        1) pass "entitlements are empty" ;;
    esac
else
    fail "could not read entitlements (codesign -d --entitlements failed)"
    indent <"$TMP/ent.err"
fi
if codesign -dv "$APP" >"$TMP/sig.txt" 2>&1; then
    run_rg "$TMP/flags.txt" "signature flags" 'flags=.*\(.*runtime.*\)' "$TMP/sig.txt"
    case $? in
        0) pass "hardened runtime enabled" ;;
        1)
            fail "hardened runtime flag missing"
            rg 'flags=' "$TMP/sig.txt" | indent
            ;;
    esac
else
    fail "codesign -dv failed"
    indent <"$TMP/sig.txt"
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
