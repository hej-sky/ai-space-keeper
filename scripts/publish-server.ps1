# AI SpaceKeeper 自有服务器发布同步脚本（主备双源方案）
#
# 用途：把构建产物与两个清单整理成 dist/server-release/ 目录，
#       version.json 的下载地址重写为自有域名，之后用你习惯的方式
#       （scp / rsync / FTP / 宝塔面板等）把该目录内容上传到服务器站点根。
#       仓库内的 app/version.json 正本保持 Gitee 地址不变，本脚本只在服务器副本里重写。
#
# 服务器目录约定（update.spacekeeper.cn 站点根）：
#   update/version.json      检测更新清单（本脚本生成，下载地址已重写为本域名）
#   update/tools.json        工具库覆盖层（仓库正本原样拷贝）
#   dl/<桌面版版本>/          桌面版安装包（nsis / msi / deb）
#   dl/<轻量版版本>/          绿色包 AI-SpaceKeeper-Green.zip
#   website/                 官网静态站（website/ 构建产物，另行部署）
#
# 用法示例：
#   powershell -ExecutionPolicy Bypass -File scripts\publish-server.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\publish-server.ps1 -Domain https://update.example.com -SkipGreen
#
# 上传完成后客户端行为：主源 https://update.spacekeeper.cn/update/... 优先，
# 失败自动回退 Gitee raw master；备案/部署未就绪期间回退保证功能不受影响。
param(
    [string]$Domain = "https://update.spacekeeper.cn",
    [switch]$SkipGreen,
    [string]$BundleDir = "desktop/app/src-tauri/target/release/bundle"
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

$Domain = $Domain.TrimEnd('/')

# 1. 读取版本清单
$manifestPath = Join-Path $repoRoot "app/version.json"
$manifest = Get-Content $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$ver = $manifest.version
$desktopVer = if ($manifest.desktopVersion) { $manifest.desktopVersion } else { $ver }
Write-Host "版本：轻量版 $ver / 桌面版 $desktopVer / 域名 $Domain"

# 2. 准备输出目录 dist/server-release
$out = Join-Path $repoRoot "dist/server-release"
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $out "update") -Force | Out-Null

# 3. 拷贝产物到 dl/<版本>/（文件名中的空格替换为连字符，保证 URL 合法）
$dl = Join-Path $out "dl/$desktopVer"
New-Item -ItemType Directory -Path $dl -Force | Out-Null
$bundle = Join-Path $repoRoot $BundleDir
$copied = @()

function Copy-Artifact($src, $destDir) {
    $name = $src.Name -replace ' ', '-'
    Copy-Item -LiteralPath $src.FullName (Join-Path $destDir $name)
    return $name
}

$nsis = Get-ChildItem (Join-Path $bundle "nsis") -Filter "*.exe" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$nsisName = $null
if ($nsis) { $nsisName = Copy-Artifact $nsis $dl }
$msi = Get-ChildItem (Join-Path $bundle "msi") -Filter "*.msi" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($msi) { $copied += Copy-Artifact $msi $dl }
$deb = Get-ChildItem (Join-Path $bundle "deb") -Filter "*.deb" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$debName = $null
if ($deb) { $debName = Copy-Artifact $deb $dl; $copied += $debName }
if (-not ($nsis -or $msi -or $deb)) { Write-Warning "未在 $BundleDir 下找到安装包，请先执行 npx tauri build" }

if (-not $SkipGreen) {
    $green = Join-Path $repoRoot "dist/AI-SpaceKeeper-Green.zip"
    if (Test-Path $green) {
        $greenDir = Join-Path $out "dl/$ver"
        New-Item -ItemType Directory -Path $greenDir -Force | Out-Null
        Copy-Item -LiteralPath $green (Join-Path $greenDir "AI-SpaceKeeper-Green.zip")
        $copied += "AI-SpaceKeeper-Green.zip"
    } else {
        Write-Warning "未找到 dist/AI-SpaceKeeper-Green.zip，跳过绿色包"
    }
}

# 4. 生成服务器版 version.json：下载地址重写为本域名，其余字段原样保留
$serverManifestUrl = "$Domain/dl/$desktopVer"
$manifest.url = "https://gitee.com/hejsky/ai-space-keeper"
if ($nsisName) { $manifest.downloads.windows = "$serverManifestUrl/$nsisName" }
if ($debName) { $manifest.downloads.linux = "$serverManifestUrl/$debName" }
if (-not $SkipGreen) {
    $manifest.zip = "$Domain/dl/$ver/AI-SpaceKeeper-Green.zip"
}
$updateJson = Join-Path $out "update/version.json"
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($updateJson, ($manifest | ConvertTo-Json -Depth 10), $utf8)

# 5. 工具库正本原样拷贝（客户端三层加载的远端覆盖层）
Copy-Item (Join-Path $repoRoot "app/Data/tools.json") (Join-Path $out "update/tools.json")

# 6. 生成 SHA256 清单，便于上传后校验完整性
$sumFile = Join-Path $out "SHA256SUMS.txt"
$allFiles = Get-ChildItem $out -Recurse -File | Where-Object { $_.FullName -ne $sumFile }
$lines = $allFiles | ForEach-Object {
    $hash = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower()
    $rel = $_.FullName.Substring($out.Length + 1).Replace('\', '/')
    "$hash  $rel"
}
[System.IO.File]::WriteAllLines($sumFile, $lines, $utf8)

Write-Host ""
Write-Host "已生成 $out ："
Get-ChildItem $out -Recurse -File | ForEach-Object { "  " + $_.FullName.Substring($out.Length + 1) } | Write-Host
Write-Host ""
Write-Host "上传提示（任选其一）："
Write-Host "  scp -r $out/* user@your-server:/path/to/site/"
Write-Host "  rsync -avz $out/ user@your-server:/path/to/site/"
Write-Host "上传后校验："
Write-Host "  Get-FileHash 逐文件比对 SHA256SUMS.txt；curl $Domain/update/version.json 应返回上面的清单"
