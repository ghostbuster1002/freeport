#!/bin/bash

# freeport - Find a random available unused port
# Usage: freeport [-m min] [-M max] [-p port] [-s] [-h]

# Default values (avoiding privileged/system ports 0-1023)
MIN_PORT=1024
MAX_PORT=65535
PREFERRED_PORT=""
INCLUDE_SYSTEM=false
MAX_ATTEMPTS=100
MIN_PORT_EXPLICITLY_SET=false

usage() {
    cat << EOF
Usage: $(basename "$0") [PORT] [OPTIONS]

Find a random unused port on the system.

Arguments:
    PORT       Preferred port (shorthand for -p PORT)

Options:
    -m PORT    Minimum port number (default: 1024)
    -M PORT    Maximum port number (default: 65535)
    -p PORT    Preferred port - returns this port if available,
               otherwise finds the next available port upward
    -s         Include system/privileged ports (1-1023)
               When used, sets minimum to 1 unless -m is also specified
    -h         Show this help message

Notes:
    - Ports registered in /etc/services are always avoided
    - System ports (1-1023) require -s flag, even with -p

Examples:
    $(basename "$0")              # Random port between 1024-65535
    $(basename "$0") 8080         # Try 8080, next available if taken
    $(basename "$0") -p 8080      # Same as above
    $(basename "$0") -m 8000      # Random port between 8000-65535
    $(basename "$0") -m 3000 -M 4000   # Random port between 3000-4000
    $(basename "$0") 22 -s        # Try port 22 (requires -s for system ports)

EOF
    exit 0
}

# Validate that a value is a positive integer
is_positive_integer() {
    [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -gt 0 ]
}

# Parse command line arguments
while getopts "m:M:p:sh" opt; do
    case $opt in
        m)
            if ! is_positive_integer "$OPTARG"; then
                echo "Error: -m requires a positive integer, got '$OPTARG'" >&2
                exit 1
            fi
            MIN_PORT="$OPTARG"
            MIN_PORT_EXPLICITLY_SET=true
            ;;
        M)
            if ! is_positive_integer "$OPTARG"; then
                echo "Error: -M requires a positive integer, got '$OPTARG'" >&2
                exit 1
            fi
            MAX_PORT="$OPTARG"
            ;;
        p)
            if ! is_positive_integer "$OPTARG"; then
                echo "Error: -p requires a positive integer, got '$OPTARG'" >&2
                exit 1
            fi
            PREFERRED_PORT="$OPTARG"
            ;;
        s)
            INCLUDE_SYSTEM=true
            ;;
        h)
            usage
            ;;
        *)
            usage
            ;;
    esac
done

# Shift past the parsed options
shift $((OPTIND - 1))

# If a positional argument is provided, treat it as preferred port
if [ -n "$1" ]; then
    if ! is_positive_integer "$1"; then
        echo "Error: PORT argument must be a positive integer, got '$1'" >&2
        exit 1
    fi
    # -p flag takes precedence if both are provided
    if [ -z "$PREFERRED_PORT" ]; then
        PREFERRED_PORT="$1"
    fi
fi

# If system ports included and min wasn't explicitly set, start from 1
if $INCLUDE_SYSTEM && ! $MIN_PORT_EXPLICITLY_SET; then
    MIN_PORT=1
fi

# Validate port range
if [ "$MIN_PORT" -lt 1 ] || [ "$MIN_PORT" -gt 65535 ]; then
    echo "Error: Minimum port must be between 1 and 65535" >&2
    exit 1
fi

if [ "$MAX_PORT" -lt 1 ] || [ "$MAX_PORT" -gt 65535 ]; then
    echo "Error: Maximum port must be between 1 and 65535" >&2
    exit 1
fi

if [ "$MIN_PORT" -gt "$MAX_PORT" ]; then
    echo "Error: Minimum port cannot be greater than maximum port" >&2
    exit 1
fi

