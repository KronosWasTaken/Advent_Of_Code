param(
    [int]$Day = 0,
    [switch]$ForceRebuild
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$mu = [char]0x03BC
$us = "${mu}s"
$legacyUs = "$([char]0x00CE)$([char]0x00BC)s"

$currentDir = Get-Location
$exeExt = if ($env:OS -eq 'Windows_NT') { ".exe" } else { "" }
$year = (Split-Path -Leaf $currentDir) -replace '_Zig', ''
$benchPath = Join-Path $currentDir "benchmark.md"

$mise = Get-Command mise -ErrorAction SilentlyContinue
$zig = if ($mise) { (& mise which zig 2>$null) } else { $null }
if (-not $zig) {
    $cmd = Get-Command zig -ErrorAction SilentlyContinue
    if ($cmd) { $zig = $cmd.Source } else { $zig = "zig" }
}

# Best CPU reference time seen so far, read before this run rewrites benchmark.md.
$cpuBestStored = $null
if (Test-Path $benchPath) {
    if ([IO.File]::ReadAllText($benchPath) -match '\| Day 04 \(CPU\) \| ([0-9.]+)') { $cpuBestStored = [double]$Matches[1] }
}

$existing = @{}
if (Test-Path $benchPath) {
    $content = [System.IO.File]::ReadAllText($benchPath, [System.Text.Encoding]::UTF8)
    foreach ($line in ($content -split "`r?`n")) {
        if ($line -match '^\|\s*Day\s*(\d{1,2})\s*\|\s*([0-9.,]+)\s*') {
            $d = [int]$Matches[1]
            $timeStr = $Matches[2] -replace ',', ''
            $val = 0.0
            if ([double]::TryParse($timeStr, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$val)) {
                if ($val -gt 0) {
                    $existing[$d] = $val
                }
            }
        }
    }
}

$daysToRun = if ($Day -gt 0) { @($Day) } else { 1..25 }

function Get-DayInfo($d) {
    $d2 = "{0:d2}" -f $d
    $candidates = @("day$d2", "Day$d2")
    foreach ($c in $candidates) {
        $folderPath = Join-Path $currentDir $c
        if (Test-Path $folderPath) {
            $srcFiles = @(
                (Join-Path $folderPath "$c.zig"),
                (Join-Path $folderPath "day$d2.zig"),
                (Join-Path $folderPath "Day$d2.zig"),
                (Join-Path $folderPath "main.zig")
            )
            foreach ($src in $srcFiles) {
                if (Test-Path $src) {
                    $exe = Join-Path $folderPath "$c$exeExt"
                    return [PSCustomObject]@{
                        Folder  = $folderPath
                        SrcFile = $src
                        ExeFile = $exe
                    }
                }
            }
        }
    }
    return $null
}

function Parse-TimeMicroseconds($text) {
    if ($text -match "(?i)(?:Time|Average):\s*([0-9.]+)\s*(?:microseconds|microsecond|$us|us|$legacyUs)") {
        return [double]$Matches[1]
    }
    if ($text -match '(?i)(?:Time|Average):\s*([0-9.]+)\s*ms') {
        return ([double]$Matches[1]) * 1000.0
    }
    if ($text -match '(?i)(?:Time|Average):\s*([0-9.]+)\s*ns') {
        return ([double]$Matches[1]) / 1000.0
    }
    if ($text -match '(?i)(?:Time|Average):\s*([0-9.]+)') {
        return [double]$Matches[1]
    }
    return $null
}

$results = @{}

foreach ($d in $daysToRun) {
    $info = Get-DayInfo $d
    if ($null -eq $info) {
        continue
    }

    $needsBuild = $ForceRebuild -or (-not (Test-Path $info.ExeFile))
    if (-not $needsBuild) {
        $srcTime = (Get-Item $info.SrcFile).LastWriteTimeUtc
        $exeTime = (Get-Item $info.ExeFile).LastWriteTimeUtc
        if ($srcTime -gt $exeTime) { $needsBuild = $true }
    }

    if ($needsBuild) {
        $exeBase = [System.IO.Path]::GetFileNameWithoutExtension($info.ExeFile)
        $buildArgs = @("build-exe", "-O", "ReleaseFast", "-mcpu=native", $info.SrcFile, "--name", $exeBase)
        # Link libc: days using std.heap.c_allocator need it, and it makes std.DynLib use dlopen (Day 04 GPU on Linux).
        $buildArgs += "-lc"
        $buildProcess = Start-Process -FilePath $zig -ArgumentList $buildArgs -WorkingDirectory $info.Folder -NoNewWindow -Wait -PassThru
        if ($buildProcess.ExitCode -ne 0) {
            Write-Host "Error compiling Day ${d}" -ForegroundColor Red
            continue
        }
    }

    Push-Location $info.Folder
    $outText = (& $info.ExeFile 2>&1 | Out-String)
    Pop-Location

    $measured = Parse-TimeMicroseconds $outText

    if ($null -ne $measured -and $measured -gt 0) {
        $results[$d] = $measured
        $old = if ($existing.ContainsKey($d)) { $existing[$d] } else { $null }
        if ($null -ne $old -and $old -gt 0) {
            if ($measured -lt $old) {
                Write-Host ("Day {0:d2}: UPGRADED! Old: {1:F2} $us -> New: {2:F2} $us (-{3:F2} $us)" -f $d, $old, $measured, ($old - $measured)) -ForegroundColor Green
            } else {
                Write-Host ("Day {0:d2}: Kept best {1:F2} $us (measured {2:F2} $us)" -f $d, $old, $measured) -ForegroundColor DarkGray
            }
        } else {
            Write-Host ("Day {0:d2}: Initial record {1:F2} $us" -f $d, $measured) -ForegroundColor Yellow
        }
    } else {
        Write-Host "Day ${d}: Could not parse execution time" -ForegroundColor Yellow
    }
}

$lines = @()
$lines += "# Advent of Code $year - Zig Benchmark Results"
$lines += ""
$lines += "| Day | Time ($us) |"
$lines += "| :--- | :--- |"
$total = 0.0

for ($d = 1; $d -le 25; $d++) {
    $best = $null
    if ($existing.ContainsKey($d) -and $existing[$d] -gt 0) {
        $best = $existing[$d]
    }
    if ($results.ContainsKey($d) -and $results[$d] -gt 0) {
        $candidate = $results[$d]
        if ($null -eq $best -or $candidate -lt $best) {
            $best = $candidate
        }
    }

    if ($null -ne $best) {
        $total += $best
        $lines += "| Day {0:d2} | {1:F2} $us |" -f $d, $best
    } else {
        $lines += "| Day {0:d2} | N/A |" -f $d
    }
}

$lines += ""
$lines += "---"
$lines += ""
$lines += "### **Total:** {0:F2} $us ({1:F2} ms)" -f $total, ($total / 1000.0)

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText($benchPath, ($lines -join "`n") + "`n", $utf8NoBom)

Write-Host "`n[$year Benchmark Updated] Total: $($total.ToString('F2')) $us ($(($total / 1000.0).ToString('F2')) ms)" -ForegroundColor Cyan

# CPU reference for Day 04: timed for comparison only and never added to the total above.
$cpuSrc = Join-Path (Join-Path $currentDir "Day04") "day04_cpu.zig"
if (Test-Path $cpuSrc) {
    $cpuExe = Join-Path (Join-Path $currentDir "Day04") "day04_cpu$exeExt"
    & $zig build-exe -O ReleaseFast -mcpu=native $cpuSrc --name day04_cpu "-femit-bin=$cpuExe" | Out-Null
    Push-Location (Join-Path $currentDir "Day04")
    $cpuTimes = @()
    for ($i = 0; $i -lt 5; $i++) {
        $cpuOut = (& $cpuExe 2>&1 | Out-String)
        if ($cpuOut -match 'Time: ([0-9.]+)') { $cpuTimes += [double]$matches[1] }
    }
    Pop-Location
    if ($cpuTimes.Count -gt 0) {
        $cpuBest = (@($cpuTimes) + @($cpuBestStored) | Where-Object { $_ -ne $null } | Measure-Object -Minimum).Minimum
        $extra = @("", "---", "", "### CPU reference (not included in the total)", "", "| Day | Time ($us) |", "| :--- | :--- |", ("| Day 04 (CPU) | {0:F2} $us |" -f $cpuBest))
        [System.IO.File]::AppendAllText($benchPath, ($extra -join "`n") + "`n", $utf8NoBom)
        Write-Host ("Day 04 CPU reference: {0:F2} $us (not in total)" -f $cpuBest) -ForegroundColor DarkGray
    }
}
