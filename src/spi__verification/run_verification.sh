#!/usr/bin/env bash
set -euo pipefail

# the script is inside src/spi_memory_verification, so go up two
# directories to find the repo root even if we're running it elsewhere.
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$repo_root"

for tool in iverilog vvp; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        printf 'Missing %s. Install Icarus Verilog first.\n' "$tool" >&2
        exit 1
    fi
done

# default to a fresh temporary folder so we don't accidentally overwrite
# an earlier waveform. a different output directory can be passed in.
if [[ $# -gt 1 ]]; then
    printf 'Usage: %s [output_directory]\n' "$0" >&2
    exit 2
fi
if [[ $# -eq 1 ]]; then
    mkdir -p -- "$1"
    output_dir="$(cd -- "$1" && pwd)"
else
    output_dir="$(mktemp -d "${TMPDIR:-/tmp}/ieee-verification.XXXXXX")"
fi

printf 'Verification output: %s\n' "$output_dir"

run_test() {
    local top="$1"
    local pass_marker="$2"
    shift 2

    printf '\n--- %s ---\n' "$top"

    # compile just the files needed by this tb. don't include the
    # entire src tree since it has other modules and testbench code.
    iverilog -g2012 -s "$top" -o "$output_dir/$top.vvp" "$@" \
        2>&1 | tee "$output_dir/$top.compile.log"

    # run from the output folder so the vcd files don't end up tracked
    # in git. pipefail makes a fatal assertion fail the script too.
    (cd "$output_dir" && vvp "$top.vvp") \
        2>&1 | tee "$output_dir/$top.log"

    # check the final pass message as well as the exit status in case
    # a test stops early without actually reaching its last check.
    if ! grep -Fq -- "$pass_marker" "$output_dir/$top.log"; then
        printf 'FAIL: %s did not reach the final PASS message.\n' "$top" >&2
        exit 1
    fi
}

tb_dir="src/spi_memory_verification"

spi_sources=(
    src/spi_slave/spi_synchronizer.sv
    src/spi_slave/spi_shift.sv
    src/spi_slave/spi_slave.sv
)

memory_sources=(
    src/cpu/cpuPkg.sv
    src/cpu/regFile.sv
    src/cpu/memFile.sv
)

run_test tb_spi_slave \
    "PASS: all standalone SPI protocol checks completed" \
    "${spi_sources[@]}" "$tb_dir/tb_spi_slave.sv"

run_test tb_memory_files \
    "PASS: all standalone memory/register checks" \
    "${memory_sources[@]}" "$tb_dir/tb_memory_files.sv"

run_test tb_spi_memory_integration \
    "PASS: all SPI/memory integration harness checks completed" \
    "${memory_sources[@]}" src/cpu/mode_ctrl.sv \
    "${spi_sources[@]}" "$tb_dir/tb_spi_memory_integration.sv"

printf '\nPASS: all 3 SPI/memory verification testbenches completed.\n'
printf 'Logs and waveforms: %s\n' "$output_dir"