# Validate preferred port if provided
if [ -n "$PREFERRED_PORT" ]; then
    if [ "$PREFERRED_PORT" -lt 1 ] || [ "$PREFERRED_PORT" -gt 65535 ]; then
        echo "Error: Preferred port must be between 1 and 65535" >&2
        exit 1
    fi
    if [ "$PREFERRED_PORT" -gt "$MAX_PORT" ]; then
        echo "Error: Preferred port cannot be greater than maximum port" >&2
        exit 1
    fi
    # Enforce MIN_PORT boundary on preferred port
    if [ "$PREFERRED_PORT" -lt "$MIN_PORT" ]; then
        PREFERRED_PORT="$MIN_PORT"
    fi
fi

# Check if port is currently in use (active listeners)
is_port_active() {
    local port=$1

    # Try ss first (modern tool), fall back to netstat, then nc
    if command -v ss &> /dev/null; then
        # Match :PORT followed by whitespace to avoid partial matches
        # (e.g., :80 must not match :8080)
        # Grep the full line rather than extracting a column with awk,
        # since the column position varies (Netid present with -tu, absent with -t alone)
        ss -tuln | grep -qE "[:.]${port}[[:space:]]"
    elif command -v netstat &> /dev/null; then
        netstat -tuln | grep -qE "[:.]${port}[[:space:]]"
    elif command -v nc &> /dev/null; then
        # Fallback: use nc to probe the port without sending data.
        # -z scans without sending data; this is safer than /dev/tcp
        # which actively connects and may trigger service side effects.
        nc -z localhost "$port" 2>/dev/null
    else
        # Last resort: try bash /dev/tcp (bashism, not portable)
        # Note: this actively connects and may have side effects
        (echo >/dev/tcp/localhost/"$port") 2>/dev/null
    fi
}

# Check if port is a registered service in /etc/services
is_port_registered() {
    local port=$1

    if command -v getent &> /dev/null; then
        getent services | grep -qE "[[:space:]]${port}/(tcp|udp)"
    elif [ -f /etc/services ]; then
        grep -qE "[[:space:]]${port}/(tcp|udp)" /etc/services
    else
        # Can't check, assume not registered
        return 1
    fi
}

# Combined check: is the port unavailable?
is_port_unavailable() {
    local port=$1

    # Check if actively in use
    if is_port_active "$port"; then
        return 0  # Unavailable
    fi

    # Check registered services (always avoided)
    if is_port_registered "$port"; then
        return 0  # Unavailable
    fi

    return 1  # Available
}

# Generate a random port in range
# Uses multiple sources for cross-platform compatibility
random_port() {
    local range=$((MAX_PORT - MIN_PORT + 1))
    local rand

    if command -v shuf &> /dev/null; then
        # shuf is available on most modern Linux systems (coreutils)
        rand=$(shuf -i "${MIN_PORT}-${MAX_PORT}" -n 1)
        echo "$rand"
    elif [ -r /dev/urandom ]; then
        # Read 4 bytes from urandom; use awk for portable decimal conversion
        rand=$(od -An -tu4 -N4 /dev/urandom | awk '{print $1}')
        echo $((MIN_PORT + rand % range))
    else
        # Fallback to $RANDOM (limited to 0-32767, so combine two calls)
        rand=$(( (RANDOM << 15 | RANDOM) & 0x7FFFFFFF ))
        echo $((MIN_PORT + rand % range))
    fi
}

# Find next available port starting from a given port
find_next_available() {
    local start_port=$1
    local port

    for ((port = start_port; port <= MAX_PORT; port++)); do
        if ! is_port_unavailable "$port"; then
            echo "$port"
            return 0
        fi
    done

    echo "Error: No free port found between ${start_port} and ${MAX_PORT}" >&2
    return 1
}

# Find a random free port
find_random_free_port() {
    local attempts=0
    local port

    while [ $attempts -lt $MAX_ATTEMPTS ]; do
        port=$(random_port)

        if ! is_port_unavailable "$port"; then
            echo "$port"
            return 0
        fi

        ((attempts++))
    done

    echo "Error: No free port found after ${MAX_ATTEMPTS} attempts in range ${MIN_PORT}-${MAX_PORT}" >&2
    return 1
}

# Main logic
if [ -n "$PREFERRED_PORT" ]; then
    # Preferred port mode: try preferred, then search upward
    find_next_available "$PREFERRED_PORT"
else
    # Random mode
    find_random_free_port
fi
