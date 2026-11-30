[CmdletBinding()]
param(
    [ValidateSet('ui', 'um', 'all')]
    [string]$Suite = 'all'
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$testsRoot = Join-Path $root '.deps\riscv-tests'
$vivadoRoot = if ($env:VIVADO_ROOT) { $env:VIVADO_ROOT } else { 'C:\AMDDesignTools\2026.1' }
$toolBin = if ($env:RISCV_TOOLCHAIN_BIN) { $env:RISCV_TOOLCHAIN_BIN } else { Join-Path $vivadoRoot 'gnu\riscv\nt\bin' }
$out = Join-Path $root 'build\riscv-tests'
$envDir = Join-Path $PSScriptRoot 'env'
$macros = Join-Path $testsRoot 'isa\macros\scalar'
$python = (Get-Command python -ErrorAction Stop).Source
$gcc = Join-Path $toolBin 'riscv64-unknown-elf-gcc.exe'
$objcopy = Join-Path $toolBin 'riscv64-unknown-elf-objcopy.exe'
$nm = Join-Path $toolBin 'riscv64-unknown-elf-nm.exe'
$objdump = Join-Path $toolBin 'riscv64-unknown-elf-objdump.exe'

foreach ($required in @($gcc, $objcopy, $nm, (Join-Path $testsRoot 'isa'))) {
    if (-not (Test-Path $required)) { throw "Missing $required. Run .\sim\riscv-tests\setup.ps1 first." }
}

$suites = if ($Suite -eq 'all') { @('ui', 'um') } else { @($Suite) }
$skip = @{
    'ui/ma_data' = 'core reports misaligned accesses; test requires them to execute'
    'ui/fence_i' = 'core does not implement Zifencei'
}
New-Item -ItemType Directory -Force $out | Out-Null
$manifest = @()

foreach ($kind in $suites) {
    $isaDir = Join-Path $testsRoot "isa\rv32$kind"
    $suiteOut = Join-Path $out $kind
    New-Item -ItemType Directory -Force $suiteOut | Out-Null
    foreach ($source in Get-ChildItem $isaDir -Filter '*.S' | Sort-Object Name) {
        $name = $source.BaseName
        $key = "$kind/$name"
        if ($skip.ContainsKey($key)) {
            $manifest += [pscustomobject]@{ suite=$kind; name=$name; status='skip'; reason=$skip[$key]; hex=''; tohost='' }
            continue
        }
        $elf = Join-Path $suiteOut "$name.elf"
        $bin = Join-Path $suiteOut "$name.bin"
        $hex = Join-Path $suiteOut "$name.hex"
        $dump = Join-Path $suiteOut "$name.dump"
        & $gcc -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles '-Wl,--build-id=none' `
            -mno-relax -march=rv32im -mabi=ilp32 `
            "-I$envDir" "-I$macros" "-T$(Join-Path $envDir 'link.ld')" `
            $source.FullName -o $elf
        if ($LASTEXITCODE -ne 0) { throw "Compile failed: $key" }
        & $objcopy -O binary $elf $bin
        if ($LASTEXITCODE -ne 0) { throw "objcopy failed: $key" }
        & $python (Join-Path $PSScriptRoot 'bin-to-wordhex.py') $bin $hex
        if ($LASTEXITCODE -ne 0) { throw "hex conversion failed: $key" }
        & $objdump -d $elf | Set-Content -Encoding ascii $dump
        $symbolLine = & $nm -n $elf | Select-String '\btohost$' | Select-Object -First 1
        if (-not $symbolLine) { throw "No tohost symbol in $key" }
        $tohost = (($symbolLine.Line -split '\s+')[0]).ToLowerInvariant()
        $manifest += [pscustomobject]@{ suite=$kind; name=$name; status='ready'; reason=''; hex=$hex; tohost=$tohost }
    }
}

$manifest | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $out 'manifest.json')
$ready = @($manifest | Where-Object status -eq 'ready').Count
$skipped = @($manifest | Where-Object status -eq 'skip').Count
Write-Host "Built $ready tests; $skipped explicitly skipped."

