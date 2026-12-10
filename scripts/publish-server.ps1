# AI SpaceKeeper 自有服务器发布同步脚本（更新接口模式）
#
# 架构约定：自有服务器（update.spacekeeper.cn）只承担「更新接口」——
#           update/version.json（检测更新清单）+ update/tools.json（工具库覆盖层）。
#           安装包与绿色包本体不上服务器：Windows 安装包挂 Gitee/GitHub 发行版，
#           绿色包与 Linux 包走仓库 raw 直链（dist/ 已入库）。
#           因此服务器 version.json 与仓库正本 app/version.json 内容一致（不重写地址）。
#
# 服务器目录约定（update.spacekeeper.cn 站点根）：
#   update/version.json      检测更新清单（app/version.json 正本原样）
#   update/tools.json        工具库覆盖层（仓库正本原样拷贝）
#   （安装包不在服务器上：Windows 走 Gitee/GitHub 发行版，绿色包/Linux 包走 raw 直链）
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File scripts\publish-server.ps1
#
# 上传完成后客户端行为：主源 https://update.spacekeeper.cn/update/... 优先，
# 失败自动回退 Gitee raw master；备案/部署未就绪期间回退保证功能不受影响。
$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

# 1. 读取版本清单正本（原样即服务器内容，不重写地址）
$manifestPath = Join-Path $repoRoot "app/version.json"
$manifest = Get-Content $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$ver = $manifest.version
$desktopVer = if ($manifest.desktopVersion) { $manifest.desktopVersion } else { $ver }
Write-Host "版本：轻量版 $ver / 桌面版 $desktopVer（更新接口模式：服务器只放 update/ 配置文件）"

# 2. 准备输出目录 dist/server-release（只含 update/ 接口文件）
$out = Join-Path $repoRoot "dist/server-release"
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $out "update") -Force | Out-Null

# 3. 生成服务器版 version.json：正本原样（下载地址本就指向 Gitee/GitHub，无需重写）
$updateJson = Join-Path $out "update/version.json"
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($updateJson, ($manifest | ConvertTo-Json -Depth 10), $utf8)

# 4. 工具库正本原样拷贝（客户端三层加载的远端覆盖层）
Copy-Item (Join-Path $repoRoot "app/Data/tools.json") (Join-Path $out "update/tools.json")

# 5. 安装包检查（不进服务器，仅提醒挂发行版）
$bundle = Join-Path $repoRoot "desktop/app/src-tauri/target/release/bundle"
$pkg = @()
$pkg += Get-ChildItem (Join-Path $bundle "nsis") -Filter "*.exe" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$pkg += Get-ChildItem (Join-Path $bundle "msi") -Filter "*.msi" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($pkg.Count -gt 0) {
    Write-Host ""
    Write-Host "安装包请上传到 Gitee/GitHub 发行版（不上自有服务器），最新产物："
    foreach ($p in ($pkg | Where-Object { $_ })) {
        Write-Host ("  {0}  {1} KB  → 挂到 Gitee 发行版 desktop-v{2} / GitHub Releases" -f $p.Name, [math]::Round($p.Length/1KB), $desktopVer)
    }
}

# 6. 生成 SHA256 清单，便于上传后校验完整性
$sumFile = Join-Path $out "SHA256SUMS.txt"
$allFiles = Get-ChildItem $out -Recurse -File | Where-Object { $_.FullName -ne $sumFile }
$lines = $allFiles | ForEach-Object {
    $hash = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower()
    $rel = $_.FullName.Substring($out.Length + 1).Replace('\', '/')
    "$hash  $rel"
}
[System.IO.File]::WriteAllLines((Join-Path $out "SHA256SUMS.txt"), $lines, $utf8)

Write-Host ""
Write-Host "已生成 $out ："
Get-ChildItem $out -Recurse -File | ForEach-Object { "  " + $_.FullName.Substring($out.Length + 1) } | Write-Host
Write-Host ""
Write-Host "上传提示（服务器只需 update/ 两个配置文件）："
Write-Host "  scp -r $out/update user@your-server:/path/to/site/update"
Write-Host "  rsync -avz $out/update/ user@your-server:/path/to/site/update/"
Write-Host "上传后校验："
Write-Host "  curl https://update.spacekeeper.cn/update/version.json 应返回上面的清单；curl https://update.spacekeeper.cn/update/tools.json 应返回工具库 JSON"
Write-Host "  客户端下载文件本体走 Gitee/GitHub，无需在服务器上放安装包。"
