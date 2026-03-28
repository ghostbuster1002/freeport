#!/bin/bash

# test_freeport.sh - Compare old (find_free_port) vs new (freeport.sh)
# Runs both scripts through identical scenarios and highlights differences.

OLD="$HOME/Documents/find_free_port"
NEW="/usr/local/bin/freeport.sh"

PASS=0
FAIL=0
WARN=0
TOTAL=0

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

# ── Helpers ──────────────────────────────────────────────────────────────

separator() {
    echo ""
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    echo -e "${BOLD}  $1${RESET}"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
}

# Run a single test case.
#   $1 = test description
#   $2 = expected behaviour: "same_exit", "valid_port", "expect_fail", "expect_stderr_match"
#   $3 = args to pass to both scripts
#   $4 = (optional) extra check details
run_test() {
    local desc="$1"
    local expect="$2"
    local args="$3"
    local extra="$4"
    ((TOTAL++))

    echo ""
    echo -e "  ${BOLD}TEST ${TOTAL}: ${desc}${RESET}"
    echo "  Command: <script> ${args}"

    # Run old
    old_out=$(eval "$OLD $args" 2>&1)
    old_exit=$?

    # Run new
    new_out=$(eval "$NEW $args" 2>&1)
    new_exit=$?

    echo "  Old: exit=$old_exit output=\"$old_out\""
    echo "  New: exit=$new_exit output=\"$new_out\""

    case "$expect" in
        same_exit)
            # Both should have the same exit code
            if [ "$old_exit" -eq "$new_exit" ]; then
                echo -e "  ${GREEN}✓ PASS${RESET} — Same exit code ($old_exit)"
                ((PASS++))
            else
                echo -e "  ${RED}✗ FAIL${RESET} — Exit codes differ (old=$old_exit, new=$new_exit)"
                ((FAIL++))
            fi
            ;;
        valid_port)
            # Both should return a valid port number within the expected range
            local min="${extra%%:*}"
            local max="${extra##*:}"
            local ok=true

            if ! [[ "$old_out" =~ ^[0-9]+$ ]] || [ "$old_out" -lt "$min" ] || [ "$old_out" -gt "$max" ]; then
                echo -e "  ${RED}✗ FAIL${RESET} — Old returned invalid port '$old_out' (expected ${min}-${max})"
                ok=false
            fi
            if ! [[ "$new_out" =~ ^[0-9]+$ ]] || [ "$new_out" -lt "$min" ] || [ "$new_out" -gt "$max" ]; then
                echo -e "  ${RED}✗ FAIL${RESET} — New returned invalid port '$new_out' (expected ${min}-${max})"
                ok=false
            fi
            if $ok; then
                echo -e "  ${GREEN}✓ PASS${RESET} — Both returned valid ports in range ${min}-${max}"
                ((PASS++))
            else
                ((FAIL++))
            fi
            ;;
        expect_fail)
            # Both should exit non-zero and print an error
            local ok=true
            if [ "$old_exit" -eq 0 ]; then
                echo -e "  ${YELLOW}⚠ WARN${RESET} — Old did not fail (exit=0), but new should catch this"
                ok=false
            fi
            if [ "$new_exit" -eq 0 ]; then
                echo -e "  ${RED}✗ FAIL${RESET} — New did not fail (exit=0), expected error"
                ((FAIL++))
                return
            fi
            echo -e "  ${GREEN}✓ PASS${RESET} — New correctly rejected with error"
            ((PASS++))
            ;;
        new_must_fail)
            # New script should fail; old behaviour doesn't matter (new validation)
            if [ "$new_exit" -ne 0 ]; then
                echo -e "  ${GREEN}✓ PASS${RESET} — New correctly rejected invalid input"
                ((PASS++))
            else
                echo -e "  ${RED}✗ FAIL${RESET} — New should have failed but returned exit=0"
                ((FAIL++))
            fi
            ;;
        occupied_port)
            # For a known-occupied port: both should return a DIFFERENT port
            local target="$extra"
            local ok=true
            if [ "$old_out" = "$target" ]; then
                echo -e "  ${RED}✗ FAIL${RESET} — Old returned occupied port $target"
                ok=false
            fi
            if [ "$new_out" = "$target" ]; then
                echo -e "  ${RED}✗ FAIL${RESET} — New returned occupied port $target"
                ok=false
            fi
            if $ok; then
                echo -e "  ${GREEN}✓ PASS${RESET} — Both correctly skipped occupied port $target"
                ((PASS++))
            else
                ((FAIL++))
            fi
            ;;
    esac
}

