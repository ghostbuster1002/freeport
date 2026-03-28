# freeport

A single-file Bash utility that finds an available TCP/UDP port on your system. It can pick a random free port, try a preferred port and fall back to the next one up, and constrain the search to any range you want.

## Why

Spinning up dev servers, containers, or test harnesses often means hardcoding a port and hoping it's free. `freeport` removes the guesswork — pipe it into whatever needs a port and move on.

```bash
# start a dev server on whatever's available
python3 -m http.server $(freeport)

# grab a port in the 3000s for your node app
PORT=$(freeport -m 3000 -M 3999) node server.js

# prefer 8080, but settle for the next open port if it's taken
docker run -p $(freeport 8080):80 nginx
```

## Install

```bash
curl -o /usr/local/bin/freeport \
  https://raw.githubusercontent.com/<your-username>/freeport/main/freeport
chmod +x /usr/local/bin/freeport
```

Or just clone and symlink:

```bash
git clone https://github.com/<your-username>/freeport.git
ln -s "$(pwd)/freeport/freeport" /usr/local/bin/freeport
```

## Usage

```
freeport [PORT] [OPTIONS]
```

### Options

| Flag | Description | Default |
|------|-------------|---------|
| `PORT` | Preferred port (positional shorthand for `-p`) | — |
| `-p PORT` | Preferred port — returns it if free, otherwise scans upward | — |
| `-m PORT` | Minimum port number | `1024` |
| `-M PORT` | Maximum port number | `65535` |
| `-s` | Allow system/privileged ports (1–1023) | off |
| `-h` | Show help | — |

### Examples

```bash
freeport                       # random port between 1024–65535
freeport 8080                  # try 8080, next available if taken
freeport -p 8080               # same as above
freeport -m 8000               # random port between 8000–65535
freeport -m 3000 -M 4000      # random port between 3000–4000
freeport 22 -s                 # try port 22 (requires -s for system ports)
```

## How it works

**Random mode** (no preferred port): generates random port numbers within the given range and checks each one, up to 100 attempts.

**Preferred mode** (`-p` or positional arg): checks the requested port first; if it's taken, scans sequentially upward until it finds an open one.

A port is considered unavailable if it is either actively listening (checked via `ss`, `netstat`, `nc`, or `/dev/tcp` in that order) or registered as a well-known service in `/etc/services`.

## Requirements

- **Bash 4+**
- **Linux** — tested on Ubuntu/Debian; should work on any distro with `ss` or `netstat`
- One of: `ss` (default on most modern distros), `netstat`, `nc`, or Bash `/dev/tcp` support

## Testing

A test suite is included that exercises both the script and compares behavior against a reference implementation:

```bash
bash test_freeport.sh
```

The tests cover normal operation, edge cases, input validation, system ports, occupied-port detection, partial-match regression, and a 50-iteration stress test. Requires `python3` (used to reliably occupy test ports).

## License

MIT
