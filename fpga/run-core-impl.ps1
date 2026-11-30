[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$vivadoBin = if ($env:VIVADO_BIN) { $env:VIVADO_BIN } else { 'C:\AMDDesignTools\2026.1\Vivado\bin' }
$vivado = Join-Path $vivadoBin 'vivado.bat'
$script = Join-Path $PSScriptRoot 'run_core_impl.tcl'
$log = Join-Path $root 'build\core_100mhz\vivado.log'
$journal = Join-Path $root 'build\core_100mhz\vivado.jou'

New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null

& $vivado -mode batch -nojournal -log $log -source $script
if ($LASTEXITCODE -ne 0) {
    throw "Vivado implementation failed. See $log"
}