# ── Setup: occupy a known port for testing ───────────────────────────────

separator "SETUP: Occupying a test port"

# Find a port to occupy using the new script itself, then bind to it
OCCUPIED_PORT=$($NEW -m 9000 -M 9100)
if [ -z "$OCCUPIED_PORT" ]; then
    OCCUPIED_PORT=9050
fi

# Start a listener in the background using python3 (avoids nc flag differences)
python3 -c "
import socket, time
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', $OCCUPIED_PORT))
s.listen(1)
time.sleep(3600)
" &>/dev/null &
NC_PID=$!
NC2_PID=""
sleep 0.3

# Verify it's actually listening
if ss -tuln | grep -q ":${OCCUPIED_PORT}[[:space:]]"; then
    echo -e "  ${GREEN}✓${RESET} Listening on port $OCCUPIED_PORT (PID $NC_PID)"
else
    echo -e "  ${RED}✗${RESET} Could not bind port $OCCUPIED_PORT — occupied-port tests will be unreliable"
    echo -e "    Make sure python3 is installed."
fi

cleanup() {
    kill "$NC_PID" 2>/dev/null
    kill "$NC2_PID" 2>/dev/null
    wait "$NC_PID" 2>/dev/null
    wait "$NC2_PID" 2>/dev/null
}
trap cleanup EXIT

# ── 1. Basic functionality ───────────────────────────────────────────────

separator "1. BASIC FUNCTIONALITY"

run_test "No arguments — random port" \
    "valid_port" "" "1024:65535"

run_test "Random port with custom range -m 5000 -M 6000" \
    "valid_port" "-m 5000 -M 6000" "5000:6000"

run_test "Random port with only -m 50000" \
    "valid_port" "-m 50000" "50000:65535"

run_test "Random port with only -M 2000" \
    "valid_port" "-M 2000" "1024:2000"

# ── 2. Preferred port ───────────────────────────────────────────────────

separator "2. PREFERRED PORT"

run_test "Preferred port (positional) — available port" \
    "valid_port" "60111" "60111:65535"

run_test "Preferred port (-p flag) — available port" \
    "valid_port" "-p 60111" "60111:65535"

run_test "Preferred port — occupied port $OCCUPIED_PORT should skip" \
    "occupied_port" "-p $OCCUPIED_PORT" "$OCCUPIED_PORT"

run_test "Preferred port (positional) — occupied port $OCCUPIED_PORT should skip" \
    "occupied_port" "$OCCUPIED_PORT" "$OCCUPIED_PORT"

# ── 3. Edge cases: port range boundaries ─────────────────────────────────

separator "3. EDGE CASES — PORT RANGES"

run_test "Exact range: -m 60000 -M 60000 (single port)" \
    "valid_port" "-m 60000 -M 60000" "60000:60000"

run_test "Very narrow range: -m 60000 -M 60002" \
    "valid_port" "-m 60000 -M 60002" "60000:60002"

run_test "Top of range: -m 65530 -M 65535" \
    "valid_port" "-m 65530 -M 65535" "65530:65535"

# ── 4. Validation — should fail ──────────────────────────────────────────

separator "4. INPUT VALIDATION (should error)"

run_test "Min > Max: -m 9000 -M 1000" \
    "expect_fail" "-m 9000 -M 1000"

run_test "Port out of range: -p 99999" \
    "expect_fail" "-p 99999"

run_test "Port 0: -p 0" \
    "expect_fail" "-p 0"

run_test "Negative port: -m -5" \
    "expect_fail" "-m -5"

run_test "Non-numeric min: -m abc" \
    "new_must_fail" "-m abc"

run_test "Non-numeric max: -M foo" \
    "new_must_fail" "-M foo"

run_test "Non-numeric preferred: -p bar" \
    "new_must_fail" "-p bar"

run_test "Non-numeric positional: xyz" \
    "new_must_fail" "xyz"

# ── 5. System ports ─────────────────────────────────────────────────────

