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

function Update-AIToolDatabase {
    <#
    .SYNOPSIS
    检查或应用远端工具库更新（Gitee master 上的 Data/tools.json）
    .DESCRIPTION
    - 默认仅检查：拉取远端工具库，与内置库按 id 对比，返回差异明细；
    - -Apply：重新拉取并校验后写入 Data\remote-tools.json（覆盖层，随扫描合并），
      两者之间远端可能变化，落盘前必须重新校验。
    .OUTPUT PSCustomObject：Status（available/upToDate/error/applied）、
    Added/Removed/Changed（「中文名（id）」数组）、RemoteTotal、CheckedAt、Message
    .NOTES
    差异比较基于 ConvertTo-Json 序列化字符串，字段顺序不同可能产生无害的「变更」误报，
    用户确认后应用即可，不影响数据安全。
    #>
    [CmdletBinding()]
    param([switch]$Apply)
    $checkedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    # 主备双源：自建服务器优先，Gitee raw 回退（与桌面版 update/tool_db 同构）
    $urls = @(
        'https://update.spacekeeper.cn/update/tools.json',
        'https://gitee.com/hejsky/ai-space-keeper/raw/master/app/Data/tools.json'
    )
    $errObj = { param($m) [pscustomobject]@{ Status = 'error'; Added = @(); Removed = @(); Changed = @(); RemoteTotal = 0; CheckedAt = $checkedAt; Message = $m } }

    $raw = $null; $lastErr = $null
    foreach ($u in $urls) {
        try {
            $resp = Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 8 -Headers @{ 'User-Agent' = 'AI-SpaceKeeper/2.2 (+https://gitee.com/hejsky/ai-space-keeper)' }
            $raw = [string]$resp.Content
            break
        } catch { $lastErr = $_ }
    }
    if (-not $raw) {
        return & $errObj "网络不可用，无法检查工具库更新：$($lastErr.Exception.Message)"
    }
    $raw = $raw.TrimStart([char]0xFEFF).Trim()
    try { $remoteDoc = $raw | ConvertFrom-Json } catch { return & $errObj "远端工具库格式异常，已放弃本次更新" }
    $rTools = @($remoteDoc.tools)
    if ($rTools.Count -eq 0 -or $rTools.Count -gt 100) { return & $errObj "远端工具库内容异常（工具数量 $($rTools.Count)）" }
    foreach ($t in $rTools) {
        if (-not $t.id -or -not $t.name) { return & $errObj "远端工具库存在缺少 id 或名称的工具定义" }
    }

    if ($Apply) {
        $dest = Join-Path $PSScriptRoot "..\Data\remote-tools.json"
        try {
            [System.IO.File]::WriteAllText($dest, $raw, (New-Object System.Text.UTF8Encoding($false)))
        } catch {
            return & $errObj "写入工具库失败：$($_.Exception.Message)"
        }
        return [pscustomobject]@{ Status = 'applied'; Added = @(); Removed = @(); Changed = @(); RemoteTotal = $rTools.Count; CheckedAt = $checkedAt; Message = $null }
    }

    # 与内置库 diff
    $bTools = @()
    try {
        $bDoc = (Get-Content -LiteralPath (Join-Path $PSScriptRoot "..\Data\tools.json") -Raw -Encoding UTF8) | ConvertFrom-Json
        $bTools = @($bDoc.tools)
    } catch { }
    $added = @(); $removed = @(); $changed = @()
    foreach ($rt in $rTools) {
        $b = $bTools | Where-Object { $_.id -eq $rt.id } | Select-Object -First 1
        if (-not $b) {
            $added += ("{0}（{1}）" -f $rt.name, $rt.id)
            continue
        }
        $bj = ($b | ConvertTo-Json -Depth 12 -Compress)
        $rj = ($rt | ConvertTo-Json -Depth 12 -Compress)
        if ($bj -ne $rj) { $changed += ("{0}（{1}）" -f $rt.name, $rt.id) }
    }
    foreach ($b in $bTools) {
        if (-not ($rTools | Where-Object { $_.id -eq $b.id })) {
            $removed += ("{0}（{1}）" -f $b.name, $b.id)
        }
    }
    if (-not $added -and -not $removed -and -not $changed) {
        return [pscustomobject]@{ Status = 'upToDate'; Added = @(); Removed = @(); Changed = @(); RemoteTotal = $rTools.Count; CheckedAt = $checkedAt; Message = $null }
    }
    return [pscustomobject]@{ Status = 'available'; Added = $added; Removed = $removed; Changed = $changed; RemoteTotal = $rTools.Count; CheckedAt = $checkedAt; Message = $null }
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
            rulesFiles      = $t.rulesFiles
            skillTips       = $t.skillTips
            relatedLinks    = $t.relatedLinks
        }
    }
    if ($OnlyInstalled) { $result = $result | Where-Object { $_.installed } }
    return @($result)
}

