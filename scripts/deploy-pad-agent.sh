#!/usr/bin/env bash
# Deploy the prebuilt aarch64 pad agent + receiver (print mode) to a R36S over SSH.
# Usage:
#   R36S_HOST=192.168.10.15 R36S_USER=root R36S_SSH_KEY=~/.ssh/id_r36s \
#     scripts/deploy-pad-agent.sh dist/r36s-pad-agent dist/r36s-pad-recv
# Pass --install-unit to also install (not enable) the systemd unit.
set -euo pipefail

HOST=${R36S_HOST:-192.168.10.15}
USER=${R36S_USER:-root}
KEY=${R36S_SSH_KEY:-}
SSH_OPTS=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new)
if [ -n "$KEY" ]; then SSH_OPTS+=(-i "$KEY"); fi
SSH=(ssh "${SSH_OPTS[@]}" "$USER@$HOST")
SCP=(scp "${SSH_OPTS[@]}")

AGENT=${1:-dist/r36s-pad-agent}
RECV=${2:-dist/r36s-pad-recv}
HERE=$(cd "$(dirname "$0")/.." && pwd)

[ -f "$AGENT" ] || { echo "missing agent binary: $AGENT" >&2; exit 1; }
"${SSH[@]}" "mkdir -p /storage/.local/bin"
"${SCP[@]}" "$AGENT" "$USER@$HOST:/storage/.local/bin/r36s-pad-agent"
"${SSH[@]}" "chmod +x /storage/.local/bin/r36s-pad-agent"
if [ -f "$RECV" ]; then
    "${SCP[@]}" "$RECV" "$USER@$HOST:/storage/.local/bin/r36s-pad-recv"
    "${SSH[@]}" "chmod +x /storage/.local/bin/r36s-pad-recv"
fi
if [ "${3:-}" = "--install-unit" ]; then
    "${SSH[@]}" "mkdir -p /storage/.config/system.d"
    "${SCP[@]}" "$HERE/packaging/systemd/r36s-pad-agent.service" \
        "$USER@$HOST:/storage/.config/system.d/r36s-pad-agent.service"
    "${SSH[@]}" "ln -sf ../r36s-pad-agent.service /storage/.config/system.d/multi-user.target.wants/r36s-pad-agent.service 2>/dev/null || true; systemctl daemon-reload"
    echo "unit installed (NOT enabled); start with: systemctl start r36s-pad-agent"
fi
"${SSH[@]}" "/storage/.local/bin/r36s-pad-agent --version"
echo "deployed to $USER@$HOST:/storage/.local/bin/"
