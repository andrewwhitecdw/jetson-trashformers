#!/bin/bash
# Self-contained regression tests for getDependencies.
# Run from the repository root: bash tests/test_getDependencies.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
GETDEPS="$REPO_DIR/getDependencies"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/util" "$TMP/lib" "$TMP/bin"

# Mock external commands so the test is hermetic and offline.
cat > "$TMP/bin/wget" <<'EOF'
#!/bin/bash
echo "MOCK wget $*"
touch "$PWD/zigbee_sdk_linux_v1_00.zip"
EOF
chmod +x "$TMP/bin/wget"

cat > "$TMP/bin/unzip" <<'EOF'
#!/bin/bash
echo "MOCK unzip $*"
mkdir -p ZIGBEE_SDK_Linux_v1_00/include
mkdir -p ZIGBEE_SDK_Linux_v1_00/lib
mkdir -p ZIGBEE_SDK_Linux_v1_00/src
touch ZIGBEE_SDK_Linux_v1_00/include/zigbee.h
touch ZIGBEE_SDK_Linux_v1_00/lib/libzgb.a
EOF
chmod +x "$TMP/bin/unzip"

cat > "$TMP/bin/make" <<'EOF'
#!/bin/bash
echo "MOCK make $*"
EOF
chmod +x "$TMP/bin/make"

export PATH="$TMP/bin:$PATH"

run_with_input() {
    local input="$1"
    cd "$TMP"
    printf '%s\n' "$input" | bash "$GETDEPS"
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local msg="$3"
    if [[ "$haystack" != *"$needle"* ]]; then
        echo "FAIL: $msg"
        echo "Expected substring: $needle"
        echo "Got: $haystack"
        exit 1
    fi
}

reset_tmp() {
    rm -f "$TMP/util/zigbee.h" "$TMP/lib/libzgb.a"
    rm -rf "$TMP/ZIGBEE_SDK_Linux_v1_00"
    rm -f "$TMP/zigbee_sdk_linux_v1_00.zip"
}

# Test: both dependencies present -> skip prompt entirely.
echo "=== TEST: both dependencies already installed ==="
reset_tmp
touch "$TMP/util/zigbee.h" "$TMP/lib/libzgb.a"
output=$(run_with_input "")
assert_contains "$output" "Remote dependancies already installed" \
    "expected idempotency message when both files exist"
echo "PASS"

# Test: only header present -> still prompts/download.
echo "=== TEST: only header present triggers download ==="
reset_tmp
touch "$TMP/util/zigbee.h"
output=$(run_with_input "")
assert_contains "$output" "Downloading Zigbee Dependencies" \
    "expected download when only header is present"
[[ -f "$TMP/lib/libzgb.a" ]]
echo "PASS"

# Test: only library present -> still prompts/download.
echo "=== TEST: only library present triggers download ==="
reset_tmp
touch "$TMP/lib/libzgb.a"
output=$(run_with_input "")
assert_contains "$output" "Downloading Zigbee Dependencies" \
    "expected download when only library is present"
[[ -f "$TMP/util/zigbee.h" ]]
echo "PASS"

# Test: empty input should default to downloading.
echo "=== TEST: empty input downloads ==="
reset_tmp
output=$(run_with_input "")
assert_contains "$output" "Downloading Zigbee Dependencies" \
    "expected download on empty input"
[[ -f "$TMP/util/zigbee.h" && -f "$TMP/lib/libzgb.a" ]]
echo "PASS"

# Test: explicit 'Y' and 'y' should download.
for ans in Y y; do
    echo "=== TEST: '$ans' downloads ==="
    reset_tmp
    output=$(run_with_input "$ans")
    assert_contains "$output" "Downloading Zigbee Dependencies" \
        "expected download on $ans"
    [[ -f "$TMP/util/zigbee.h" && -f "$TMP/lib/libzgb.a" ]]
    echo "PASS"
done

# Test: 'n', 'N' and multi-character input should abort.
for ans in n N yes; do
    echo "=== TEST: '$ans' aborts ==="
    reset_tmp
    output=$(run_with_input "$ans")
    assert_contains "$output" "ABORT DOWNLOAD DEPENDANCIES" \
        "expected abort on $ans"
    [[ ! -f "$TMP/util/zigbee.h" && ! -f "$TMP/lib/libzgb.a" ]]
    echo "PASS"
done

echo "ALL TESTS PASSED"
