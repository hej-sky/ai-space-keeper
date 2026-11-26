function Get-AIToolTransferPlan {
    <#
    .SYNOPSIS
    返回某个 AI 工具「整个应用目录」的转移方案

    .DESCRIPTION
    返回 movable（是否可转移）、roots（可转移的数据根目录）、blocked（不可转移目录及原因）、
    reason（整体不可转移的原因）。GUI 用它决定是否显示「转移」按钮以及标注文案。

    .PARAMETER ToolId 工具 id（如 workbuddy、trae-cn）
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ToolId)
    return Get-ToolTransferPlan -ToolId $ToolId
}

function Get-AIToolDatabase {
    <#
    .SYNOPSIS
    返回 AI 工具数据库原始数据（供 GUI/脚本使用）
    .PARAMETER ToolId 指定单个工具
    .PARAMETER OnlyInstalled 只返回检测到已安装的
    .OUTPUT PSCustomObject 数组
    #>
    [CmdletBinding()]
    param(
        [string]$ToolId,
        [switch]$OnlyInstalled
    )
    $tools = Get-AIToolData
    if ($ToolId) { $tools = $tools | Where-Object { $_.id -eq $ToolId } }
    $result = foreach ($t in $tools) {
        $installed = Test-ToolInstalled -Tool $t
        [PSCustomObject]@{
            id              = $t.id
            name            = $t.name
            category        = $t.category
            installed       = $installed
            installChecks   = $t.installChecks
            paths           = $t.paths
            officialCleanup = $t.officialCleanup
        }
    }
    if ($OnlyInstalled) { $result = $result | Where-Object { $_.installed } }
    return @($result)
}

function Get-AIToolList {
    <#
    .SYNOPSIS
    列出 AI 工具数据库中的所有条目，以及本机检测到的已安装工具
    #>
    [CmdletBinding()]
    param(
        [switch]$OnlyInstalled,
        [ValidateSet('ai-editor', 'ai-cli', 'ai-chat', 'ai-model-runtime')]
        [string]$Category
    )

    $tools = Get-AIToolData
    if ($Category) { $tools = $tools | Where-Object { $_.category -eq $Category } }

    Write-Host ""
    Write-Divider "AI Tool Database ($($tools.Count) tools)"

    $installed = 0
    foreach ($tool in $tools) {
        $isInstalled = Test-ToolInstalled -Tool $tool
        if ($OnlyInstalled -and -not $isInstalled) { continue }

        $icon = if ($isInstalled) { "[INSTALLED]" } else { "[ missing ] " }
        $color = if ($isInstalled) { 'Green' } else { 'DarkGray' }

        Write-Host "$icon" -NoNewline -ForegroundColor $color
        Write-Host "$($tool.name)" -NoNewline -ForegroundColor White
        Write-Host " ($($tool.id))" -NoNewline -ForegroundColor Gray
        if ($tool.officialCleanup) { Write-Host "  → Official: $($tool.officialCleanup)" -ForegroundColor DarkCyan }
        else { Write-Host "" }

        if ($isInstalled) { $installed++ }
    }

    Write-Host ""
    Write-Host "Detected: $installed / $($tools.Count)" -ForegroundColor Cyan
    Write-Host ""
}

