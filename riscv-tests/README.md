# RV32UI/RV32UM simulation harness

This is a deliberately small bare-metal environment for the project's RV32IM
core. It uses the official `riscv-tests` assembly sources, a pinned Windows GNU
toolchain, and the already-installed Vivado simulator.

## Quick start

```powershell
.\sim\riscv-tests\setup.ps1
.\sim\riscv-tests\build-tests.ps1 -Suite all
.\sim\riscv-tests\run-tests.ps1 -Suite all
```

Useful focused runs:

```powershell
.\sim\riscv-tests\run-tests.ps1 -Suite ui -Name 'b*'
.\sim\riscv-tests\run-tests.ps1 -Suite um -Name div
.\sim\riscv-tests\run-tests.ps1 -Suite ui -BranchPredictor off
```

The harness replaces the stock privileged environment because this core has no
CSR/trap/privilege implementation. Pass/fail is a normal store to `tohost`.
`rv32ui/ma_data` is skipped because the core explicitly reports misalignment;
`rv32ui/fence_i` is skipped because `Zifencei` is not implemented. These are
reported as skips, not hidden.

Each PASS line includes cycles, committed instructions, dynamic branches, taken
branches, predicted-taken branches, and mispredictions. CSV summaries are left
under `build/riscv-tests/`.

## Branch-predictor benchmarks

The benchmark runtime is also CSR/trap-free. It builds the integer kernels and
runs every image twice against identical memory timing:

```powershell
.\sim\riscv-tests\build-benchmarks.ps1
.\sim\riscv-tests\run-benchmarks.ps1
```

The summary reports cycle savings and misprediction changes for BP off versus
on. Raw measurements are written to
`build/riscv-tests/benchmarks/bp-comparison.csv`.

