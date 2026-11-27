# 导出 ThemeDefs 为 JSON（供预览渲染）
$ErrorActionPreference = 'Stop'
$p = "D:\gitee\ai-spaceKeeper\app\GUI\AI-SpaceKeeper-GUI.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$null, [ref]$null)
$assign = $ast.FindAll({
    param($n)
    $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
    $n.Left.Extent.Text -eq '$script:ThemeDefs'
}, $true) | Select-Object -First 1
$ht = Invoke-Expression $assign.Right.Extent.Text

$order = @('deep', 'obsidian', 'aurora', 'daylight',
           'deep_design', 'obsidian_design', 'aurora_design', 'daylight_design')
$arr = @()
foreach ($id in $order) {
    $def = $ht[$id]
    if (-not $def) { continue }
    $o = [ordered]@{ id = $id; name = $def['name'] }
    foreach ($k in $def.Keys) { if ($k -ne 'name') { $o[$k] = $def[$k] } }
    $arr += , $o
}
$arr | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 "D:\gitee\ai-spaceKeeper\design\themes.json"
Write-Output ("DONE " + $arr.Count)