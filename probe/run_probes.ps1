# =============================================================================
#  probe/run_probes.ps1 —— 编译/运行内部探针 + 引擎运行期冒烟
#
#  用法：
#    powershell -ExecutionPolicy Bypass -File probe/run_probes.ps1
#    powershell -ExecutionPolicy Bypass -File probe/run_probes.ps1 -BuildDir debug-with-deps
#
#  前置：已经构建出 build/<BuildDir>/bin/LuaWAG-Luminosa-ver*/LuaWAG-batch.exe
#  本脚本不修改源码；临时安装根放在 build/<BuildDir>/probe-root（已被 git 忽略）。
# =============================================================================

param(
    [string]$BuildDir = "debug-with-deps",
    [string]$Gxx = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$buildRoot = Join-Path $root (Join-Path "build" $BuildDir)
$frameworkDir = $null
$binDir = Join-Path $buildRoot "bin"
if (Test-Path $binDir) {
    $frameworkDir = Get-ChildItem -LiteralPath $binDir -Directory |
        Where-Object { $_.Name -like "LuaWAG-Luminosa-ver*" } |
        Select-Object -First 1
}
if ($null -eq $frameworkDir) {
    throw "找不到构建产物：$binDir\LuaWAG-Luminosa-ver*；请先构建 $BuildDir"
}
$frameworkDir = $frameworkDir.FullName

# -----------------------------------------------------------------------------
#  ① 内部探针：for_each_live 位图的顺序 / kill / recycle / reuse
# -----------------------------------------------------------------------------
if ([string]::IsNullOrWhiteSpace($Gxx)) {
    $candidates = @(
        "C:\msys64\ucrt64\bin\g++.exe",
        (Get-Command g++ -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    ) | Where-Object { $_ -and (Test-Path $_) }
    $Gxx = $candidates | Select-Object -First 1
}
if (-not $Gxx) {
    throw "找不到 g++；请用 -Gxx 显式指定"
}
$env:PATH = (Split-Path -Parent $Gxx) + ";" + $env:PATH

$probeBinDir = Join-Path $buildRoot "probe-bin"
New-Item -ItemType Directory -Path $probeBinDir -Force | Out-Null
$liveProbeExe = Join-Path $probeBinDir "container_live_probe.exe"
$liveProbeSrc = Join-Path $root "probe\container_live_probe.cpp"
$libDir = Join-Path $buildRoot "lib"

$compileArgs = @(
    "-std=c++20", "-O1",
    "-I", (Join-Path $root "src"),
    $liveProbeSrc,
    "-L", $libDir,
    "-Wl,--start-group",
    "-lwag_container", "-lwag_error", "-lwag_log", "-lwag_diagnostics",
    "-Wl,--end-group",
    "-o", $liveProbeExe
)

Write-Host "=== 编译 container_live_probe ==="
& $Gxx @compileArgs
if ($LASTEXITCODE -ne 0) {
    throw "container_live_probe 编译失败"
}

Write-Host "=== 运行 container_live_probe ==="
& $liveProbeExe
if ($LASTEXITCODE -ne 0) {
    throw "container_live_probe 未通过"
}

# -----------------------------------------------------------------------------
#  ② 运行期冒烟：把探针 Project 放进临时安装根，启动引擎并检查日志
# -----------------------------------------------------------------------------
$stage = Join-Path $buildRoot "probe-root"
if (Test-Path $stage) {
    Remove-Item -LiteralPath $stage -Recurse -Force
}
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Copy-Item -Path (Join-Path $frameworkDir "*") -Destination $stage -Recurse -Force

$projectDir = Join-Path $stage "Luminosa\Project"
New-Item -ItemType Directory -Path $projectDir -Force | Out-Null
Copy-Item -Path (Join-Path $root "probe\project\main.lua") `
    -Destination (Join-Path $projectDir "main.lua") -Force

$engine = Join-Path $stage "LuaWAG-batch.exe"
$log = Join-Path $stage "engine.log"
$fullLog = Join-Path $stage "engine.full.log"
Remove-Item -LiteralPath $log, $fullLog -Force -ErrorAction SilentlyContinue

$args = @("--root=$stage", "--no-focus-pause", "--non-interactive")
Write-Host "=== 运行引擎冒烟 Project ==="
$process = Start-Process -FilePath $engine -ArgumentList $args `
    -WorkingDirectory $stage -PassThru
$finished = $process.WaitForExit(30000)
if (-not $finished) {
    Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    throw "引擎冒烟超时（超过 30 秒）"
}

$text = if (Test-Path $log) { Get-Content -LiteralPath $log -Raw } else { "" }
$passed = ($text -match "BATCH_PROBE PASS") -and
          ($text -notmatch "BATCH_PROBE FAIL") -and
          ($text -notmatch "\[L4\]")
if (-not $passed -or $process.ExitCode -ne 0) {
    Write-Host "--- engine.log tail ---" -ForegroundColor Yellow
    if (Test-Path $log) {
        Get-Content -LiteralPath $log -Tail 80
    }
    if (Test-Path $fullLog) {
        Write-Host "--- engine.full.log tail ---" -ForegroundColor Yellow
        Get-Content -LiteralPath $fullLog -Tail 40
    }
    throw "引擎冒烟未通过（leave probe-root: $stage）"
}

# -----------------------------------------------------------------------------
#  ③ L3 失败探针：每个 case 独立进程，预期在触发后终止
# -----------------------------------------------------------------------------
$l3Cases = @(
    @{ Name = "duplicate_field";   Need = "shared 与 columns" },
    @{ Name = "length_mismatch";   Need = "长度不匹配" },
    @{ Name = "hit_mixed";         Need = "半径混用" },
    @{ Name = "unregistered_class"; Need = "spawn_batch 的 class" },
    @{ Name = "pool_full";         Need = "已满" },
    @{ Name = "kill_dead";         Need = "容器句柄无效" },
    @{ Name = "kill_non_table";    Need = "handles 必须是数组" }
)

$l3Stage = Join-Path $buildRoot "probe-l3-root"
if (Test-Path $l3Stage) {
    Remove-Item -LiteralPath $l3Stage -Recurse -Force
}
New-Item -ItemType Directory -Path $l3Stage -Force | Out-Null
Copy-Item -Path (Join-Path $frameworkDir "*") -Destination $l3Stage -Recurse -Force

$l3ProjectDir = Join-Path $l3Stage "Luminosa\Project"
New-Item -ItemType Directory -Path $l3ProjectDir -Force | Out-Null
Copy-Item -Path (Join-Path $root "probe\failure\main.lua") `
    -Destination (Join-Path $l3ProjectDir "main.lua") -Force

$l3Engine = Join-Path $l3Stage "LuaWAG-batch.exe"
Write-Host "=== 运行 L3 失败探针 ==="
foreach ($case in $l3Cases) {
    $log = Join-Path $l3Stage "engine.log"
    $fullLog = Join-Path $l3Stage "engine.full.log"
    Remove-Item -LiteralPath $log, $fullLog -Force -ErrorAction SilentlyContinue

    $args = @(
        "--root=$l3Stage",
        "--no-focus-pause",
        "--non-interactive",
        "--start-node=$($case.Name)"
    )
    $p = Start-Process -FilePath $l3Engine -ArgumentList $args `
        -WorkingDirectory $l3Stage -PassThru
    $finished = $p.WaitForExit(30000)
    if (-not $finished) {
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        throw "L3 探针超时：$($case.Name)"
    }

    $text = if (Test-Path $log) { Get-Content -LiteralPath $log -Raw } else { "" }
    $hasBegin = $text -match [regex]::Escape("L3_PROBE BEGIN $($case.Name)")
    $hasUnexpected = $text -match [regex]::Escape("L3_PROBE UNEXPECTED_SUCCESS $($case.Name)")
    $hasExpected = $text -match [regex]::Escape($case.Need)
    if (-not $hasBegin -or $hasUnexpected -or -not $hasExpected) {
        Write-Host "--- engine.log tail ($($case.Name)) ---" -ForegroundColor Yellow
        if (Test-Path $log) {
            Get-Content -LiteralPath $log -Tail 60
        }
        throw "L3 探针未通过：$($case.Name)"
    }
    Write-Host ("  [{0,-18}] PASS" -f $case.Name) -ForegroundColor Green
}

Write-Host "PROBES PASS" -ForegroundColor Green