function Get-ItemDetail {
    <#
    .SYNOPSIS
    获取目录下的所有子项（一层），并评估每个是否可清理

    .DESCRIPTION
    这是细化扫描的核心：递归地对每个子目录/文件调用 Invoke-AssessCleanability。
    返回评估后的条目列表。
    #>
    param(
        [Parameter(Mandatory)][string]$ResolvedPath,
        [Parameter(Mandatory)][string]$BaseToolId,
        [Parameter(Mandatory)][string]$PathPurpose,
        [string]$BaseName = "",
        [int]$Depth = 1,
        [int]$MaxDepth = 2
    )

    $items = @()
    if (-not (Test-Path -LiteralPath $ResolvedPath -ErrorAction SilentlyContinue)) { return $items }

    try {
        $children = Get-ChildItem -LiteralPath $ResolvedPath -Force -ErrorAction SilentlyContinue
        if (-not $children) { return $items }

        foreach ($child in $children) {
            $size = if ($child.PSIsContainer) {
                (Get-ChildItem $child.FullName -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            } else { $child.Length }

            $days = Get-DaysSinceModify -LastWriteTime $child.LastWriteTime
            $assessment = Invoke-AssessCleanability `
                -Path $child.FullName -BaseTool $BaseToolId `
                -SubName $child.Name -SizeBytes $size -LastWriteTime $child.LastWriteTime `
                -IsDirectory $child.PSIsContainer

            $item = [PSCustomObject]@{
                path          = $child.FullName
                name          = $child.Name
                type          = if ($child.PSIsContainer) { "DIR" } else { "FILE" }
                sizeBytes     = $size
                sizeHuman     = Format-FileSize $size
                lastWrite     = $child.LastWriteTime
                daysOld       = $days
                toolId        = $BaseToolId
                parentName    = $BaseName
                purpose       = "$PathPurpose > $($child.Name)"
                description   = Get-PathDescription -Name $child.Name -FullPath $child.FullName -IsDirectory $child.PSIsContainer
                relatedTo     = Get-PathAssociation -FullPath $child.FullName -Name $child.Name -IsDirectory $child.PSIsContainer
                assessment    = $assessment.assessment
                confidence    = $assessment.confidence
                reason        = $assessment.reason
                suggestion    = $assessment.suggestion
                riskSort      = Get-RiskSort $assessment.assessment
            }
            $items += $item

            # 递归深入（但只对 DIR，且 MaxDepth 限制）
            if ($Depth -lt $MaxDepth -and $child.PSIsContainer) {
                # 只对 safe 容器递归进去看内容，safe-but-check 不再深入（避免过度展开）
                # unknown / warning / danger 绝对不递归进去
                if ($assessment.assessment -eq 'safe' -and $size -gt 5MB) {
                    $subItems = Get-ItemDetail -ResolvedPath $child.FullName -BaseToolId $BaseToolId `
                        -PathPurpose ($PathPurpose + " > " + $child.Name) -BaseName $child.Name `
                        -Depth ($Depth + 1) -MaxDepth $MaxDepth
                    $items += $subItems
                }
            }
        }
    } catch {
        Write-Warning "Get-ItemDetail failed for $ResolvedPath : $_"
    }

    return $items
}

function Scan-AIToolStorage {
    <#
    .SYNOPSIS
    精细扫描：递归到子目录级别，智能评估每个子项是否可删

    .DESCRIPTION
    对每个已检测到的 AI 工具：
    1. 先扫顶层（直接在 AppData/dotfolder 下）的子目录/文件
    2. 递归进入 safe 或 safe-but-check 的容器目录
    3. 对每个子项调用 Invoke-AssessCleanability 得出评估
    4. 按 riskSort 排序（safe→unknown→danger）后展示

    .PARAMETER ToolId 只扫描指定工具
    .PARAMETER Depth  递归深度（默认 2）
    .PARAMETER JsonOutput 以 JSON 输出

    .EXAMPLE
    Scan-AIToolStorage -ToolId "workbuddy" -Depth 2
    #>
    [CmdletBinding()]
    param(
        [string]$ToolId,
        [int]$Depth = 2,
        [switch]$JsonOutput
    )

    $tools = Get-AIToolData
    if ($ToolId) {
        $tools = $tools | Where-Object { $_.id -eq $ToolId }
        if (-not $tools) { Write-Error "Tool not found: $ToolId"; return }
    }

    $allItems = @()

    foreach ($tool in $tools) {
        if (-not (Test-ToolInstalled -Tool $tool)) { continue }

        if (-not $JsonOutput) {
            Write-Host ""
            Write-Divider "$($tool.name)  ($($tool.id))"
        }

        # 在 tools.json 定义的路径之外，自动发现“项目/工作区/任务/会话”类语义目录，
        # 单独作为容器展示，并反显它关联的项目（如 workspace.json 里的项目路径）
        $pathDefs = @($tool.paths)
        $semanticNames = @(
            @{ dir = 'workspaceStorage'; label = '工作区状态（项目 Workspaces）' },
            @{ dir = 'globalStorage';    label = '插件数据（Extension Data）' },
            @{ dir = 'History';          label = '编辑历史（File History）' },
            @{ dir = 'sessions';         label = '会话记录（Sessions）' },
            @{ dir = 'conversations';    label = '会话记录（Conversations）' },
            @{ dir = 'chats';            label = '聊天记录（Chats）' },
            @{ dir = 'tasks';            label = '任务记录（Tasks）' },
            @{ dir = 'projects';         label = '项目目录（Projects）' },
            @{ dir = 'workspaces';       label = '工作区（Workspaces）' }
        )
        $knownPaths = @{}
        foreach ($pd in $pathDefs) {
            $rp = Resolve-EnvironmentMacros $pd.resolve
            if ($rp) { $knownPaths[$rp.ToLowerInvariant()] = $true }
        }
        foreach ($pd in $pathDefs) {
            $rootPath = Resolve-EnvironmentMacros $pd.resolve
            if (-not $rootPath) { continue }
            if (-not (Test-Path -LiteralPath $rootPath -ErrorAction SilentlyContinue)) { continue }
            foreach ($basePath in @($rootPath, (Join-Path $rootPath 'User'))) {
                foreach ($sn in $semanticNames) {
                    $cand = Join-Path $basePath $sn.dir
                    if (-not (Test-Path -LiteralPath $cand -PathType Container -ErrorAction SilentlyContinue)) { continue }
                    $key = $cand.ToLowerInvariant()
                    if ($knownPaths.ContainsKey($key)) { continue }
                    $knownPaths[$key] = $true
                    $pathDefs += [PSCustomObject]@{
                        name    = $sn.label
                        resolve = $cand
                        risk    = 'warning'
                        note    = '项目/任务/会话类目录，建议只查看，不要整体删除'
                    }
                }
            }
        }

        foreach ($pathDef in $pathDefs) {
            $resolved = Resolve-EnvironmentMacros $pathDef.resolve
            if (-not (Test-Path -LiteralPath $resolved -ErrorAction SilentlyContinue)) { continue }

            $totalSize = Get-PathSize -Path $resolved
            $itemCount = (Get-ChildItem $resolved -Force -ErrorAction SilentlyContinue | Measure-Object).Count

            if (-not $JsonOutput) {
                Write-Host ""
                Write-Divider
                Write-Host "  📦 $($pathDef.name)  [$(Format-FileSize $totalSize)]  ($itemCount items)" -ForegroundColor Cyan
                Write-Host "     📁 $resolved" -ForegroundColor DarkGray
                if ($pathDef.note) { Write-Host "     💡 $($pathDef.note)" -ForegroundColor DarkCyan }
            }

            # 先把 pathDef 自身也加为一个可评估项
            $topAssessment = Invoke-AssessCleanability `
                -Path $resolved -BaseTool $tool.id `
                -SubName (Split-Path $resolved -Leaf) -SizeBytes $totalSize `
                -LastWriteTime (Get-Item -LiteralPath $resolved -ErrorAction SilentlyContinue).LastWriteTime `
                -IsDirectory $true -UserNote $pathDef.note

            $pathDefItem = [PSCustomObject]@{
                path       = $resolved
                name       = (Split-Path $resolved -Leaf)
                type       = "DIR"
                sizeBytes  = $totalSize
                sizeHuman  = Format-FileSize $totalSize
                lastWrite  = (Get-Item -LiteralPath $resolved -ErrorAction SilentlyContinue).LastWriteTime
                daysOld    = Get-DaysSinceModify -LastWriteTime ((Get-Item -LiteralPath $resolved -ErrorAction SilentlyContinue).LastWriteTime)
                toolId     = $tool.id
                parentName = ""
                purpose    = $pathDef.name
                description = Get-PathDescription -Name (Split-Path $resolved -Leaf) -FullPath $resolved -IsDirectory $true
                relatedTo  = $null
                assessment = $pathDef.risk  # 直接用 tools.json 的 risk 作为容器整体评级
                confidence = "high"
                reason     = "容器目录 — $($topAssessment.reason)"
                suggestion = $pathDef.note
                riskSort   = Get-RiskSort $pathDef.risk
            }
            $allItems += $pathDefItem

            # 对 danger 级别的顶层路径只做子项摘要（不再深入）
            if ($pathDef.risk -eq 'danger' -and $totalSize -gt 100MB) {
                if (-not $JsonOutput) { Write-Host "     (顶层 danger 路径，以下为直接子项摘要)" -ForegroundColor DarkGray }
                $children = Get-ChildItem -LiteralPath $resolved -Force -ErrorAction SilentlyContinue | Select-Object -First 20
                foreach ($c in $children) {
                    $s = if ($c.PSIsContainer) { (Get-PathSize -Path $c.FullName) } else { $c.Length }
                    $a = Invoke-AssessCleanability -Path $c.FullName -BaseTool $tool.id `
                        -SubName $c.Name -SizeBytes $s -LastWriteTime $c.LastWriteTime `
                        -IsDirectory $c.PSIsContainer
                    if (-not $JsonOutput) { Show-Assessment -Assessment $a -Name $c.Name -SizeStr (Format-FileSize $s) -PathStr $c.FullName }
                    # 摘要模式下也收集子项，但不再递归
                    $childItem = [PSCustomObject]@{
                        path       = $c.FullName; name = $c.Name; type = if ($c.PSIsContainer) { "DIR" } else { "FILE" }
                        sizeBytes  = $s; sizeHuman = Format-FileSize $s
                        lastWrite  = $c.LastWriteTime
                        daysOld    = Get-DaysSinceModify -LastWriteTime $c.LastWriteTime
                        toolId     = $tool.id; parentName = (Split-Path $resolved -Leaf)
                        purpose    = "$($pathDef.name) > $($c.Name)"
                        description = Get-PathDescription -Name $c.Name -FullPath $c.FullName -IsDirectory $c.PSIsContainer
                        relatedTo  = Get-PathAssociation -FullPath $c.FullName -Name $c.Name -IsDirectory $c.PSIsContainer
                        assessment = $a.assessment; confidence = $a.confidence
                        reason     = $a.reason; suggestion = $a.suggestion
                        riskSort   = Get-RiskSort $a.assessment
                    }
                    $allItems += $childItem
                }
                continue
            }

            # 取这个路径容器下的子项（递归 Depth 层）
            $subItems = Get-ItemDetail -ResolvedPath $resolved -BaseToolId $tool.id `
                -PathPurpose $pathDef.name -BaseName ($pathDef.name) -Depth 1 -MaxDepth $Depth

            if (-not $subItems) {
                if (-not $JsonOutput) { Write-Host "     (空或不可访问)" -ForegroundColor DarkGray }
                continue
            }

            # 过滤 + 排序 + 只显示 top 15
            if (-not $JsonOutput) {
                $shown = 0
                foreach ($item in ($subItems | Sort-Object riskSort, sizeBytes -Descending)) {
                    if ($item.type -eq "FILE" -and $item.sizeBytes -lt 100KB) { continue }
                    if ($shown -ge 15) {
                        $remaining = ($subItems | Where-Object { $_.sizeBytes -ge 100KB }).Count - $shown
                        Write-Host "  ... and $remaining more items (skipped)" -ForegroundColor DarkGray
                        break
                    }
                    Show-Assessment -Assessment ([PSCustomObject]@{ assessment=$item.assessment; confidence=$item.confidence; reason=$item.reason; suggestion=$item.suggestion }) `
                        -Name $item.name -SizeStr $item.sizeHuman -PathStr $item.path
                    $shown++
                }
            }

            $allItems += $subItems
        }
    }

    # 汇总（只在非 JSON 模式下显示）
    if (-not $JsonOutput) {
        $safeSize = ($allItems | Where-Object { $_.assessment -eq 'safe' } | Measure-Object sizeBytes -Sum).Sum
        $safeButSize = ($allItems | Where-Object { $_.assessment -eq 'safe-but-check' } | Measure-Object sizeBytes -Sum).Sum
        $warnSize = ($allItems | Where-Object { $_.assessment -eq 'warning' } | Measure-Object sizeBytes -Sum).Sum
        $totalSize = ($allItems | Measure-Object sizeBytes -Sum).Sum

        Write-Host ""
        Write-Divider "Assessment Summary"
        Write-Host "  Grand Total : $(Format-FileSize $totalSize)" -ForegroundColor Yellow
        Write-Host "  [OK] Safe   : $(Format-FileSize $safeSize)" -ForegroundColor DarkGreen
        Write-Host "  [OK?] Check : $(Format-FileSize $safeButSize)" -ForegroundColor Yellow
        Write-Host "  [!!] Warn   : $(Format-FileSize $warnSize)" -ForegroundColor DarkYellow
        Write-Host ""
    }

    if ($JsonOutput) { return (@($allItems) | ConvertTo-Json -Depth 3) }
    return $allItems
}

function Clear-AIToolCache {
    <#
    .SYNOPSIS
    交互式精细化清理：让用户对每个子项自己决定 Y/S/A (Yes/Skip/All-safe)

    .DESCRIPTION
    流程：
    1. 先做 Scan-AIToolStorage 拿到所有子项评估结果
    2. 对 safe 级别默认勾选（可跳过）
    3. 对 safe-but-check / warning 级别逐个询问
    4. 对 unknown 级别先显示更多信息让用户判断
    5. 对 danger 级别不列入清理候选

    .PARAMETER ToolId 只清理指定工具
    .PARAMETER Mode   interactive(默认) / safe-only(只清 safe 不问) / dry-run
    .PARAMETER Force  跳过所有确认

    .EXAMPLE
    Clear-AIToolCache -Mode dry-run -ToolId "workbuddy"
    Clear-AIToolCache -Mode safe-only
    Clear-AIToolCache -Mode interactive
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$ToolId,
        [ValidateSet('interactive', 'safe-only', 'dry-run')]
        [string]$Mode = 'interactive',
        [switch]$Force,
        [switch]$Permanent,
        [int]$Depth = 2
    )

    Write-Host ""
    Write-Host "══════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "  AI SpaceKeeper v0.3 — Smart Cleanup Mode: $Mode" -ForegroundColor Cyan
    Write-Host "══════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""

    # 第一步：精细扫描
    Write-Host "Phase 1/3: Scanning..." -ForegroundColor Cyan
    $items = Scan-AIToolStorage -ToolId $ToolId -Depth $Depth

    if (-not $items) {
        Write-Host "No AI tool data detected. Installed AI apps may not have data yet." -ForegroundColor Green
        return
    }

    # 第二步：构建清理候选列表
    $candidates = @()  # { path, name, size, assessment, decision }

    Write-Host ""
    Write-Host "Phase 2/3: Deciding what to clean" -ForegroundColor Cyan
    Write-Host ""

    # 预筛选：danger 级别直接排除
    $processable = $items | Where-Object { $_.assessment -ne 'danger' } | Sort-Object toolId, riskSort, sizeBytes -Descending

    foreach ($item in $processable) {
        $decided = $false
        $decision = ""

        switch ($item.assessment) {
            'safe' {
                # safe 级别：safe-only / force / dry-run 模式下直接选 yes
                if ($Mode -eq 'safe-only' -or $Mode -eq 'dry-run' -or $Force) {
                    $decision = "YES"
                    $decided = $true
                } elseif ($Mode -eq 'interactive') {
                    Write-Host "[OK] " -NoNewline -ForegroundColor DarkGreen
                    Write-Host "$($item.sizeHuman)  $($item.toolId)/$($item.name)" -NoNewline -ForegroundColor Gray
                    Write-Host "  — $($item.reason)" -ForegroundColor DarkGray
                    $answer = Read-Host "  Delete this safe item? [Y/n]"
                    if ($answer -match '^[Yy]?$') { $decision = "YES" } else { $decision = "SKIP" }
                    $decided = $true
                }
            }

            'safe-but-check' {
                if ($Mode -eq 'safe-only') {
                    $decision = "SKIP"
                    $decided = $true
                } elseif ($Mode -eq 'dry-run' -or $Force) {
                    $decision = "ASK_USER"  # dry-run 也应该问一下
                    $decided = $false
                } else {
                    Write-Host "[OK?]" -NoNewline -ForegroundColor Yellow
                    Write-Host "$($item.sizeHuman)  $($item.toolId)/$($item.name)" -NoNewline -ForegroundColor Gray
                    Write-Host "  — $($item.reason)" -ForegroundColor DarkGray
                    Write-Host "      ⓘ Suggestion: $($item.suggestion)" -ForegroundColor DarkCyan
                    $answer = Read-Host "  Delete? [Y]es / [S]kip / [R]eview file listing"
                    if ($answer -match '^[Yy]$') { $decision = "YES" }
                    elseif ($answer -match '^[Rr]$') {
                        Write-Host "      Contents:" -ForegroundColor DarkGray
                        Get-ChildItem $item.path -Force -ErrorAction SilentlyContinue | Select-Object -First 10 | ForEach-Object {
                            Write-Host "        - $($_.Name) ($(Format-FileSize $_.Length))  $($_.LastWriteTime.ToString('yyyy-MM-dd'))" -ForegroundColor DarkGray
                        }
                        $answer2 = Read-Host "      Now decide: Delete? [Y]es / [S]kip"
                        if ($answer2 -match '^[Yy]$') { $decision = "YES" } else { $decision = "SKIP" }
                    }
                    else { $decision = "SKIP" }
                    $decided = $true
                }
            }

            'warning' {
                if ($Mode -eq 'safe-only' -or $Mode -eq 'dry-run') {
                    $decision = "SKIP"
                    $decided = $true
                } elseif ($Mode -eq 'interactive' -or $Force) {
                    Write-Host "[!!] " -NoNewline -ForegroundColor DarkYellow
                    Write-Host "$($item.sizeHuman)  $($item.toolId)/$($item.name)" -NoNewline -ForegroundColor Gray
                    Write-Host "  — $($item.reason)" -ForegroundColor DarkGray
                    Write-Host "      ⚠️  WARNING: $($item.suggestion)" -ForegroundColor Yellow
                    $answer = Read-Host "  Really delete? [y/N]"
                    if ($answer -match '^[Yy]$') { $decision = "YES" } else { $decision = "SKIP" }
                    $decided = $true
                }
            }

            'unknown' {
                Write-Host "[??] " -NoNewline -ForegroundColor DarkCyan
                Write-Host "$($item.sizeHuman)  $($item.toolId)/$($item.name)" -NoNewline -ForegroundColor Gray
                Write-Host "  — $($item.reason)" -ForegroundColor DarkGray
                Write-Host "      ⓘ Try listing contents:" -ForegroundColor DarkCyan
                Get-ChildItem $item.path -Force -ErrorAction SilentlyContinue | Select-Object -First 8 | ForEach-Object {
                    Write-Host "        - $($_.Name) ($(Format-FileSize $_.Length))  $($_.LastWriteTime.ToString('yyyy-MM-dd'))" -ForegroundColor DarkGray
                }
                $answer = Read-Host "  [Y]es delete / [S]kip / [L]ist more files"
                if ($answer -match '^[Yy]$') { $decision = "YES" }
                elseif ($answer -match '^[Ll]$') {
                    Get-ChildItem $item.path -Recurse -Force -File -ErrorAction SilentlyContinue | Select-Object -First 20 | ForEach-Object {
                        Write-Host "          $($_.FullName)  $(Format-FileSize $_.Length)  $($_.LastWriteTime.ToString('yyyy-MM-dd'))" -ForegroundColor DarkGray
                    }
                    $answer2 = Read-Host "      Now decide: Delete? [Y]es / [S]kip"
                    if ($answer2 -match '^[Yy]$') { $decision = "YES" } else { $decision = "SKIP" }
                }
                else { $decision = "SKIP" }
                $decided = $true
            }
        }

        if ($decided) {
            $candidates += [PSCustomObject]@{
                path       = $item.path
                name       = $item.name
                sizeBytes  = $item.sizeBytes
                sizeHuman  = $item.sizeHuman
                toolId     = $item.toolId
                assessment = $item.assessment
                decision   = $decision
            }
        }
    }

    # 汇总要清理的
    $toDelete = $candidates | Where-Object { $_.decision -eq 'YES' }
    $skipCount = ($candidates | Where-Object { $_.decision -eq 'SKIP' }).Count
    $toDeleteSize = ($toDelete | Measure-Object sizeBytes -Sum).Sum

    Write-Host ""
    Write-Divider "Cleanup Plan"
    Write-Host "  Total candidates : $($candidates.Count)" -ForegroundColor Gray
    Write-Host "  To delete (YES)   : $($toDelete.Count)  → $(Format-FileSize $toDeleteSize)" -ForegroundColor DarkGreen
    Write-Host "  Skipped           : $skipCount" -ForegroundColor Gray
    Write-Host ""

    if ($Mode -eq 'dry-run') {
        Write-Host "══ DRY RUN: 以下将被清理（未实际执行）══" -ForegroundColor Yellow
        foreach ($d in $toDelete) {
            Write-Host "  🗑️  $($d.sizeHuman)  $($d.toolId)/$($d.name)  [$($d.path)]" -ForegroundColor DarkGray
        }
        Write-Host ""
        Write-Host "加 -Mode interactive 可进入交互式决策" -ForegroundColor Cyan
        return
    }

    if (-not $toDelete) {
        Write-Host "Nothing to delete — all items skipped or in danger category." -ForegroundColor Green
        return
    }

    # 第三步：执行清理
    Write-Host ""
    Write-Host "Phase 3/3: Executing cleanup" -ForegroundColor Cyan
    Write-Host ""

    if (-not $Force -and $Mode -eq 'interactive') {
        $confirm = Read-Host "Confirm: delete $($toDelete.Count) items releasing $(Format-FileSize $toDeleteSize)? [y/N]"
        if ($confirm -notmatch '^[Yy]$') {
            Write-Host "Aborted. No files deleted." -ForegroundColor Gray
            return
        }
    }

    $freed = 0; $success = 0; $fail = 0
    foreach ($d in $toDelete) {
        if (-not (Test-Path -LiteralPath $d.path -ErrorAction SilentlyContinue)) {
            Write-Host "  ⊘  Already gone: $($d.name)" -ForegroundColor DarkGray
            continue
        }
        try {
            if ($Permanent) {
                Remove-Item -LiteralPath $d.path -Recurse -Force -ErrorAction Stop
            } else {
                $moved = Remove-ToRecycleBin -Path $d.path
                if (-not $moved) { throw "移入回收站失败（可能在其他磁盘或权限不足）" }
            }
            $freed += $d.sizeBytes; $success++
            Write-OperationLog -Action 'delete' -ToolId $d.toolId -Target $d.path -SizeBytes ([long]$d.sizeBytes) `
                -Result 'ok' -Detail $(if ($Permanent) { '永久删除' } else { '已移入回收站' })
            Write-Host "  ✅ Deleted  $($d.sizeHuman)  $($d.name)" -ForegroundColor DarkGreen
        } catch {
            $fail++
            Write-OperationLog -Action 'delete' -ToolId $d.toolId -Target $d.path -SizeBytes ([long]$d.sizeBytes) `
                -Result 'fail' -Detail "$($_.Exception.Message)"
            Write-Host "  ❌ Failed   $($d.name) — $_" -ForegroundColor DarkRed
        }
    }

    Write-Host ""
    Write-Divider "Done"
    Write-Host "  Success   : $success" -ForegroundColor DarkGreen
    if ($fail) { Write-Host "  Failed    : $fail" -ForegroundColor DarkRed }
    Write-Host "  Released  : $(Format-FileSize $freed)" -ForegroundColor Yellow
    Write-Host ""
}

function Get-AIToolInsight {
    <#
    .SYNOPSIS
    对单个目录/文件做深度分析：判断它到底是做什么的，并预览内容

    .DESCRIPTION
    目录：统计文件构成、子目录、最大文件、识别项目/缓存/日志等用途
    文件：按扩展名判断类型，文本类给出内容预览，二进制给出十六进制头

    .PARAMETER Path 要分析的目录或文件
    .PARAMETER PreviewBytes 文件预览字节数（默认 8KB）

    .EXAMPLE
    Get-AIToolInsight -Path "$env:APPDATA\Trae CN\User\workspaceStorage"

    .EXAMPLE
    (Get-AIToolInsight -Path "C:\x\argv.json").Detail
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$PreviewBytes = 8192
    )

    $sb = New-Object System.Text.StringBuilder
    if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) {
        return [PSCustomObject]@{
            kind    = 'missing'
            summary = '路径不存在或无权访问'
            detail  = "路径：$Path`r`n状态：不存在或无法访问"
        }
    }

    $item = Get-Item -LiteralPath $Path -Force
    $isDir = $item.PSIsContainer
    $desc = Get-PathDescription -Name $item.Name -FullPath $item.FullName -IsDirectory $isDir
    $rel = Get-PathAssociation -FullPath $item.FullName -Name $item.Name -IsDirectory $isDir

    # ---------- 目录分析 ----------
    if ($isDir) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $files = @()
        $subDirs = 0
        $truncated = $false
        try {
            foreach ($f in (Get-ChildItem -LiteralPath $item.FullName -Recurse -Force -ErrorAction SilentlyContinue)) {
                if ($f.PSIsContainer) { $subDirs++; continue }
                $files += $f
                if ($files.Count -ge 20000 -or $sw.Elapsed.TotalSeconds -gt 8) { $truncated = $true; break }
            }
        } catch { }
        $sw.Stop()

        $totalBytes = ($files | Measure-Object Length -Sum).Sum
        if (-not $totalBytes) { $totalBytes = 0 }
        $extGroups = @($files | Group-Object { 
            $e = [System.IO.Path]::GetExtension($_.Name).ToLowerInvariant()
            if (-not $e) { '(无扩展名)' } else { $e }
        } | Sort-Object Count -Descending | Select-Object -First 8)
        $bigFiles = @($files | Sort-Object Length -Descending | Select-Object -First 5)

        $lowerNames = @($files | ForEach-Object { $_.Name.ToLowerInvariant() })
        $lowerDirs = @($subDirs)
        $signals = New-Object System.Collections.ArrayList

        if ($lowerNames -contains 'workspace.json') { [void]$signals.Add('包含 workspace.json（记录项目路径）→ 编辑器工作区状态目录') }
        if ($lowerNames -contains 'entries.json')   { [void]$signals.Add('包含 entries.json（历史索引）→ 本地文件编辑历史') }
        if ($lowerNames -contains 'package.json')   {
            [void]$signals.Add('包含 package.json → Node/前端项目结构')
            if (Test-Path -LiteralPath (Join-Path $item.FullName 'node_modules') -ErrorAction SilentlyContinue) { [void]$signals.Add('同级存在 node_modules → 已安装依赖') }
        }
        if (Test-Path -LiteralPath (Join-Path $item.FullName '.git') -ErrorAction SilentlyContinue) { [void]$signals.Add('包含 .git → Git 版本库') }
        $vsixCount = @($files | Where-Object { $_.Extension -eq '.vsix' }).Count
        if ($vsixCount -gt 0) { [void]$signals.Add("包含 $vsixCount 个 .vsix → 插件安装包缓存") }
        $dllCount = @($files | Where-Object { $_.Extension -in @('.dll', '.exe', '.node') }).Count
        if ($dllCount -gt 0) { [void]$signals.Add("包含 $dllCount 个程序文件（.dll/.exe/.node）→ 程序本体或运行库") }
        $logCount = @($files | Where-Object { $_.Extension -in @('.log', '.jsonl') }).Count
        if ($logCount -gt 0 -and $logCount -ge ($files.Count * 0.6)) { [void]$signals.Add("日志文件占多数（$logCount 个）→ 日志目录") }
        $dbCount = @($files | Where-Object { $_.Extension -in @('.db', '.sqlite', '.sqlite3', '.vscdb') }).Count
        if ($dbCount -gt 0) { [void]$signals.Add("包含 $dbCount 个数据库文件 → 状态/会话数据库目录") }
        $sessionJson = @($files | Where-Object { $_.Name -in @('session.json', 'meta.json', 'index.json') }).Count
        if ($sessionJson -gt 0) { [void]$signals.Add("包含 $sessionJson 个会话元数据文件 → 会话/任务记录") }
        if ($desc) { [void]$signals.Add("名称语义：$desc") }

        # 用途判断
        $guess = '普通数据目录'
        if ($lowerNames -contains 'workspace.json') { $guess = '编辑器工作区状态目录（每个子目录对应一个打开过的项目）' }
        elseif ($lowerNames -contains 'entries.json') { $guess = '本地文件编辑历史目录（每个子目录对应一个文件的历史版本）' }
        elseif ($vsixCount -gt 0) { $guess = '插件安装包缓存目录' }
        elseif ($dllCount -gt 0 -and $dllCount -ge 3) { $guess = '程序本体/运行库目录' }
        elseif ($lowerNames -contains 'package.json') { $guess = 'Node/前端项目目录' }
        elseif ($logCount -gt 0 -and $logCount -ge ($files.Count * 0.6)) { $guess = '日志目录' }
        elseif ($dbCount -gt 0) { $guess = '数据库/状态数据目录' }
        elseif ($sessionJson -gt 0) { $guess = '会话/任务记录目录' }
        elseif ($desc) { $guess = $desc }
        if ($rel) { $guess = "$guess（$rel）" }

        [void]$sb.AppendLine("路径：$($item.FullName)")
        [void]$sb.AppendLine("类型：目录")
        [void]$sb.AppendLine("大小：$(Format-FileSize $totalBytes)   文件：$($files.Count) 个   子目录：$subDirs 个")
        if ($truncated) { [void]$sb.AppendLine("注意：条目过多，统计只覆盖前 20000 个文件或前 8 秒") }
        [void]$sb.AppendLine("最近修改：$($item.LastWriteTime)")
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("判断：$guess")
        if ($signals.Count -gt 0) {
            [void]$sb.AppendLine("")
            [void]$sb.AppendLine("依据：")
            foreach ($s in $signals) { [void]$sb.AppendLine("  · $s") }
        }
        if ($extGroups.Count -gt 0) {
            [void]$sb.AppendLine("")
            [void]$sb.AppendLine("文件构成（按扩展名）：")
            foreach ($g in $extGroups) {
                $gs = ($g.Group | Measure-Object Length -Sum).Sum
                [void]$sb.AppendLine(("  {0,-12} {1,6} 个   {2}" -f $g.Name, $g.Count, (Format-FileSize $gs)))
            }
        }
        if ($bigFiles.Count -gt 0) {
            [void]$sb.AppendLine("")
            [void]$sb.AppendLine("最大的文件：")
            foreach ($b in $bigFiles) {
                [void]$sb.AppendLine(("  {0,10}   {1}" -f (Format-FileSize $b.Length), $b.FullName))
            }
        }

        return [PSCustomObject]@{
            kind    = 'dir'
            summary = $guess
            detail  = $sb.ToString().TrimEnd()
        }
    }

    # ---------- 文件分析 ----------
    $size = $item.Length
    $ext = [System.IO.Path]::GetExtension($item.Name).ToLowerInvariant()
    $textExts = @('.txt', '.log', '.json', '.jsonl', '.md', '.xml', '.yaml', '.yml', '.ini', '.cfg', '.csv',
                  '.ps1', '.psm1', '.js', '.mjs', '.cjs', '.ts', '.cs', '.py', '.go', '.rs', '.java', '.sh', '.bat', '.cmd',
                  '.html', '.htm', '.css', '.sql', '.toml', '.gitignore', '.env')
    $isText = $textExts -contains $ext -or $item.Name -in @('.gitignore', '.npmrc')

    $fileGuess = switch -Regex ($ext) {
        '^\.(db|sqlite3?|vscdb)$' { '数据库文件（可用 SQLite 工具查看表结构）' }
        '^\.(dll|exe|node)$'      { '程序/运行库文件' }
        '^\.vsix$'                { '插件安装包（VSIX）' }
        '^\.(log|jsonl)$'         { '日志文件' }
        '^\.json$'                { 'JSON 数据/配置文件' }
        '^\.(zip|7z|gz|tar|tgz|rar)$' { '压缩包' }
        '^\.(png|jpg|jpeg|gif|webp|ico|svg)$' { '图片文件' }
        '^\.(woff2?|ttf|otf)$'    { '字体文件' }
        default                   { $null }
    }
    if (-not $fileGuess) { $fileGuess = if ($desc) { $desc } else { '普通文件' } }

    [void]$sb.AppendLine("路径：$($item.FullName)")
    [void]$sb.AppendLine("类型：文件")
    [void]$sb.AppendLine("大小：$(Format-FileSize $size)")
    [void]$sb.AppendLine("修改时间：$($item.LastWriteTime)")
    [void]$sb.AppendLine("判断：$fileGuess")
    if ($desc) { [void]$sb.AppendLine("说明：$desc") }
    if ($rel) { [void]$sb.AppendLine("关联：$rel") }
    [void]$sb.AppendLine("")

    if ($isText) {
        try {
            $fs = [System.IO.File]::Open($item.FullName, 'Open', 'Read', 'ReadWrite')
            $buf = New-Object byte[] ([Math]::Min($PreviewBytes, $size))
            $read = 0
            if ($buf.Length -gt 0) { $read = $fs.Read($buf, 0, $buf.Length) }
            $fs.Close()
            $text = [System.Text.Encoding]::UTF8.GetString($buf, 0, $read)
            if ($ext -eq '.json' -and $size -lt 512KB) {
                try { $text = $text | ConvertFrom-Json | ConvertTo-Json -Depth 20 } catch { }
            }
            [void]$sb.AppendLine("内容预览（前 $(Format-FileSize $read)）：")
            [void]$sb.AppendLine("----------------------------------------")
            [void]$sb.AppendLine($text)
            [void]$sb.AppendLine("----------------------------------------")
        } catch {
            [void]$sb.AppendLine("内容预览失败：$($_.Exception.Message)")
        }
    } else {
        try {
            $fs = [System.IO.File]::Open($item.FullName, 'Open', 'Read', 'ReadWrite')
            $buf = New-Object byte[] ([Math]::Min(64, [int]$size))
            if ($buf.Length -gt 0) { [void]$fs.Read($buf, 0, $buf.Length) }
            $fs.Close()
            $hex = ($buf | ForEach-Object { $_.ToString('X2') }) -join ' '
            [void]$sb.AppendLine("二进制文件预览（前 64 字节）：")
            [void]$sb.AppendLine($hex)
            if ($ext -in @('.db', '.sqlite', '.sqlite3', '.vscdb')) {
                [void]$sb.AppendLine("")
                [void]$sb.AppendLine("提示：这是 SQLite 数据库，建议用 DB Browser for SQLite 打开查看")
            }
        } catch {
            [void]$sb.AppendLine("读取失败：$($_.Exception.Message)")
        }
    }

    return [PSCustomObject]@{
        kind    = 'file'
        summary = "$fileGuess（$(Format-FileSize $size)）"
        detail  = $sb.ToString().TrimEnd()
    }
}