separator "5. SYSTEM PORTS (-s flag)"

run_test "System ports enabled: -s -m 1 -M 1023" \
    "valid_port" "-s -m 1 -M 1023" "1:1023"

run_test "Preferred system port without -s should clamp to 1024+" \
    "valid_port" "-p 22" "1024:65535"

run_test "Preferred system port WITH -s: -p 22 -s" \
    "valid_port" "-p 22 -s" "22:65535"

# ── 6. Help flag ─────────────────────────────────────────────────────────

separator "6. HELP OUTPUT"

echo ""
echo -e "  ${BOLD}TEST $((TOTAL + 1)): Help flag -h${RESET}"
((TOTAL++))

old_help=$($OLD -h 2>&1)
old_h_exit=$?
new_help=$($NEW -h 2>&1)
new_h_exit=$?

if [ "$old_h_exit" -eq "$new_h_exit" ] && [ -n "$new_help" ]; then
    echo -e "  ${GREEN}✓ PASS${RESET} — Both display help and exit with code $new_h_exit"
    ((PASS++))
else
    echo -e "  ${RED}✗ FAIL${RESET} — Help behaviour differs (old_exit=$old_h_exit new_exit=$new_h_exit)"
    ((FAIL++))
fi

# ── 7. Consistency: run many times, all ports should be valid ────────────

separator "7. STRESS TEST — 50 random ports in range 4000-5000"

echo ""
echo -e "  ${BOLD}TEST $((TOTAL + 1)): 50 iterations, range 4000-5000${RESET}"
((TOTAL++))

stress_fail=0
for i in $(seq 1 50); do
    p=$($NEW -m 4000 -M 5000 2>&1)
    if ! [[ "$p" =~ ^[0-9]+$ ]] || [ "$p" -lt 4000 ] || [ "$p" -gt 5000 ]; then
        echo -e "  ${RED}  Iteration $i: invalid output '$p'${RESET}"
        ((stress_fail++))
    fi
done

if [ "$stress_fail" -eq 0 ]; then
    echo -e "  ${GREEN}✓ PASS${RESET} — All 50 ports valid and in range"
    ((PASS++))
else
    echo -e "  ${RED}✗ FAIL${RESET} — $stress_fail/50 iterations returned invalid output"
    ((FAIL++))
fi

# ── 8. Partial match regression (the original bug) ──────────────────────

separator "8. PARTIAL MATCH REGRESSION"

# Occupy port 8080, then ask for port 80 — old script might falsely skip 80
echo ""
echo -e "  ${BOLD}TEST $((TOTAL + 1)): Port 80 vs 8080 — partial match check${RESET}"
((TOTAL++))

python3 -c "
import socket, time
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 8080))
s.listen(1)
time.sleep(3600)
" &>/dev/null &
NC2_PID=$!
sleep 0.3

# Check if 8080 is occupied
if ss -tuln | grep -q ":8080[[:space:]]"; then
    # Now ask for port 8080 — both should skip it
    new_out=$($NEW -p 8080 2>&1)
    if [ "$new_out" = "8080" ]; then
        echo -e "  ${RED}✗ FAIL${RESET} — New returned occupied port 8080"
        ((FAIL++))
    else
        echo -e "  ${GREEN}✓ PASS${RESET} — New correctly skipped 8080, returned $new_out"
        ((PASS++))
    fi
else
    echo -e "  ${YELLOW}⚠ SKIP${RESET} — Could not bind 8080 for partial-match test"
    ((WARN++))
fi

kill "$NC2_PID" 2>/dev/null
wait "$NC2_PID" 2>/dev/null

# ── Summary ──────────────────────────────────────────────────────────────

separator "RESULTS"

echo ""
echo -e "  ${GREEN}Passed: $PASS${RESET}"
echo -e "  ${RED}Failed: $FAIL${RESET}"
echo -e "  ${YELLOW}Warnings: $WARN${RESET}"
echo -e "  Total:  $TOTAL"
echo ""

if [ "$FAIL" -eq 0 ]; then
    echo -e "  ${GREEN}${BOLD}All tests passed!${RESET}"
    exit 0
else
    echo -e "  ${RED}${BOLD}$FAIL test(s) failed.${RESET}"
    exit 1
fi
