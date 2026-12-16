#!/usr/bin/env bash
set -e

QUARTUS_DIR="${QUARTUS_DIR:-$HOME/intelFPGA_lite/18.1}"
NIOS_SHELL="$QUARTUS_DIR/nios2eds/nios2_command_shell.sh"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ -z "${SOPC_KIT_NIOS2:-}" ] && [ -z "${IN_NIOS_BUILD_SCRIPT:-}" ]; then
    export IN_NIOS_BUILD_SCRIPT=1
    exec "$NIOS_SHELL" "$REPO_DIR/$(basename "$0")" "$@"
fi

cd "$REPO_DIR"

echo "[1/4] Generating Qsys system (nios_snake)..."
qsys-script --script=qsys/create_snake_nios.tcl
qsys-generate nios_snake.qsys --synthesis=VHDL

echo "[2/4] Compiling FPGA project in Quartus Prime..."
quartus_sh --flow compile SnakeTop

echo "[3/4] Generating Nios II BSP..."
mkdir -p software/bsp software/app
nios2-bsp hal software/bsp nios_snake.sopcinfo \
    --set hal.enable_reduced_device_drivers true \
    --set hal.enable_small_c_library true

echo "[4/4] Building SnakeApp.elf..."
nios2-app-generate-makefile \
    --bsp-dir software/bsp \
    --app-dir software/app \
    --src-files sw/main.c \
    --elf-name SnakeApp.elf
make -C software/app all

echo "Build complete:"
ls -lh output_files/SnakeTop.sof software/app/SnakeApp.elf
