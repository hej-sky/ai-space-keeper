# AI SpaceKeeper · 发布一致性校验（路线图任务 AI-02）
# ------------------------------------------------------------
# 只读校验：不打包、不修改任何文件。退出码 0 = 通过 / 1 = 不通过。
#
# 检查内容：
#   1. 版本一致性   —— version.json / psd1 / package.json / tauri.conf.json /
#                      两个 Cargo.toml / README 表格 / 两处 Cargo.lock
#   2. 启动器时效   —— app/AI-SpaceKeeper.exe 晚于 Launcher.cs 与图标
#   3. 绿色包完整性 —— dist/AI-SpaceKeeper-Green.zip 条目齐全、内容与源码哈希一致、
#                      包内 version.json 版本一致、zip 不早于任何源文件（防“包里旧脚本”）
#   4. 下载链接映射 —— version.json 声明的 zip / linux 包在本地 dist/ 下存在
#   5. 服务器分发   —— dist/server-release/update/version.json 与主版本不一致时提醒
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File .\tools\verify-release.ps1
#   powershell -ExecutionPolicy Bypass -File .\tools\verify-release.ps1 -Json   # 自动化读取
# ------------------------------------------------------------

param(
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

# ---------- 基础设施 ----------
$script:Results = New-Object System.Collections.Generic.List[object]

function Add-Check {
    param([string]$Group, [string]$Name, [string]$Status, [string]$Detail)
    $script:Results.Add([pscustomobject]@{
        group  = $Group
        name   = $Name
        status = $Status      # PASS / FAIL / WARN / SKIP
        detail = $Detail
    })
}

function Read-Json {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Get-Sha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower()
}

function Get-EntrySha256 {
    # 计算 zip 内条目的 SHA256（流式，不落盘）
    param($Entry)
    $sha  = [System.Security.Cryptography.SHA256]::Create()
    $file = $Entry.Open()
    try     { return [BitConverter]::ToString($sha.ComputeHash($file)).Replace('-', '').ToLower() }
    finally { $file.Dispose(); $sha.Dispose() }
}

function Get-CargoVersion {
    # 提取 Cargo.toml [package] 下的 version
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $text = [System.IO.File]::ReadAllText($Path)
    $m = [regex]::Match($text, '(?m)^\s*version\s*=\s*"([^"]+)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Get-LockCoreVersion {
    # 提取 Cargo.lock 中 spacekeeper-core 条目的 version
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $text = [System.IO.File]::ReadAllText($Path)
    $m = [regex]::Match($text, '(?s)name = "spacekeeper-core"\s*\r?\nversion = "([^"]+)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Get-Psd1Version {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $text = [System.IO.File]::ReadAllText($Path)
    $m = [regex]::Match($text, "ModuleVersion\s*=\s*'([^']+)'")
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Get-ReadmeVersions {
    # 从 README「两套实现」表格的状态行提取轻量版 / 桌面版版本
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $text = [System.IO.File]::ReadAllText($Path)
    $m = [regex]::Match($text, '\|\s*状态\s*\|\s*已发布，v?([\d.]+)\s*\|\s*已发布，v?([\d.]+)\s*\|')
    if ($m.Success) {
        return [pscustomobject]@{ lite = $m.Groups[1].Value; desktop = $m.Groups[2].Value }
    }
    return $null
}

function Get-LocalPathFromUrl {
    # 把 version.json 里的 gitee raw/master 链接映射为仓库本地路径
    param([string]$Url)
    if (-not $Url) { return $null }
    $idx = $Url.IndexOf('/raw/master/')
    if ($idx -ge 0) {
        return Join-Path $repo ($Url.Substring($idx + '/raw/master/'.Length) -replace '/', '\')
    }
    return $null
}

# ============================================================
# 组 1：版本一致性（基准 = app/version.json 的 version）
# ============================================================
try {
    $vjPath = Join-Path $repo 'app\version.json'
    $vj = Read-Json $vjPath
    if ($null -eq $vj -or -not $vj.version) {
        throw "无法读取 app\version.json 或缺少 version 字段"
    }
    $base = $vj.version

    # --- 轻量版侧 ---
    $psd1 = Get-Psd1Version (Join-Path $repo 'app\SpaceKeeper.psd1')
    if ($psd1 -eq $base) {
        Add-Check '版本一致性' 'SpaceKeeper.psd1' 'PASS' "ModuleVersion = $psd1"
    } else {
        Add-Check '版本一致性' 'SpaceKeeper.psd1' 'FAIL' "期望 $($base)，实际 $($psd1)"
    }

    # --- 桌面版侧 ---
    $deskExpect = if ($vj.desktopVersion) { $vj.desktopVersion } else { $base }
    $pkgJson    = Read-Json (Join-Path $repo 'desktop\app\package.json')
    $tauriConf  = Read-Json (Join-Path $repo 'desktop\app\src-tauri\tauri.conf.json')
    $tauriCargo = Get-CargoVersion (Join-Path $repo 'desktop\app\src-tauri\Cargo.toml')
    $coreCargo  = Get-CargoVersion (Join-Path $repo 'desktop\core\Cargo.toml')

    $deskChecks = @(
        @{ name = 'desktop/app/package.json          '; actual = $pkgJson.version },
        @{ name = 'src-tauri/tauri.conf.json         '; actual = $tauriConf.version },
        @{ name = 'src-tauri/Cargo.toml              '; actual = $tauriCargo },
        @{ name = 'core/Cargo.toml                   '; actual = $coreCargo }
    )
    foreach ($c in $deskChecks) {
        if ($c.actual -eq $deskExpect) {
            Add-Check '版本一致性' $c.name 'PASS' "=$deskExpect"
        } else {
            Add-Check '版本一致性' $c.name 'FAIL' "期望 $($deskExpect)，实际 $($c.actual)"
        }
    }
    # desktopVersion 字段本身应与轻量版基准同步
    if ($vj.desktopVersion -and $vj.desktopVersion -ne $base) {
        Add-Check '版本一致性' 'version.json desktopVersion' 'WARN' "轻量版 $base / 桌面版 $($vj.desktopVersion)，两版版本不同属允许，但请确认有意为之"
    }

    # --- Cargo.lock 与 core/Cargo.toml 同步 ---
    foreach ($lock in @('desktop\core\Cargo.lock', 'desktop\app\src-tauri\Cargo.lock')) {
        $lv = Get-LockCoreVersion (Join-Path $repo $lock)
        if ($lv -eq $coreCargo) {
            Add-Check '版本一致性' $lock 'PASS' "spacekeeper-core = $lv"
        } else {
            Add-Check '版本一致性' $lock 'FAIL' "期望 $($coreCargo)，实际 $($lv)（lock 与 Cargo.toml 不同步）"
        }
    }

    # --- README 表格 ---
    $readme = Get-ReadmeVersions (Join-Path $repo 'README.md')
    if ($null -eq $readme) {
        Add-Check '版本一致性' 'README.md 状态表' 'WARN' '未能从表格解析出版本号（格式变化时请同步脚本正则）'
    } else {
        if ($readme.lite -eq $base -and $readme.desktop -eq $deskExpect) {
            Add-Check '版本一致性' 'README.md 状态表' 'PASS' "轻量版 $($readme.lite) / 桌面版 $($readme.desktop)"
        } else {
            Add-Check '版本一致性' 'README.md 状态表' 'FAIL' "期望 轻量版 $($base) / 桌面版 $($deskExpect)，实际 轻量版 $($readme.lite) / 桌面版 $($readme.desktop)"
        }
    }
} catch {
    Add-Check '版本一致性' '整组' 'FAIL' "校验异常：$($_.Exception.Message)"
}

# ============================================================
# 组 2：启动器编译时效（exe 晚于编译输入）
# ============================================================
try {
    $exePath  = Join-Path $repo 'app\AI-SpaceKeeper.exe'
    $exe = Get-Item -LiteralPath $exePath -ErrorAction SilentlyContinue
    if ($null -eq $exe) {
        Add-Check '启动器时效' 'app\AI-SpaceKeeper.exe' 'FAIL' 'exe 不存在，请先运行 app\build-exe.ps1'
    } else {
        $inputs = @(
            @{ p = 'app\GUI\launcher\Launcher.cs'; why = '启动器源码' },
            @{ p = 'app\AI-SpaceKeeper.ico';      why = '图标资源' }
        )
        $stale = @()
        foreach ($i in $inputs) {
            $f = Get-Item -LiteralPath (Join-Path $repo $i.p) -ErrorAction SilentlyContinue
            if ($null -ne $f -and $f.LastWriteTime -gt $exe.LastWriteTime) {
                $stale += "$($i.p)（$($i.why)，$($f.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))）"
            }
        }
        if ($stale.Count -eq 0) {
            Add-Check '启动器时效' 'exe vs 编译输入' 'PASS' "exe 时间 $($exe.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))，不早于 Launcher.cs / ico"
        } else {
            Add-Check '启动器时效' 'exe vs 编译输入' 'FAIL' "以下输入比 exe 新，需重新编译：$($stale -join '；')"
        }
    }
} catch {
    Add-Check '启动器时效' '整组' 'FAIL' "校验异常：$($_.Exception.Message)"
}

# ============================================================
# 组 3：绿色包完整性（dist\AI-SpaceKeeper-Green.zip）
# ============================================================
try {
    $zipPath  = Join-Path $repo 'dist\AI-SpaceKeeper-Green.zip'
    $zip = Get-Item -LiteralPath $zipPath -ErrorAction SilentlyContinue
    if ($null -eq $zip) {
        throw "dist\AI-SpaceKeeper-Green.zip 不存在"
    }

    # 映射：zip 内路径 → 源路径
    $map = @(
        @{ zip = 'AI-SpaceKeeper.exe';            src = 'app\AI-SpaceKeeper.exe' },
        @{ zip = 'AI-SpaceKeeper.ico';            src = 'app\AI-SpaceKeeper.ico' },
        @{ zip = 'AI-SpaceKeeper.png';            src = 'app\AI-SpaceKeeper.png' },
        @{ zip = 'SpaceKeeper.psd1';              src = 'app\SpaceKeeper.psd1' },
        @{ zip = 'SpaceKeeper.psm1';              src = 'app\SpaceKeeper.psm1' },
        @{ zip = 'version.json';                  src = 'app\version.json' },
        @{ zip = '启动AI空间管家.bat';             src = 'app\启动AI空间管家.bat' },
        @{ zip = 'Data\tools.json';               src = 'app\Data\tools.json' },
        @{ zip = 'GUI\AI-SpaceKeeper-GUI.ps1';    src = 'app\GUI\AI-SpaceKeeper-GUI.ps1' },
        @{ zip = 'GUI\launcher\Launcher.cs';      src = 'app\GUI\launcher\Launcher.cs' },
        @{ zip = 'Private\Helpers.ps1';           src = 'app\Private\Helpers.ps1' },
        @{ zip = 'Public\Commands.ps1';           src = 'app\Public\Commands.ps1' }
    )

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        # 3.1 必需条目齐全
        $missing = @()
        foreach ($m in $map) {
            $hit = $archive.Entries | Where-Object {
                $_.FullName -eq $m.zip -or $_.FullName -eq ($m.zip -replace '\\', '/')
            } | Select-Object -First 1
            if ($null -eq $hit) { $missing += $m.zip }
        }
        if ($missing.Count -eq 0) {
            Add-Check '绿色包完整性' '必需条目' 'PASS' "12 个必需文件齐全（zip 内 $($archive.Entries.Count) 个条目）"
        } else {
            Add-Check '绿色包完整性' '必需条目' 'FAIL' "缺少：$($missing -join '、')"
        }

        # 3.2 包内内容与源码哈希一致（防“包里是旧文件”）
        $diff = @()
        foreach ($m in $map) {
            $hit = $archive.Entries | Where-Object {
                $_.FullName -eq $m.zip -or $_.FullName -eq ($m.zip -replace '\\', '/')
            } | Select-Object -First 1
            $srcPath = Join-Path $repo $m.src
            if ($null -eq $hit -or -not (Test-Path -LiteralPath $srcPath)) { continue }
            $zh = Get-EntrySha256 $hit
            $sh = Get-Sha256 $srcPath
            if ($zh -ne $sh) { $diff += $m.zip }
        }
        if ($diff.Count -eq 0) {
            Add-Check '绿色包完整性' '内容哈希' 'PASS' '12 个文件与源码 SHA256 逐字节一致'
        } else {
            Add-Check '绿色包完整性' '内容哈希' 'FAIL' "以下文件包内内容与源码不一致（包可能过期，需重新打包）：$($diff -join '、')"
        }

        # 3.3 包内 version.json 的版本号
        $hitVj = $archive.Entries | Where-Object {
            $_.FullName -eq 'version.json'
        } | Select-Object -First 1
        if ($null -ne $hitVj) {
            $body = New-Object System.IO.MemoryStream
            $file = $hitVj.Open()
            try     { $file.CopyTo($body); $body.Position = 0 }
            finally { $file.Dispose() }
            $reader = New-Object System.IO.StreamReader($body, [System.Text.Encoding]::UTF8)
            $vjText = $reader.ReadToEnd()
            $reader.Dispose(); $body.Dispose()
            $innerVj = $vjText | ConvertFrom-Json
            if ($innerVj.version -eq $vj.version) {
                Add-Check '绿色包完整性' '包内 version.json' 'PASS' "version = $($innerVj.version)"
            } else {
                Add-Check '绿色包完整性' '包内 version.json' 'FAIL' "期望 $($vj.version)，实际 $($innerVj.version)"
            }
        }

        # 3.4 打包时效：zip 不早于任何打包输入
        $newer = @()
        foreach ($m in $map) {
            $f = Get-Item -LiteralPath (Join-Path $repo $m.src) -ErrorAction SilentlyContinue
            if ($null -ne $f -and $f.LastWriteTime -gt $zip.LastWriteTime) {
                $newer += "$($m.src)（$($f.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))）"
            }
        }
        if ($newer.Count -eq 0) {
            Add-Check '绿色包完整性' '打包时效' 'PASS' "zip 时间 $($zip.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))，不早于任何源文件"
        } else {
            Add-Check '绿色包完整性' '打包时效' 'FAIL' "以下源文件在打包后又被修改，包已过期，需重新打包：$($newer -join '；')"
        }
    } finally {
        $archive.Dispose()
    }
} catch {
    Add-Check '绿色包完整性' '整组' 'FAIL' "校验异常：$($_.Exception.Message)"
}

# ============================================================
# 组 4：version.json 下载链接 → 本地产物映射
# ============================================================
try {
    $vj = Read-Json (Join-Path $repo 'app\version.json')
    if ($null -ne $vj) {
        # 4.1 轻量版 zip 链接
        $localZip = Get-LocalPathFromUrl $vj.zip
        if ($localZip) {
            if (Test-Path -LiteralPath $localZip) {
                Add-Check '下载链接映射' 'zip（轻量版）' 'PASS' "本地存在：$($vj.zip.Substring($vj.zip.IndexOf('/dist/')))"
            } else {
                Add-Check '下载链接映射' 'zip（轻量版）' 'FAIL' "链接指向的本地文件缺失：$localZip"
            }
        } else {
            Add-Check '下载链接映射' 'zip（轻量版）' 'WARN' "zip 链接不是 gitee raw/master 格式，无法映射本地：$($vj.zip)"
        }

        # 4.2 linux 链接 + 版本落后提醒
        $linuxUrl = $vj.downloads.linux
        $localLinux = Get-LocalPathFromUrl $linuxUrl
        if ($localLinux) {
            if (Test-Path -LiteralPath $localLinux) {
                Add-Check '下载链接映射' 'linux 包' 'PASS' "本地存在：$(Split-Path -Leaf $localLinux)"
                # 从文件名提取版本，与主版本对比（如 AI-SpaceKeeper-2.1.0-linux-amd64.deb）
                $verInName = [regex]::Match((Split-Path -Leaf $localLinux), '(\d+\.\d+\.\d+)').Groups[1].Value
                if ($verInName -and $verInName -ne $vj.version) {
                    Add-Check '下载链接映射' 'linux 包版本' 'WARN' "linux 产物为 $($verInName)，落后于主版本 $($vj.version)（链接有效，但建议重打）"
                }
            } else {
                Add-Check '下载链接映射' 'linux 包' 'FAIL' "链接指向的本地文件缺失：$localLinux"
            }
        } else {
            Add-Check '下载链接映射' 'linux 包' 'WARN' "linux 链接不是 gitee raw/master 格式，无法映射本地：$linuxUrl"
        }

        # 4.3 windows 发行版链接：远程资源，本地不可验
        Add-Check '下载链接映射' 'windows 发行版' 'SKIP' "远程链接，需人工确认发布页存在：$($vj.downloads.windows)"
    }
} catch {
    Add-Check '下载链接映射' '整组' 'FAIL' "校验异常：$($_.Exception.Message)"
}

# ============================================================
# 组 5：自有更新服务器分发清单（dist\server-release）
# ============================================================
try {
    $serverVjPath = Join-Path $repo 'dist\server-release\update\version.json'
    if (Test-Path -LiteralPath $serverVjPath) {
        $svj = Read-Json $serverVjPath
        $vj = Read-Json (Join-Path $repo 'app\version.json')
        if ($null -ne $svj -and $null -ne $vj) {
            if ($svj.version -eq $vj.version) {
                Add-Check '服务器分发' 'server-release/update/version.json' 'PASS' "服务器版本 $($svj.version) 与主版本一致"
            } else {
                Add-Check '服务器分发' 'server-release/update/version.json' 'WARN' "服务器分发清单为 $($svj.version)，主版本为 $($vj.version)——若 2.2.0 已可发布，请按 docs\项目说明.md 8.3 同步发布服务器"
            }
        }
    } else {
        Add-Check '服务器分发' 'server-release' 'SKIP' '本地无 server-release 目录，跳过'
    }
} catch {
    Add-Check '服务器分发' '整组' 'WARN' "校验异常：$($_.Exception.Message)"
}

# ============================================================
# 汇总输出
# ============================================================
# @() 强制数组化：PS 5.1 中 Where-Object 单命中返回标量，标量 .Count 为 null
$failCount = @($script:Results | Where-Object { $_.status -eq 'FAIL' }).Count
$warnCount = @($script:Results | Where-Object { $_.status -eq 'WARN' }).Count
$passCount = @($script:Results | Where-Object { $_.status -eq 'PASS' }).Count
$skipCount = @($script:Results | Where-Object { $_.status -eq 'SKIP' }).Count
$overall   = if ($failCount -gt 0) { '不通过' } else { '通过' }

if ($Json) {
    [pscustomobject]@{
        overall = $overall
        exitCode = $(if ($failCount -gt 0) { 1 } else { 0 })
        counts = [pscustomobject]@{ pass = $passCount; fail = $failCount; warn = $warnCount; skip = $skipCount }
        checks = $script:Results
    } | ConvertTo-Json -Depth 4
} else {
    Write-Host ''
    Write-Host '==== AI SpaceKeeper 发布一致性校验（AI-02） ====' -ForegroundColor White
    $lastGroup = ''
    foreach ($r in $script:Results) {
        if ($r.group -ne $lastGroup) {
            Write-Host ''
            Write-Host "── $($r.group)" -ForegroundColor Cyan
            $lastGroup = $r.group
        }
        switch ($r.status) {
            'PASS' { $tag = '[通过]'; $color = 'Green' }
            'FAIL' { $tag = '[失败]'; $color = 'Red' }
            'WARN' { $tag = '[警告]'; $color = 'Yellow' }
            'SKIP' { $tag = '[跳过]'; $color = 'DarkGray' }
            default { $tag = "[$($r.status)]"; $color = 'Gray' }
        }
        Write-Host "  $tag $($r.name)" -ForegroundColor $color -NoNewline
        Write-Host "  —— $($r.detail)" -ForegroundColor Gray
    }
    Write-Host ''
    Write-Host "==== 结果：$overall  （通过 $($passCount) / 失败 $($failCount) / 警告 $($warnCount) / 跳过 $($skipCount)） ====" -ForegroundColor $(if ($failCount -gt 0) { 'Red' } else { 'Green' })
    if ($failCount -gt 0) {
        Write-Host '存在失败项：发布前请先修复上述 [失败] 条目（通常需要重新编译 / 重新打包）。' -ForegroundColor Yellow
    } elseif ($warnCount -gt 0) {
        Write-Host '无失败项，但存在警告项，发布前请人工确认。' -ForegroundColor Yellow
    }
}

exit $(if ($failCount -gt 0) { 1 } else { 0 })