function Get-AICommonSkills {
    <#
    .SYNOPSIS
    返回常用 Skill 推荐清单（tools.json 顶层 commonSkills；远端覆盖层整表替换）
    .DESCRIPTION
    条目字段：name / intro / kind（builtin/link）/ target（builtin 为本地 skills 子目录名，link 为下载地址）。
    .OUTPUT PSCustomObject：Skills（条目数组）、Error（中文错误说明或 $null）
    #>
    [CmdletBinding()]
    param()
    return Get-CommonSkills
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

        # 临时目录（tools.json 的 tempPaths）：归类为「临时文件」，风险缺省 safe-but-check
        # 与 paths 去重，避免同一目录扫两次（新版 Rust 侧逻辑保持一致）
        $tempSeen = @{}
        foreach ($pd in $pathDefs) {
            $rp = Resolve-EnvironmentMacros $pd.resolve
            if ($rp) { $tempSeen[$rp.ToLowerInvariant()] = $true }
        }
        $tempDefs = @()
        if ($tool.PSObject.Properties['tempPaths']) { $tempDefs = @($tool.tempPaths) }
        foreach ($tp in $tempDefs) {
            if (-not $tp) { continue }
            $rp = Resolve-EnvironmentMacros $tp.resolve
            if (-not $rp) { continue }
            $key = $rp.ToLowerInvariant()
            if ($tempSeen.ContainsKey($key)) { continue }
            $tempSeen[$key] = $true
            $pathDefs += [PSCustomObject]@{
                name    = $(if ($tp.name) { [string]$tp.name } else { '临时文件' })
                resolve = [string]$tp.resolve
                risk    = $(if ($tp.risk) { [string]$tp.risk } else { 'safe-but-check' })
                note    = [string]$tp.note
            }
        }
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

function Get-DiskInventory {
    <#
    .SYNOPSIS
    只读盘点本机物理磁盘与分区（字段与新版桌面版的 disk_inventory 一致）

    .DESCRIPTION
    合并 Get-Disk / Get-Partition / Get-Volume 的结果，返回：
      disks[].index / model / sizeBytes / partitionTable / partitions[]
      partitions[].number / letter / fileSystem / sizeBytes / label
      generatedAt（采集时间）

    约定：
      · 纯只读——不调用 Set-Partition / diskpart / mountvol，也不写注册表；
      · 无盘符分区的 letter 为空串；分区表不是 GPT/MBR 时填「未知」；
      · 读取失败抛中文错误，绝不返回伪造数据。

    .EXAMPLE
    (Get-DiskInventory).disks
    #>
    [CmdletBinding()]
    param()

    foreach ($cmd in @('Get-Disk', 'Get-Partition', 'Get-Volume')) {
        if (-not (Get-Command -Name $cmd -ErrorAction SilentlyContinue)) {
            throw "读取磁盘信息失败：系统缺少 $cmd 命令（需要 Windows 8 / Server 2012 及以上）"
        }
    }

    $diskRows = @()
    try {
        $diskRows = @(Get-Disk -ErrorAction Stop)
    } catch {
        throw "读取磁盘信息失败：$($_.Exception.Message)"
    }
    if ($diskRows.Count -eq 0) {
        throw "读取磁盘信息失败：未读取到任何磁盘，请确认系统支持 Get-Disk"
    }

    # 分区读不到不算致命：至少还能列出磁盘本体
    $partRows = @()
    try { $partRows = @(Get-Partition -ErrorAction Stop) } catch { $partRows = @() }

    # 文件系统与卷标来自 Get-Volume，按盘符索引补齐（无盘符的卷无法归属，直接跳过）
    $volumes = @{}
    try {
        foreach ($v in @(Get-Volume -ErrorAction Stop)) {
            $vLetter = if ($v.DriveLetter) { "$($v.DriveLetter)".Trim().ToUpperInvariant() } else { '' }
            if (-not $vLetter) { continue }
            $volumes[$vLetter] = @{
                fileSystem = if ($v.FileSystem) { "$($v.FileSystem)".Trim() } else { '' }
                label      = if ($v.FileSystemLabel) { "$($v.FileSystemLabel)".Trim() } else { '' }
            }
        }
    } catch { }

    # 分区按磁盘号归组
    $byDisk = @{}
    foreach ($p in $partRows) {
        $diskNo = [int]$p.DiskNumber
        $pLetter = if ($p.DriveLetter) { "$($p.DriveLetter)".Trim().ToUpperInvariant() } else { '' }
        $vol = @{ fileSystem = ''; label = '' }
        if ($pLetter -and $volumes.ContainsKey($pLetter)) { $vol = $volumes[$pLetter] }
        if (-not $byDisk.ContainsKey($diskNo)) { $byDisk[$diskNo] = New-Object System.Collections.ArrayList }
        [void]$byDisk[$diskNo].Add([PSCustomObject]@{
            number     = [int]$p.PartitionNumber
            letter     = $pLetter
            fileSystem = [string]$vol.fileSystem
            sizeBytes  = [long]$p.Size
            label      = [string]$vol.label
        })
    }

    $disks = @()
    foreach ($d in ($diskRows | Sort-Object Number)) {
        $diskNo = [int]$d.Number

        $model = if ($d.Model) { "$($d.Model)".Trim() } else { '' }
        if (-not $model) { $model = '未知磁盘' }

        # PartitionStyle 枚举转成界面文案：只认 GPT / MBR，其余一律「未知」
        $style = if ($d.PartitionStyle) { "$($d.PartitionStyle)".Trim().ToUpperInvariant() } else { '' }
        $table = '未知'
        if ($style -eq 'GPT') { $table = 'GPT' } elseif ($style -eq 'MBR') { $table = 'MBR' }

        $parts = @()
        if ($byDisk.ContainsKey($diskNo)) { $parts = @($byDisk[$diskNo] | Sort-Object number) }

        $disks += [PSCustomObject]@{
            index          = $diskNo
            model          = $model
            sizeBytes      = [long]$d.Size
            partitionTable = $table
            partitions     = @($parts)
        }
    }

    return [PSCustomObject]@{
        disks       = @($disks)
        generatedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
}

function Get-LinkDiagnosis {
    <#
    .SYNOPSIS
    只读体检：从操作记录恢复空间搬家的目录联接，并判定当前健康状态

    .DESCRIPTION
    只读 <AppRoot>\logs\operations.jsonl，不写日志、不动任何目录：
      1. 从「搬家 / 建链」记录还原出原位置与目标目录（兼容新版的中文 action 与旧版的 move/link）；
      2. 同一原位置以最后一条为准，「还原 / restore」之后的记录视为已解除、不再列出；
      3. 逐条判定状态：
           ok            目录联接正常，目标目录可访问
           linkMissing   原位置已不存在
           notLink       原位置存在但不是 ReparsePoint（目录联接）
           targetMissing 是联接，但联接目标不可达（盘符变化 / 目标目录丢失）
    日志不存在时返回空数组，不报错。

    .PARAMETER LogPath 自定义操作记录路径（默认 <AppRoot>\logs\operations.jsonl，便于单测）

    .OUTPUT
    PSCustomObject 数组：linkPath / targetPath / status / detail / movedAt

    .EXAMPLE
    Get-LinkDiagnosis | Where-Object { $_.status -ne 'ok' }
    #>
    [CmdletBinding()]
    param([string]$LogPath = '')

    if (-not $LogPath) {
        # 注意：旧版日志在 <AppRoot>\logs（与 GUI 的 Add-OpLog 一致），不是应用数据目录
        $LogPath = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'logs') 'operations.jsonl'
    }
    if (-not (Test-Path -LiteralPath $LogPath -PathType Leaf)) { return @() }

    try {
        $lines = @(Get-Content -LiteralPath $LogPath -Encoding UTF8 -ErrorAction Stop)
    } catch {
        throw "读取操作记录失败：$($_.Exception.Message)"
    }

    # 从 detail 文案里截取路径：prefix 之后、suffix 之前（suffix 为空表示取到结尾）
    $takePath = {
        param($detail, $prefix, $suffix)
        $text = "$detail"
        if (-not $text) { return $null }
        $i = $text.IndexOf($prefix, [System.StringComparison]::Ordinal)
        if ($i -lt 0) { return $null }
        $rest = $text.Substring($i + $prefix.Length)
        if ($suffix) {
            $j = $rest.IndexOf($suffix, [System.StringComparison]::Ordinal)
            if ($j -ge 0) { $rest = $rest.Substring(0, $j) }
        }
        $rest = $rest.Trim()
        if (-not $rest) { return $null }
        return $rest
    }

    # 按原位置归集：order 保存先后顺序，index 记录每个原位置在 order 里的下标
    $order = New-Object System.Collections.ArrayList
    $index = @{}
    foreach ($line in $lines) {
        $text = "$line".Trim().TrimStart([char]0xFEFF)
        if (-not $text) { continue }
        $e = $null
        try { $e = $text | ConvertFrom-Json -ErrorAction Stop } catch { continue }   # 坏行一律跳过
        if (-not $e) { continue }

        $link = "$($e.target)".Trim().Trim('"')
        if (-not $link) { continue }
        $key = $link.TrimEnd('\', '/').ToLowerInvariant()

        $action = "$($e.action)".Trim()
        $target = $null
        $resolved = $false
        switch ($action) {
            '搬家' { $target = & $takePath $e.detail '已搬到 ' '（原路径保留目录联接）' }
            'move' { $target = & $takePath $e.detail '已转移到 ' '（原路径保留目录联接）' }
            '建链' { $target = & $takePath $e.detail '原路径已指向 ' '' }
            'link' { $target = & $takePath $e.detail '原路径已指向 ' '' }
            '还原' { $resolved = $true }
            'restore' { $resolved = $true }
        }
        if (-not $resolved -and -not $target) { continue }   # 清理等无关记录，或失败记录（detail 是错误文案）

        $rec = @{
            link     = $link
            target   = $target
            time     = "$($e.time)"
            resolved = $resolved
        }
        if ($index.ContainsKey($key)) {
            $order[$index[$key]] = $rec
        } else {
            $index[$key] = $order.Count
            [void]$order.Add($rec)
        }
    }

    $result = @()
    foreach ($rec in $order) {
        if ($rec.resolved) { continue }   # 已还原，不再体检

        $link = [string]$rec.link
        $target = [string]$rec.target
        $status = 'ok'
        $detail = ''

        $item = $null
        try { $item = Get-Item -LiteralPath $link -Force -ErrorAction Stop } catch { $item = $null }

        if (-not $item) {
            $status = 'linkMissing'
            $detail = '原位置已不存在，可能被删除'
        } elseif (-not ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
            $status = 'notLink'
            $detail = '原位置已不是目录联接，可能是被覆盖或已还原'
        } else {
            # 联接实际指向（读不到时才退回日志里记的目标）
            $real = ''
            try { if ($item.Target) { $real = "$($item.Target)".TrimEnd('\') } } catch { }
            if (-not $real) { $real = $target }
            $target = $real
            if ($real -and (Test-Path -LiteralPath $real -PathType Container -ErrorAction SilentlyContinue)) {
                $status = 'ok'
                $detail = '目录联接正常，目标目录可访问'
            } else {
                $status = 'targetMissing'
                $detail = "联接目标不可访问，盘符可能已变化：$real"
            }
        }

        $result += [PSCustomObject]@{
            linkPath   = $link
            targetPath = $target
            status     = $status
            detail     = $detail
            movedAt    = [string]$rec.time
        }
    }

    return @($result)
}

function ConvertTo-ToolNameKey {
    <#
    .SYNOPSIS
    把工具名 / 注册表 DisplayName 归一成用于匹配的键（供注册表残留扫描与清理使用）

    .DESCRIPTION
    统一做四件事，让「WorkBuddy 5.12.1」和工具库里的「WorkBuddy」、「TRAE CN (User)」
    和「Trae CN (国内版)」能对上：
      · 转小写；
      · 去掉括号里的说明（(国内版)、(User)、(CLI)…）；
      · 去掉版本号（5.12.1、v3.4 …）；
      · 去掉空白与连接符，以及「桌面客户端 / 桌面版 / 客户端」这类描述后缀。
    名字里带「/」的（如「Qoder / QoderWork」）拆成多个别名，逐个返回。

    .PARAMETER Name 工具名或注册表 DisplayName

    .OUTPUT 归一后的字符串数组（可能含多个别名，可能为空数组）
    #>
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return @() }

    $s = $Name.Trim().ToLowerInvariant()
    $s = [regex]::Replace($s, '[\(（][^\)）]*[\)）]', ' ')              # 括号说明
    $s = [regex]::Replace($s, 'v?\d+(\.\d+)+', ' ')                    # 版本号
    $s = [regex]::Replace($s, '(桌面客户端|桌面版|客户端)\s*$', ' ')     # 中文描述后缀
    $s = [regex]::Replace($s, '[\s_\-]+', '')                          # 空白与连接符

    $keys = @()
    foreach ($part in ($s -split '/')) {
        $part = $part.Trim()
        if ($part -and ($keys -notcontains $part)) { $keys += $part }
    }
    return @($keys)
}

function Get-RegistryResidue {
    <#
    .SYNOPSIS
    只读扫描：找出「程序已卸载、注册表卸载项还留着」的 AI 工具残留

    .DESCRIPTION
    扫描范围**仅限**三处卸载项（其它注册表位置一律不读）：
      · HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall
      · HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall
      · HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall

    判定规则（两条同时成立才算残留）：
      1. DisplayName 能匹配工具库（tools.json / custom-tools.json）里的某个工具名，
         忽略大小写、空格与版本号后缀；不在白名单的注册表项一律忽略；
      2. 该工具被 Test-ToolInstalled 判定为**未安装**。

    注意：不能用 InstallLocation 是否为空来判定——实测 WorkBuddy 的 InstallLocation 就是空的，
    那样会把正常安装的软件误判成残留。

    .OUTPUT
    PSCustomObject 数组：keyPath（HKEY_LOCAL_MACHINE\... 形式）/ displayName / version / publisher / toolId

    .EXAMPLE
    Get-RegistryResidue | Format-Table displayName, toolId, keyPath
    #>
    [CmdletBinding()]
    param()

    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    )

    # 工具库白名单：归一后的名字 → 工具 id；同时留一份 id → 工具定义，供安装检测用
    $aliasMap = @{}
    $toolMap = @{}
    foreach ($tool in @(Get-AIToolData)) {
        if (-not $tool -or -not $tool.id) { continue }
        $toolMap["$($tool.id)"] = $tool
        foreach ($alias in @(ConvertTo-ToolNameKey -Name "$($tool.name)")) {
            if ($alias -and -not $aliasMap.ContainsKey($alias)) { $aliasMap[$alias] = [string]$tool.id }
        }
    }
    if ($aliasMap.Count -eq 0) { return @() }   # 工具库读不到就什么都不报，绝不瞎猜

    $installedCache = @{}
    $seen = @{}
    $result = @()

    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root -PathType Container -ErrorAction SilentlyContinue)) { continue }
        $children = @()
        try { $children = @(Get-ChildItem -LiteralPath $root -ErrorAction Stop) } catch { continue }

        foreach ($child in $children) {
            $props = $null
            try { $props = Get-ItemProperty -LiteralPath $child.PSPath -ErrorAction Stop } catch { continue }
            if (-not $props) { continue }

            $displayName = if ($props.DisplayName) { "$($props.DisplayName)".Trim() } else { '' }
            if (-not $displayName) { continue }

            # 先过白名单：对不上工具库的注册表项，后面一个字段都不读
            $toolId = $null
            foreach ($key in @(ConvertTo-ToolNameKey -Name $displayName)) {
                if ($aliasMap.ContainsKey($key)) { $toolId = $aliasMap[$key]; break }
            }
            if (-not $toolId) { continue }

            # 工具仍装着 → 注册表项是正常记录，不是残留
            if (-not $installedCache.ContainsKey($toolId)) {
                $installedCache[$toolId] = if ($toolMap.ContainsKey($toolId)) { [bool](Test-ToolInstalled -Tool $toolMap[$toolId]) } else { $false }
            }
            if ($installedCache[$toolId]) { continue }

            # 去掉 PowerShell 的 Microsoft.PowerShell.Core\Registry:: 前缀，统一成 reg.exe 认的写法
            $keyPath = ("$($child.PSPath)" -replace '^Microsoft\.PowerShell\.Core\\Registry::', '')
            if (-not $keyPath -or $seen.ContainsKey($keyPath)) { continue }
            $seen[$keyPath] = $true

            $result += [PSCustomObject]@{
                keyPath     = $keyPath
                displayName = $displayName
                version     = if ($props.DisplayVersion) { "$($props.DisplayVersion)".Trim() } else { '' }
                publisher   = if ($props.Publisher) { "$($props.Publisher)".Trim() } else { '' }
                toolId      = $toolId
            }
        }
    }

    return @($result | Sort-Object displayName)
}

