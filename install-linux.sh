#!/bin/sh
# Installs (or uninstalls) Elseware Linux Host cleanly under ~/.local/bin/elseware-linux-host
# with an auto-restarting `systemd --user` service (zero sudo required, enabling unattended
# Ed25519-signed remote updates from the Elseware iOS/iPadOS/Mac app).
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/jamesalmeida/elseware-releases/main/install-linux.sh | sh
#   sh scripts/install-linux.sh --from-local hosts/rust/target/release/elseware-linux-host
#   sh scripts/install-linux.sh --uninstall

set -eu

RELEASES_REPO="${ELSEWARE_RELEASES_REPO:-jamesalmeida/elseware-releases}"
APPCAST_URL="https://raw.githubusercontent.com/${RELEASES_REPO}/main/linux-appcast.json"
APPCAST_FALLBACK_URL="https://api.github.com/repos/${RELEASES_REPO}/contents/linux-appcast.json"

BIN_DIR="${HOME}/.local/bin"
BIN_PATH="${BIN_DIR}/elseware-linux-host"
UNIT_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/systemd/user"
UNIT_NAME="elseware-linux-host.service"
UNIT_PATH="${UNIT_DIR}/${UNIT_NAME}"

UNINSTALL=0
NO_SERVICE=0
NO_VIRTUAL_DISPLAY=0
FROM_LOCAL=""

while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall)
            UNINSTALL=1
            shift
            ;;
        --no-service)
            NO_SERVICE=1
            shift
            ;;
        --no-virtual-display)
            NO_VIRTUAL_DISPLAY=1
            shift
            ;;
        --from-local)
            shift
            FROM_LOCAL="${1:-}"
            if [ -z "$FROM_LOCAL" ]; then
                echo "error: --from-local requires a path to elseware-linux-host" >&2
                exit 1
            fi
            shift
            ;;
        -h|--help)
            cat <<'EOF'
Elseware Linux Host Installer

Usage:
  install-linux.sh [OPTIONS]

Options:
  --from-local <BIN>    Install from a local elseware-linux-host binary instead of downloading
  --no-service          Install the binary only (skip systemd --user service setup)
  --no-virtual-display  Do not pass --virtual-display in the systemd unit on Hyprland
  --uninstall           Stop service and remove Elseware binary/unit (preserves paired devices)
  -h, --help            Show this help
EOF
            exit 0
            ;;
        *)
            echo "error: unknown option: $1" >&2
            exit 1
            ;;
    esac
done

have_cmd() {
    command -v "$1" >/dev/null 2>&1
}

if [ "$UNINSTALL" -eq 1 ]; then
    echo "Stopping and removing Elseware Linux Host..."
    if have_cmd systemctl; then
        systemctl --user disable --now "$UNIT_NAME" 2>/dev/null || true
    fi
    rm -f "$UNIT_PATH" "$BIN_PATH"
    if have_cmd systemctl; then
        systemctl --user daemon-reload 2>/dev/null || true
    fi
    echo "Uninstalled Elseware Linux Host."
    echo "(Your paired devices and identity in ${XDG_DATA_HOME:-${HOME}/.local/share}/elseware were preserved.)"
    exit 0
fi

TMP_DIR=""
cleanup() {
    if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
        rm -rf "$TMP_DIR"
    fi
}
trap cleanup EXIT INT TERM

mkdir -p "$BIN_DIR"

if [ -n "$FROM_LOCAL" ]; then
    if [ ! -f "$FROM_LOCAL" ]; then
        echo "error: local binary not found: $FROM_LOCAL" >&2
        exit 1
    fi
    echo "Installing Elseware Linux Host from local binary: $FROM_LOCAL"
    SRC_BIN="$FROM_LOCAL"
else
    for dep in curl tar sha256sum; do
        if ! have_cmd "$dep"; then
            echo "error: required tool '$dep' is not installed" >&2
            exit 1
        fi
    done

    ARCH="$(uname -m)"
    case "$ARCH" in
        x86_64|amd64) ARCH="x86_64" ;;
        aarch64|arm64) ARCH="aarch64" ;;
        *)
            echo "error: unsupported architecture '$ARCH' (supported: x86_64, aarch64)" >&2
            exit 1
            ;;
    esac

    TMP_DIR="$(mktemp -d)"
    APPCAST_FILE="${TMP_DIR}/linux-appcast.json"

    echo "Checking latest Elseware Linux release (${ARCH})..."
    if ! curl -fsSL --proto '=https' --tlsv1.2 "$APPCAST_URL" -o "$APPCAST_FILE" 2>/dev/null; then
        curl -fsSL --proto '=https' --tlsv1.2 \
            -H "Accept: application/vnd.github.raw+json" \
            "$APPCAST_FALLBACK_URL" -o "$APPCAST_FILE"
    fi

    # Parse URL, SHA-256, version, and build without requiring jq (python3 or awk fallback).
    if have_cmd python3; then
        eval "$(python3 - "$APPCAST_FILE" "$ARCH" <<'PY'
