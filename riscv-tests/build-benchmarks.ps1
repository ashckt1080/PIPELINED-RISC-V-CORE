[CmdletBinding()]
param(
    [string[]]$Benchmark = @('median', 'qsort', 'rsort', 'towers', 'multiply')
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$testsRoot = Join-Path $root '.deps\riscv-tests'
$benchRoot = Join-Path $testsRoot 'benchmarks'
$runtime = Join-Path $PSScriptRoot 'bench'
$out = Join-Path $root 'build\riscv-tests\benchmarks'
$vivadoRoot = if ($env:VIVADO_ROOT) { $env:VIVADO_ROOT } else { 'C:\AMDDesignTools\2026.1' }
$toolBin = if ($env:RISCV_TOOLCHAIN_BIN) { $env:RISCV_TOOLCHAIN_BIN } else { Join-Path $vivadoRoot 'gnu\riscv\nt\bin' }
$gcc = Join-Path $toolBin 'riscv64-unknown-elf-gcc.exe'
$objcopy = Join-Path $toolBin 'riscv64-unknown-elf-objcopy.exe'
$objdump = Join-Path $toolBin 'riscv64-unknown-elf-objdump.exe'
$nm = Join-Path $toolBin 'riscv64-unknown-elf-nm.exe'
$python = (Get-Command python -ErrorAction Stop).Source

if (-not (Test-Path $gcc) -or -not (Test-Path $benchRoot)) {
    throw 'Missing toolchain or riscv-tests. Run .\sim\riscv-tests\setup.ps1 first.'
}
New-Item -ItemType Directory -Force $out | Out-Null
$manifest = @()

foreach ($name in $Benchmark) {
    $sourceDir = Join-Path $benchRoot $name
    if (-not (Test-Path $sourceDir)) { throw "Unknown benchmark: $name" }
    $sources = @(Get-ChildItem $sourceDir -Filter '*.c' | ForEach-Object FullName)
    if (-not $sources.Count) { throw "No C sources for benchmark: $name" }
    $elf = Join-Path $out "$name.elf"
    $bin = Join-Path $out "$name.bin"
    $hex = Join-Path $out "$name.hex"
    $dump = Join-Path $out "$name.dump"
    & $gcc -march=rv32im -mabi=ilp32 -mcmodel=medany -mno-relax `
        -O2 -std=gnu99 -ffreestanding -fno-common -fno-builtin -fno-tree-loop-distribute-patterns `
        -DNDEBUG -DPREALLOCATE=1 -nostdlib -nostartfiles '-Wl,--build-id=none' `
        "-I$sourceDir" "-I$(Join-Path $benchRoot 'common')" "-I$(Join-Path $testsRoot 'env')" `
        "-T$(Join-Path $runtime 'link.ld')" (Join-Path $runtime 'crt0.S') `
        (Join-Path $runtime 'runtime.c') @sources -lgcc -o $elf
    if ($LASTEXITCODE -ne 0) { throw "Compile failed: $name" }
    & $objcopy -O binary $elf $bin
    & $python (Join-Path $PSScriptRoot 'bin-to-wordhex.py') $bin $hex
    & $objdump -d $elf | Set-Content -Encoding ascii $dump
    $symbolLine = & $nm -n $elf | Select-String '\btohost$' | Select-Object -First 1
    if (-not $symbolLine) { throw "No tohost symbol in $name" }
    $tohost = (($symbolLine.Line -split '\s+')[0]).ToLowerInvariant()
    $manifest += [pscustomobject]@{ name=$name; hex=$hex; tohost=$tohost }
}

$manifest | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $out 'manifest.json')
Write-Host "Built $($manifest.Count) benchmarks."

