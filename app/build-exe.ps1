# 编译绿色版启动器 AI-SpaceKeeper.exe（无控制台窗口 + 启动画面）
# 依赖系统自带的 .NET Framework 编译器，无需联网、无需安装
param(
    [switch]$x86   # 指定则编译 32 位版本，默认 AnyCPU（64 位系统自动用 x64）
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$src  = Join-Path $root 'GUI\launcher\Launcher.cs'
$out  = Join-Path $root 'AI-SpaceKeeper.exe'

if (-not (Test-Path -LiteralPath $src)) { throw "找不到源文件：$src" }

$csc = @(
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

if (-not $csc) { throw "未找到 csc.exe（需要 .NET Framework 4.x，Windows 10/11 自带）" }

$platform = if ($x86) { 'x86' } else { 'anycpu' }
$fw = Split-Path (Split-Path $csc -Parent) -Parent
$refs = @(
    (Join-Path $fw 'System.dll'),
    (Join-Path $fw 'System.Drawing.dll'),
    (Join-Path $fw 'System.Windows.Forms.dll')
) | Where-Object { Test-Path -LiteralPath $_ }

$cscArgs = @(
    '/nologo', '/target:winexe', "/platform:$platform", '/optimize+',
    "/out:$out", $src
) + ($refs | ForEach-Object { "/reference:$_" })

# 嵌入应用图标（任务栏 / 资源管理器显示）
$ico = Join-Path $root 'AI-SpaceKeeper.ico'
if (Test-Path -LiteralPath $ico) { $cscArgs += "/win32icon:$ico" }
else { Write-Host "提示：未找到 AI-SpaceKeeper.ico，exe 将使用默认图标" -ForegroundColor Yellow }

Write-Host "使用编译器: $csc"
Write-Host "输出: $out ($platform)"
$output = & $csc $cscArgs 2>&1
if ($LASTEXITCODE -ne 0) {
    $output | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    throw "编译失败（exit $LASTEXITCODE）"
}
$output | Where-Object { $_ } | ForEach-Object { Write-Host $_ }

if (-not (Test-Path -LiteralPath $out)) { throw "编译后未生成 exe" }
$fi = Get-Item -LiteralPath $out
Write-Host ("完成：{0}  {1:N0} KB" -f $fi.FullName, ($fi.Length / 1KB)) -ForegroundColor Green
Write-Host "直接双击 AI-SpaceKeeper.exe 即可启动（GUI 目录需与 exe 同级）"
