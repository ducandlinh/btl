#!/bin/sh
# Build and start the crocquic QUIC relay with Docker Compose.
# Creates .env with a random relay password on first run; keeps it afterwards.
# Does not change host or cloud firewall rules.
set -eu
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project_dir=$(dirname "$script_dir")
cd "$project_dir"

if docker compose version >/dev/null 2>&1; then
    compose="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
    compose="docker-compose"
else
    echo 'Docker Compose is required (docker compose or docker-compose).' >&2
    exit 1
fi

env_file="$project_dir/.env"
if [ ! -f "$env_file" ]; then
    admission_password=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
    [ "${#admission_password}" -eq 48 ] || { echo 'Failed to generate relay password.' >&2; exit 1; }
    (umask 077; printf 'CROC_PORT=%s\nCROC_PASS=%s\n' "${CROC_PORT:-9009}" "$admission_password" > "$env_file")
    echo "Created $env_file with a random relay password."
fi
chmod 600 "$env_file"
if grep -q '^CROC_PASS=\(CHANGE_ME\)\?$' "$env_file"; then
    echo "Set a real CROC_PASS in $env_file first." >&2
    exit 1
fi

if [ "${1:-}" = --dry-run ]; then
    printf 'Project: %s\nEnv: %s\nCompose: %s\n' "$project_dir" "$env_file" "$compose"
    exit 0
fi

$compose up -d --build
port=$(sed -n 's/^CROC_PORT=//p' "$env_file")
port=${port:-9009}
printf '\nQUIC relay container started on UDP %s.\n' "$port"
printf 'Relay password: grep CROC_PASS %s\n' "$env_file"
printf 'Status: %s ps   Logs: %s logs -f relay\n' "$compose" "$compose"
printf 'Open UDP %s in the host and cloud firewall, then test from another network:\n' "$port"
printf '  crocquic --relay YOUR_PUBLIC_IP:%s probe\n' "$port"
