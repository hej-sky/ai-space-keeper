# 验证 AI-SpaceKeeper-GUI.ps1 的 ThemeDefs：8 款主题、每键均为合法 RGB(0-255)
$ErrorActionPreference = 'Stop'
$p = "D:\gitee\ai-spaceKeeper\app\GUI\AI-SpaceKeeper-GUI.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$null, [ref]$null)
$assign = $ast.FindAll({
    param($n)
    $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
    $n.Left.Extent.Text -eq '$script:ThemeDefs'
}, $true) | Select-Object -First 1

if (-not $assign) { Write-Output "NOT_FOUND"; exit 1 }

$ht = Invoke-Expression $assign.Right.Extent.Text
$ids = @($ht.Keys | Sort-Object)
Write-Output ("主题数: {0}" -f $ht.Count)
Write-Output ("主题ID: {0}" -f ($ids -join ', '))

$err = 0
foreach ($id in $ids) {
    $def = $ht[$id]
    $keys = @($def.Keys | Where-Object { $_ -ne 'name' -and $_ -ne 'DarkTitle' })
    $bad = @()
    foreach ($k in $keys) {
        $v = $def[$k]
        if ($v -isnot [System.Array] -or $v.Count -ne 3 -or @($v | Where-Object { $_ -lt 0 -or $_ -gt 255 }).Count -gt 0) {
            $bad += "$k=$v"
        }
    }
    $line = "  {0,-16} name={1,-20} 键数={2}" -f $id, $def['name'], $keys.Count
    if ($bad.Count -gt 0) { $err += $bad.Count; $line += "  ❌ " + ($bad -join '; ') }
    Write-Output $line
}

# 校验下拉框 themeIds 覆盖全部主题
$raw = Get-Content -Raw $p
$m = [regex]::Match($raw, '\$themeIds\s*=\s*@\(([^)]+)\)')
if ($m.Success) {
    $listed = @($m.Groups[1].Value -split ',' | ForEach-Object { $_.Trim().Trim("'") })
    Write-Output ("themeIds 下拉数量: {0}" -f $listed.Count)
    $missing = @($ids | Where-Object { $listed -notcontains $_ })
    if ($missing.Count -gt 0) { Write-Output ("❌ 未在下拉框中的主题: {0}" -f ($missing -join ', ')); $err++ }
    else { Write-Output "下拉框已覆盖全部主题" }
}

# 运行时：模拟软件内 New-Palette（与主脚本逻辑一致），验证 8 主题均可生成调色板
Add-Type -AssemblyName System.Drawing
function Test-NewPalette($def) {
    $p = @{}
    foreach ($k in $def.Keys) {
        if ($k -eq 'name') { continue }
        $rgb = $def[$k]
        $p[$k] = [System.Drawing.Color]::FromArgb([int]$rgb[0], [int]$rgb[1], [int]$rgb[2])
    }
    return $p
}
Write-Output "--- New-Palette 运行时测试 ---"
foreach ($id in $ids) {
    try {
        $pal = Test-NewPalette $ht[$id]
        Write-Output ("  {0,-16} 键={1} Accent=({2},{3},{4}) Bg=({5},{6},{7})" -f `
            $id, $pal.Count, $pal['Accent'].R, $pal['Accent'].G, $pal['Accent'].B, `
            $pal['Bg'].R, $pal['Bg'].G, $pal['Bg'].B)
    } catch {
        $err++
        Write-Output ("  {0} ❌ {1}" -f $id, $_.Exception.Message)
    }
}

if ($err -eq 0) { Write-Output "RESULT: ALL_VALID" } else { Write-Output "RESULT: FAIL" }