function Clear-RegistryResidue {
    <#
    .SYNOPSIS
    先备份再删除「注册表残留」卸载项（整键删除，不做值级操作）

    .DESCRIPTION
    安全策略：
      · 只接受 HKLM/HKCU 下 ...\CurrentVersion\Uninstall\<子键> 形式的键，其它路径一律拒绝；
      · 删除前用 reg export 把整键备份到 <AppRoot>\backups\registry\<时间戳>-<安全化键名>.reg；
        备份失败（或备份文件为空）就跳过该键，绝不裸删；
      · 删除用 reg delete /f，删前再核对一次「仍在当前残留清单里」，工具已重新安装的键不删；
      · HKLM 项需要管理员权限，失败时明确提示「需要以管理员身份运行才能清理 HKLM 项」；
      · 每个键都写一条操作记录（action = 注册表清理，detail 含备份路径）。

    注意：注册表删除无法用回收站还原，只能靠上面导出的 .reg 备份恢复。

    .PARAMETER Keys 要清理的注册表键（HKEY_LOCAL_MACHINE\... 形式，取自 Get-RegistryResidue 的 keyPath）

    .OUTPUT
    PSCustomObject：removed（成功数）/ failed（失败或跳过数）/ backupDir（备份目录）/ details（逐条中文说明）

    .EXAMPLE
    $r = Get-RegistryResidue
    Clear-RegistryResidue -Keys @($r | ForEach-Object { $_.keyPath })
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Keys
    )

    # 允许删除的键：只认卸载项子键（Uninstall 下必须还有且只有一层子键）
    $allowedPattern = '^HKEY_(LOCAL_MACHINE|CURRENT_USER)\\SOFTWARE\\(WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\Uninstall\\[^\\]+$'

    $appRoot = if ($script:AppRoot) { [string]$script:AppRoot } else { Split-Path $PSScriptRoot -Parent }
    $backupDir = Join-Path (Join-Path $appRoot 'backups') 'registry'
    $backupReady = $true
    if (-not (Test-Path -LiteralPath $backupDir -PathType Container -ErrorAction SilentlyContinue)) {
        try { New-Item -ItemType Directory -Path $backupDir -Force -ErrorAction Stop | Out-Null }
        catch { $backupReady = $false }
    }

    # 当前残留清单：只有清单里的键才允许删，防止传进来别的路径
    $residue = @{}
    try {
        foreach ($r in @(Get-RegistryResidue)) { $residue["$($r.keyPath)"] = $r }
    } catch { }

    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $removed = 0
    $failed = 0
    $handled = @{}
    $details = New-Object System.Collections.ArrayList

    foreach ($rawKey in @($Keys)) {
        $key = "$rawKey".Trim().TrimEnd('\')
        if (-not $key) { continue }
        if ($handled.ContainsKey($key)) { continue }   # 同一键重复传入只处理一次
        $handled[$key] = $true

        # 1) 路径白名单：不在卸载项里的键直接拒绝
        if ($key -notmatch $allowedPattern) {
            $failed++
            [void]$details.Add("$key — 已拒绝（只允许卸载项 Uninstall 下的子键，其它注册表位置一律不处理）")
            continue
        }

        # 2) 删前核对：仍在当前残留清单里才继续
        $info = $null
        if ($residue.ContainsKey($key)) { $info = $residue[$key] }
        $label = if ($info -and $info.displayName) { "$($info.displayName)" } else { ($key -split '\\')[-1] }

        if (-not (Test-Path -LiteralPath ("Registry::" + $key) -ErrorAction SilentlyContinue)) {
            $failed++
            [void]$details.Add("$label — 已跳过（注册表键已不存在）")
            continue
        }
        if (-not $info) {
            $failed++
            [void]$details.Add("$label — 已跳过（不在当前残留清单里：程序已重新安装或不属于工具库）")
            continue
        }

        # 3) 先备份：文件名 = 时间戳-宿-安全化键名（非法字符换成下划线）
        $hive = if ($key -match '^HKEY_LOCAL_MACHINE') { 'hklm' } else { 'hkcu' }
        $leaf = ($key -split '\\')[-1]
        $safeLeaf = [regex]::Replace($leaf, '[^A-Za-z0-9._-]', '_')
        if ($safeLeaf.Length -gt 48) { $safeLeaf = $safeLeaf.Substring(0, 48) }
        $backupFile = Join-Path $backupDir "$stamp-$hive-$safeLeaf.reg"

        $backed = $false
        if ($backupReady) {
            try {
                & reg.exe export "$key" "$backupFile" /y 2>$null | Out-Null
                if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $backupFile -PathType Leaf)) {
                    $backed = ((Get-Item -LiteralPath $backupFile).Length -gt 0)
                }
            } catch { $backed = $false }
        }
        if (-not $backed) {
            $failed++
            [void]$details.Add("$label — 备份失败，已跳过（未删除）")
            Write-OperationLog -Action '注册表清理' -Target $key -SizeBytes 0 -Result 'fail' `
                -Detail "备份失败，跳过删除：$key" -ToolId "$($info.toolId)"
            continue
        }

        # 4) 整键删除
        $okDelete = $false
        try {
            & reg.exe delete "$key" /f 2>$null | Out-Null
            $okDelete = ($LASTEXITCODE -eq 0)
        } catch { $okDelete = $false }

        $backupName = Split-Path $backupFile -Leaf
        if ($okDelete) {
            $removed++
            [void]$details.Add("$label — 已删除（备份：$backupName）")
            Write-OperationLog -Action '注册表清理' -Target $key -SizeBytes 0 -Result 'ok' `
                -Detail "已删除注册表键（备份：$backupFile）" -ToolId "$($info.toolId)"
        } else {
            $failed++
            $hint = if ($hive -eq 'hklm') { '；需要以管理员身份运行才能清理 HKLM 项' } else { '' }
            [void]$details.Add("$label — 删除失败$hint（备份：$backupName）")
            Write-OperationLog -Action '注册表清理' -Target $key -SizeBytes 0 -Result 'fail' `
                -Detail "删除注册表键失败$hint（备份：$backupFile）" -ToolId "$($info.toolId)"
        }
    }

    return [PSCustomObject]@{
        removed   = $removed
        failed    = $failed
        backupDir = $backupDir
        details   = @($details)
    }
}
