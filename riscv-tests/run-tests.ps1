[CmdletBinding()]
param(
    [ValidateSet('ui', 'um', 'all')]
    [string]$Suite = 'all',
    [ValidateSet('on', 'off')]
    [string]$BranchPredictor = 'on',
    [int]$MaxCycles = 100000,
    [string]$Name = '*',
    [switch]$Rebuild
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$out = Join-Path $root 'build\riscv-tests'
$manifestPath = Join-Path $out 'manifest.json'
$vivadoBin = if ($env:VIVADO_BIN) { $env:VIVADO_BIN } else { 'C:\AMDDesignTools\2026.1\Vivado\bin' }
$xsim = Join-Path $vivadoBin 'xsim.bat'

if ($Rebuild -or -not (Test-Path $manifestPath)) {
    & (Join-Path $PSScriptRoot 'build-tests.ps1') -Suite $Suite
}
& (Join-Path $PSScriptRoot 'build-sim.ps1') -Force:$Rebuild
if ($LASTEXITCODE -ne 0) { throw 'Simulator build failed' }

$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
$selected = @($manifest | Where-Object {
    ($Suite -eq 'all' -or $_.suite -eq $Suite) -and $_.name -like $Name
})
if ($selected.Count -eq 0) { throw "No tests selected (suite=$Suite, name=$Name)" }
$snapshot = if ($BranchPredictor -eq 'on') { 'tb_riscv_bp_on' } else { 'tb_riscv_bp_off' }
$simDir = Join-Path $out 'xsim'
$results = @()

Push-Location $simDir
try {
    foreach ($test in $selected) {
        $id = "$($test.suite)/$($test.name)"
        if ($test.status -eq 'skip') {
            Write-Host ("SKIP {0,-20} {1}" -f $id, $test.reason)
            $results += [pscustomobject]@{ test=$id; result='SKIP'; detail=$test.reason }
            continue
        }
        # xsim.bat is a cmd wrapper; an explicit cmd command preserves the '='
        # in plusargs on PowerShell 7.
        $hex = $test.hex.Replace('\', '/')
        $command = "`"$xsim`" $snapshot --runall --onerror quit --onfinish quit --nolog " +
            "--testplusarg `"HEX=$hex`" --testplusarg `"TOHOST=$($test.tohost)`" " +
            "--testplusarg `"MAX_CYCLES=$MaxCycles`""
        $output = & cmd.exe /d /s /c $command 2>&1
        $resultLine = $output | Select-String 'RESULT (PASS|FAIL|FAULT|TIMEOUT)' | ForEach-Object Line | Select-Object -Last 1
        if ($resultLine -match 'RESULT PASS') {
            Write-Host ("PASS {0,-20} {1}" -f $id, ($resultLine -replace '^.*RESULT PASS\s*',''))
            $results += [pscustomobject]@{ test=$id; result='PASS'; detail=$resultLine }
        } else {
            $detail = if ($resultLine) { $resultLine } else { ($output | Select-Object -Last 8) -join ' | ' }
            Write-Host ("FAIL {0,-20} {1}" -f $id, $detail)
            $results += [pscustomobject]@{ test=$id; result='FAIL'; detail=$detail }
        }
    }
} finally {
    Pop-Location
}

$results | Export-Csv -NoTypeInformation (Join-Path $out "results-$Suite-bp-$BranchPredictor.csv")
$pass = @($results | Where-Object result -eq 'PASS').Count
$fail = @($results | Where-Object result -eq 'FAIL').Count
$skip = @($results | Where-Object result -eq 'SKIP').Count
Write-Host "Summary: PASS=$pass FAIL=$fail SKIP=$skip"
if ($fail) { exit 1 }

