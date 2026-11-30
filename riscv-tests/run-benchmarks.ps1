[CmdletBinding()]
param(
    [string[]]$Benchmark = @('median', 'qsort', 'rsort', 'towers', 'multiply'),
    [int]$MaxCycles = 10000000,
    [switch]$Rebuild
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$out = Join-Path $root 'build\riscv-tests\benchmarks'
$manifestPath = Join-Path $out 'manifest.json'
$simDir = Join-Path $root 'build\riscv-tests\xsim'
$vivadoBin = if ($env:VIVADO_BIN) { $env:VIVADO_BIN } else { 'C:\AMDDesignTools\2026.1\Vivado\bin' }
$xsim = Join-Path $vivadoBin 'xsim.bat'

if ($Rebuild -or -not (Test-Path $manifestPath)) {
    & (Join-Path $PSScriptRoot 'build-benchmarks.ps1') -Benchmark $Benchmark
}
& (Join-Path $PSScriptRoot 'build-sim.ps1') -Force:$Rebuild
if ($LASTEXITCODE -ne 0) { throw 'Simulator build failed' }
$manifest = @(Get-Content $manifestPath -Raw | ConvertFrom-Json)
$selected = @($manifest | Where-Object name -in $Benchmark)
if (-not $selected.Count) { throw 'No requested benchmarks found in manifest.' }
$results = @()

Push-Location $simDir
try {
    foreach ($program in $selected) {
        foreach ($bp in @('off', 'on')) {
            $snapshot = "tb_riscv_bp_$bp"
            $hex = $program.hex.Replace('\', '/')
            $command = "`"$xsim`" $snapshot --runall --onerror quit --onfinish quit --nolog " +
                "--testplusarg `"HEX=$hex`" --testplusarg `"TOHOST=$($program.tohost)`" " +
                "--testplusarg `"MAX_CYCLES=$MaxCycles`""
            $output = & cmd.exe /d /s /c $command 2>&1
            $line = $output | Select-String 'RESULT (PASS|FAIL|FAULT|TIMEOUT)' | ForEach-Object Line | Select-Object -Last 1
            if (-not $line -or $line -notmatch 'RESULT PASS') {
                $detail = if ($line) { $line } else { ($output | Select-Object -Last 8) -join ' | ' }
                Write-Host "FAIL $($program.name) bp=$bp $detail"
                $results += [pscustomobject]@{ benchmark=$program.name; bp=$bp; result='FAIL'; cycles=''; commits=''; branches=''; taken=''; pred_taken=''; mispredicts='' }
                continue
            }
            $values = @{}
            foreach ($field in @('cycles','commits','branches','taken','pred_taken','mispredicts')) {
                if ($line -match "\b$field=(\d+)") { $values[$field] = [int64]$Matches[1] }
            }
            Write-Host ("PASS {0,-10} bp={1,-3} cycles={2} branches={3} mispredicts={4}" -f $program.name, $bp, $values.cycles, $values.branches, $values.mispredicts)
            $results += [pscustomobject]@{ benchmark=$program.name; bp=$bp; result='PASS'; cycles=$values.cycles; commits=$values.commits; branches=$values.branches; taken=$values.taken; pred_taken=$values.pred_taken; mispredicts=$values.mispredicts }
        }
    }
} finally {
    Pop-Location
}

$csv = Join-Path $out 'bp-comparison.csv'
$results | Export-Csv -NoTypeInformation $csv
foreach ($name in $Benchmark) {
    $off = $results | Where-Object { $_.benchmark -eq $name -and $_.bp -eq 'off' -and $_.result -eq 'PASS' }
    $on = $results | Where-Object { $_.benchmark -eq $name -and $_.bp -eq 'on' -and $_.result -eq 'PASS' }
    if ($off -and $on) {
        $saved = [int64]$off.cycles - [int64]$on.cycles
        $percent = if ($off.cycles) { 100.0 * $saved / [double]$off.cycles } else { 0 }
        Write-Host ("COMPARE {0,-10} saved={1} cycles ({2:N2}%) mispredicts {3}->{4}" -f $name, $saved, $percent, $off.mispredicts, $on.mispredicts)
    }
}
if ($results.result -contains 'FAIL') { exit 1 }

