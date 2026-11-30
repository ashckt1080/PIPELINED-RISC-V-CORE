[CmdletBinding()]
param([switch]$Force)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$vivadoBin = if ($env:VIVADO_BIN) { $env:VIVADO_BIN } else { 'C:\AMDDesignTools\2026.1\Vivado\bin' }
$xvlog = Join-Path $vivadoBin 'xvlog.bat'
$xelab = Join-Path $vivadoBin 'xelab.bat'
$out = Join-Path $root 'build\riscv-tests\xsim'
$snapshotOn = Join-Path $out 'xsim.dir\tb_riscv_bp_on'
$snapshotOff = Join-Path $out 'xsim.dir\tb_riscv_bp_off'
if (-not (Test-Path $xvlog)) { throw "Vivado simulator not found at $vivadoBin. Set VIVADO_BIN." }
if (-not $Force -and (Test-Path $snapshotOn) -and (Test-Path $snapshotOff)) {
    Write-Host 'XSim snapshots already built.'
    exit 0
}

New-Item -ItemType Directory -Force $out | Out-Null
$project = Join-Path $out 'rtl.prj'
$sources = Get-ChildItem (Join-Path $root 'RISC_REF.srcs\sources_1\imports\src') -Filter '*.v' | Sort-Object Name
$lines = @($sources | ForEach-Object { "verilog xil_defaultlib `"$($_.FullName.Replace('\','/'))`"" })
$lines += "verilog xil_defaultlib `"$((Join-Path $PSScriptRoot 'tb_riscv_tests.v').Replace('\','/'))`""
$lines | Set-Content -Encoding ascii $project

Push-Location $out
try {
    & $xvlog --relax -prj $project
    if ($LASTEXITCODE -ne 0) { throw 'xvlog failed' }
    & $xelab --relax --mt 2 -L xil_defaultlib `
        --snapshot tb_riscv_bp_on xil_defaultlib.tb_riscv_bp_on
    if ($LASTEXITCODE -ne 0) { throw 'xelab BP-on failed' }
    & $xelab --relax --mt 2 -L xil_defaultlib `
        --snapshot tb_riscv_bp_off xil_defaultlib.tb_riscv_bp_off
    if ($LASTEXITCODE -ne 0) { throw 'xelab BP-off failed' }
} finally {
    Pop-Location
}

