[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$deps = Join-Path $root '.deps'
$tests = Join-Path $deps 'riscv-tests'
$revision = 'fbf2e99730936310d54ed356467d2178d05d3328'
$vivadoRoot = if ($env:VIVADO_ROOT) { $env:VIVADO_ROOT } else { 'C:\AMDDesignTools\2026.1' }
$toolBin = if ($env:RISCV_TOOLCHAIN_BIN) { $env:RISCV_TOOLCHAIN_BIN } else { Join-Path $vivadoRoot 'gnu\riscv\nt\bin' }
$gcc = Join-Path $toolBin 'riscv64-unknown-elf-gcc.exe'

New-Item -ItemType Directory -Force $deps | Out-Null
if (-not (Test-Path (Join-Path $tests '.git'))) {
    & git clone --depth 1 --recurse-submodules --shallow-submodules `
        https://github.com/riscv-software-src/riscv-tests.git $tests
    if ($LASTEXITCODE -ne 0) { throw 'Failed to clone riscv-tests' }
}
& git -C $tests fetch --depth 1 origin $revision
if ($LASTEXITCODE -ne 0) { throw 'Failed to fetch pinned riscv-tests revision' }
& git -C $tests checkout --detach $revision
if ($LASTEXITCODE -ne 0) { throw 'Failed to checkout pinned riscv-tests revision' }
& git -C $tests submodule update --init --recursive --depth 1
if ($LASTEXITCODE -ne 0) { throw 'Failed to initialize riscv-tests environment' }
if (-not (Test-Path $gcc)) {
    throw "Vivado's bundled RISC-V compiler was not found at $gcc. Set RISCV_TOOLCHAIN_BIN."
}

Write-Host "riscv-tests: $(& git -C $tests rev-parse HEAD)"
& $gcc --version | Select-Object -First 1

