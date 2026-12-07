# SpaceKeeper Module v0.3
# 精细化 AI 工具磁盘清理 — 递归子目录 + 智能评估 + 交互式决策

$scriptRoot = $PSScriptRoot

$privateFile = Join-Path $scriptRoot "Private\Helpers.ps1"
if (Test-Path -LiteralPath $privateFile) { . $privateFile } else { Write-Error "Missing Private\Helpers.ps1"; return }

$publicFile = Join-Path $scriptRoot "Public\Commands.ps1"
if (Test-Path -LiteralPath $publicFile) { . $publicFile } else { Write-Error "Missing Public\Commands.ps1"; return }

Export-ModuleMember -Function @(
    'Get-AIToolDatabase',
    'Get-AICommonSkills',
    'Get-AIToolList',
    'Scan-AIToolStorage',
    'Clear-AIToolCache',
    'Get-AIToolInsight',
    'Get-AIToolTransferPlan',
    'Get-FileLockProcesses',
    'Get-PathLinkage',
    'Move-ToLinkedLocation',
    'Restore-TransferredDirectory',
    'Stop-LockProcess',
    'Get-DiskInventory',
    'Get-LinkDiagnosis',
    'Get-RegistryResidue',
    'Clear-RegistryResidue',
    'Update-AIToolDatabase'
)
