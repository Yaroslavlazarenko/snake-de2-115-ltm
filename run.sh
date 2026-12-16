#!/usr/bin/env bash
set -e

QUARTUS_DIR="${QUARTUS_DIR:-$HOME/intelFPGA_lite/18.1}"
NIOS_SHELL="$QUARTUS_DIR/nios2eds/nios2_command_shell.sh"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

# Re-launch inside Nios II Command Shell if needed
if [ -z "${SOPC_KIT_NIOS2:-}" ] && [ -z "${IN_NIOS_RUN_SCRIPT:-}" ]; then
    export IN_NIOS_RUN_SCRIPT=1
    exec "$NIOS_SHELL" "$REPO_DIR/$(basename "$0")" "$@"
fi

cd "$REPO_DIR"

# Auto-detect local USB-Blaster cable
CABLE="$(jtagconfig | sed -n 's/^[0-9]\+) \(USB-Blaster.*\)/\1/p' | head -n1)"
if [ -z "$CABLE" ]; then
    echo "Error: USB-Blaster not found. Check board power and USB cable."
    exit 1
fi
echo "Using cable: $CABLE"

# Optional -b / --build recompiles C code if software/app exists
if [ "${1:-}" = "-b" ] || [ "${1:-}" = "--build" ]; then
    if [ ! -f "$REPO_DIR/software/app/Makefile" ]; then
        echo "software/app/Makefile not found — run ./build_all.sh first."
        exit 1
    fi
    echo "Building Nios II C application..."
    make -C "$REPO_DIR/software/app" all
fi

# Prefer freshly compiled binaries, otherwise fall back to prebuilt/
SOF_FILE="$REPO_DIR/output_files/SnakeTop.sof"
[ -f "$SOF_FILE" ] || SOF_FILE="$REPO_DIR/prebuilt/SnakeTop.sof"

ELF_FILE="$REPO_DIR/software/app/SnakeApp.elf"
[ -f "$ELF_FILE" ] || ELF_FILE="$REPO_DIR/prebuilt/SnakeApp.elf"

echo "Programming FPGA: $SOF_FILE"
quartus_pgm -c "$CABLE" -m jtag -o "p;$SOF_FILE"

echo "Downloading Nios II ELF: $ELF_FILE"
nios2-download -c "$CABLE" -r -g "$ELF_FILE"
exec nios2-terminal -c "$CABLE"