import json, shlex, sys
data = json.load(open(sys.argv[1], encoding="utf-8-sig"))
arch = sys.argv[2]
art = data.get("arches", {}).get(arch)
if art is None and arch == "x86_64":
    art = data
if not art or not art.get("url") or not art.get("sha256"):
    sys.exit(f"No Linux release artifact published for architecture '{arch}'.")
print("DL_URL=" + shlex.quote(art["url"]))
print("DL_SHA=" + shlex.quote(art["sha256"]))
print("DL_VER=" + shlex.quote(str(data.get("version", ""))))
print("DL_BUILD=" + shlex.quote(str(data.get("build", ""))))
PY
)"
    else
        echo "error: python3 is required to parse linux-appcast.json" >&2
        exit 1
    fi

    case "$DL_URL" in
        https://github.com/jamesalmeida/elseware-releases/releases/download/*|https://objects.githubusercontent.com/*)
            ;;
        *)
            echo "error: refusing untrusted download URL: $DL_URL" >&2
            exit 1
            ;;
    esac

    TAR_FILE="${TMP_DIR}/elseware-linux.tar.gz"
    echo "Downloading Elseware Linux Host ${DL_VER} (${DL_BUILD})..."
    curl -fsSL --proto '=https' --tlsv1.2 "$DL_URL" -o "$TAR_FILE"

    ACTUAL_SHA="$(sha256sum "$TAR_FILE" | awk '{print $1}')"
    if [ "$ACTUAL_SHA" != "$DL_SHA" ]; then
        echo "error: SHA-256 mismatch (expected $DL_SHA, got $ACTUAL_SHA)" >&2
        exit 1
    fi

    EXTRACT_DIR="${TMP_DIR}/extract"
    mkdir -p "$EXTRACT_DIR"
    tar -xzf "$TAR_FILE" -C "$EXTRACT_DIR"

    if [ -f "${EXTRACT_DIR}/elseware-linux-host" ]; then
        SRC_BIN="${EXTRACT_DIR}/elseware-linux-host"
    else
        SRC_BIN="$(find "$EXTRACT_DIR" -maxdepth 2 -type f -name 'elseware-linux-host' | head -n 1)"
    fi
    if [ -z "${SRC_BIN:-}" ] || [ ! -f "$SRC_BIN" ]; then
        echo "error: elseware-linux-host binary not found in archive" >&2
        exit 1
    fi
fi

# Atomic install into ~/.local/bin/elseware-linux-host so active sessions are never corrupted.
STAGED_BIN="${BIN_DIR}/.elseware-linux-host.new.$$"
cp "$SRC_BIN" "$STAGED_BIN"
chmod 0755 "$STAGED_BIN"
mv -f "$STAGED_BIN" "$BIN_PATH"

echo "Installed binary: $BIN_PATH ($("$BIN_PATH" --version 2>/dev/null || echo 'ok'))"

if [ "$NO_SERVICE" -eq 0 ] && have_cmd systemctl; then
    mkdir -p "$UNIT_DIR"
    EXTRA_ARGS=""
    if [ "$NO_VIRTUAL_DISPLAY" -eq 0 ] && { [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] || have_cmd hyprctl; }; then
        EXTRA_ARGS=" --virtual-display"
    fi

    cat > "$UNIT_PATH" <<EOF
[Unit]
Description=Elseware Linux Host
After=graphical-session.target pipewire.service
PartOf=graphical-session.target

[Service]
ExecStart=${BIN_PATH}${EXTRA_ARGS}
Restart=always
RestartSec=1

[Install]
WantedBy=graphical-session.target
EOF

    if systemctl --user daemon-reload 2>/dev/null; then
        systemctl --user enable "$UNIT_NAME" >/dev/null 2>&1 || true
        systemctl --user restart "$UNIT_NAME"
        echo "Enabled and started systemd user service: $UNIT_NAME"
    else
        echo "Wrote systemd user unit to $UNIT_PATH (start it inside your graphical session with: systemctl --user enable --now $UNIT_NAME)"
    fi
fi

echo ""
echo "Elseware Linux Host is ready!"
echo "  Binary:         $BIN_PATH"
if [ "$NO_SERVICE" -eq 0 ]; then
    echo "  Service status: systemctl --user status $UNIT_NAME"
    echo "  Service logs:   journalctl --user -u $UNIT_NAME -f"
fi
echo "  Check updates:  elseware-linux-host --check-updates"
echo "  Remote updates: enabled by default from the Elseware iOS/iPadOS/Mac app"
case ":${PATH}:" in
    *":${BIN_DIR}:"*) ;;
    *)
        echo ""
        echo "Note: add ${BIN_DIR} to your PATH to run 'elseware-linux-host' directly."
        ;;
esac
