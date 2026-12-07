@{
    RootModule        = 'SpaceKeeper.psm1'
    ModuleVersion     = '2.2.0'
    GUID              = 'b8a7c3d4-e5f6-7890-abcd-ef1234567890'
    Author            = 'AI SpaceKeeper contributors'
    CompanyName       = 'AI SpaceKeeper'
    Copyright         = '(c) 2026 AI SpaceKeeper. All rights reserved.'
    Description       = '精细 AI 工具磁盘清理：递归子目录级别扫描 + 智能风险评估（safe/warning/unknown）+ 交互式逐子项决策。支持 Cursor、Windsurf、Trae CN、WorkBuddy、通义灵码、CodeBuddy、OpenCode、DeepSeek、Ollama 等持续收录的主流 AI 工具。'
    PowerShellVersion = '5.1'

    PrivateData = @{
        PSData = @{
            Tags = @('ai', 'cleanup', 'disk', 'cache', 'cursor', 'trae', 'windsurf', 'workbuddy', 'ollama', 'deepseek', 'windows', 'junction', 'migrate')
        }
    }

    FunctionsToExport = @(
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
        'New-LinkFromExisting',
        'Stop-LockProcess',
        'Get-DiskInventory',
        'Get-LinkDiagnosis',
        'Get-RegistryResidue',
        'Clear-RegistryResidue',
        'Update-AIToolDatabase'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
