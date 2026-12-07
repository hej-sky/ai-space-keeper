function Resolve-EnvironmentMacros {
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [string]$Path
    )
    process {
        if ([string]::IsNullOrEmpty($Path)) { return $Path }
        $resolved = [regex]::Replace($Path, '%([^%]+)%', {
            param($m)
            $val = [Environment]::GetEnvironmentVariable($m.Groups[1].Value, 'User')
            if (-not $val) { $val = [Environment]::GetEnvironmentVariable($m.Groups[1].Value, 'Machine') }
            if (-not $val) { $val = [Environment]::GetEnvironmentVariable($m.Groups[1].Value, 'Process') }
            if ($val) { $val } else { $m.Value }
        })
        return $resolved
    }
}

function Get-PathSize {
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [string]$Path,
        [bool]$SkipErrors = $true
    )
    process {
        if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return 0 }
        try {
            $item = Get-Item -LiteralPath $Path -ErrorAction Stop
            if ($item.PSIsContainer) {
                $files = Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue
                if ($files) { return ($files | Measure-Object Length -Sum).Sum }
                return 0
            } else { return $item.Length }
        } catch { if (-not $SkipErrors) { Write-Warning $_ }; return 0 }
    }
}

# ============ 路径语义知识库（中文解释 + 关联识别） ============
# 按顺序匹配，越具体的规则越靠前；匹配不到就返回 $null（不强行解释）
$script:PathKnowledgeRules = @(
    @{ p = '^(binaries|binary|bin|resources|node_modules)$';              d = '程序本体/运行库（删除会导致程序无法启动）' },
    @{ p = '^(app|app-[\d\.]+|[\d]+\.[\d]+\.[\d]+)$';                    d = '应用版本目录' },
    @{ p = '^workspacestorage$';                                          d = '各项目工作区状态（每个子目录对应一个打开过的项目）' },
    @{ p = '^globalstorage$';                                             d = '插件全局数据（每个子目录对应一个插件）' },
    @{ p = '^history$';                                                   d = '本地编辑历史（每个子目录对应一个文件的历史版本）' },
    @{ p = '^backups$';                                                   d = '未保存文件的自动备份' },
    @{ p = '^snippets$';                                                  d = '用户代码片段' },
    @{ p = '^(sessions?|conversations?|chats?|threads?)$';                d = '会话记录（聊天历史）' },
    @{ p = '^(tasks?|runs?|jobs?)$';                                      d = '任务运行记录' },
    @{ p = '^(projects?|workspaces?|repos?)$';                            d = '项目/工作区目录' },
    @{ p = '^(extensions?|plugins?)$';                                    d = '已安装插件（删除会丢失插件）' },
    @{ p = '^(skills?|prompts?|rules?)$';                                 d = '技能/提示词定义' },
    @{ p = '^(agents?|mcp)$';                                             d = '智能体/MCP 配置' },
    @{ p = '^(models?|manifests|modelfiles)$';                            d = '模型文件/清单（删除需重新下载）' },
    @{ p = '^blobs?$';                                                    d = '二进制数据块（模型或缓存分片）' },
    @{ p = '^hub$';                                                       d = '模型缓存（Hugging Face 等）' },
    @{ p = '^(caches?|cacheddata|cachedprofilesdata|cachestorage)$';      d = '缓存数据（程序会自动重建）' },
    @{ p = '^code cache$';                                                d = '脚本字节码缓存' },
    @{ p = '^(gpucache|shadercache|gpu cache)$';                          d = 'GPU 着色器缓存' },
    @{ p = '^(local storage|session storage|blob storage|database storage|websql)$'; d = '网页内核本地存储' },
    @{ p = '^(leveldb|indexeddb)$';                                       d = '本地数据库（键值/索引）' },
    @{ p = '^(logs?|log files?)$';                                        d = '运行日志（排查问题用）' },
    @{ p = '^(crashpad|crashes|crashdumps?|minidumps?)$';                 d = '崩溃转储（崩溃时才产生）' },
    @{ p = '^(tmp|temp|temporary)$';                                      d = '临时文件（可随时清理）' },
    @{ p = '^(update|updates|updater|pending)$';                          d = '自动更新缓存/更新程序' },
    @{ p = '^(telemetry|metrics|analytics|usage)$';                       d = '使用统计缓存' },
    @{ p = '^(daemon|ipc|run|sockets?)$';                                 d = '后台服务运行数据' },
    @{ p = '^(service worker|serviceworker)$';                            d = '离线缓存数据' },
    @{ p = '^(js|pycache|__pycache__)$';                                  d = '代码字节码缓存' },
    @{ p = '^\.git$';                                                     d = '版本库元数据' },
    @{ p = '^(user|users)$';                                              d = '用户配置目录' },
    @{ p = '^(state|states|storage)$';                                    d = '运行状态数据' },
    @{ p = '^(workers?|child processes)$';                                d = '后台工作进程数据' }
)

function Get-PathDescription {
    <#
    .SYNOPSIS
    根据目录/文件名称给出中文解释；识别不了返回 $null
    #>
    param([string]$Name, [string]$FullPath, [bool]$IsDirectory)

    if (-not $Name) { return $null }
    $n = $Name.ToLowerInvariant()

    foreach ($rule in $script:PathKnowledgeRules) {
        if ($n -match $rule.p) { return $rule.d }
    }
    # 16 位以上十六进制目录名 = 哈希目录，按父级类型给出更准确的解释
    if ($IsDirectory -and $n -match '^[0-9a-f]{16,}$') {
        $pl = "$(Split-Path (Split-Path $FullPath -Parent) -Leaf)".ToLowerInvariant()
        if ($pl -match '^workspacestorage$') { return '工作区数据（对应一个打开过的项目）' }
        if ($pl -match '^snapshots?$') { return '会话快照（对应一次 AI 对话）' }
        if ($pl -match '^(sessions?|conversations?|chats?|threads?)$') { return '会话数据（对应一次对话）' }
        if ($pl -eq 'history') { return '文件历史版本（对应一个原文件）' }
        return '哈希命名的数据目录（通常对应一个项目或会话）'
    }

    if (-not $IsDirectory) {
        switch -Regex ($n) {
            '^settings\.json$'    { return '应用设置' }
            '^keybindings\.json$' { return '快捷键配置' }
            '^workspace\.json$'   { return '工作区定义（记录对应的项目路径）' }
            '^entries\.json$'     { return '编辑历史索引' }
            '\.vscdb$'            { return '状态数据库（会话、最近项目等）' }
            '\.(db|sqlite3?)$'    { return '数据库文件' }
            '\.(log|jsonl)$'      { return '日志文件' }
            '\.lock$'             { return '锁文件（程序运行时存在）' }
            '\.sock$'             { return '进程通信套接字' }
            '\.backup$'           { return '备份文件' }
            '\.(json|jsonc|ya?ml|toml|ini|cfg)$' { return '配置文件' }
        }
    }
    return $null
}

function ConvertFrom-FileUri {
    param([string]$Uri)
    if (-not $Uri) { return $null }
    $s = $Uri
    if ($s -match '^file:/+') { $s = $s -replace '^file:/+', '' }
    try { $s = [System.Uri]::UnescapeDataString($s) } catch {}
    $s = $s -replace '/', '\'
    if ($s.StartsWith('\')) { $s = $s.Substring(1) }
    return $s
}

function Get-PathAssociation {
    <#
    .SYNOPSIS
    识别“项目 / 工作区 / 任务 / 会话”类目录，返回它关联的对象说明；识别不了返回 $null
    #>
    param([string]$FullPath, [string]$Name, [bool]$IsDirectory)

    try {
        $parentLeaf = (Split-Path (Split-Path $FullPath -Parent) -Leaf)
        $pl = "$parentLeaf".ToLowerInvariant()

        # 工作区目录：workspaceStorage\<hash>\workspace.json 记录了对应项目
        if ($IsDirectory -and $pl -eq 'workspacestorage') {
            $wf = Join-Path $FullPath 'workspace.json'
            if (Test-Path -LiteralPath $wf) {
                $fi = Get-Item -LiteralPath $wf -ErrorAction SilentlyContinue
                if ($fi -and $fi.Length -lt 200KB) {
                    $obj = Get-Content -LiteralPath $wf -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                    $raw = $null
                    foreach ($k in @('folder', 'workspace', 'configuration')) {
                        if ($obj.PSObject.Properties[$k] -and $obj.$k) { $raw = [string]$obj.$k; break }
                    }
                    if ($raw) {
                        $p = ConvertFrom-FileUri $raw
                        if ($p) { return "关联项目：$p" }
                    }
                }
            }
            return $null
        }

        # 编辑历史目录：History\<id>\entries.json 记录了原始文件
        if ($IsDirectory -and $pl -eq 'history') {
            $ef = Join-Path $FullPath 'entries.json'
            if (Test-Path -LiteralPath $ef) {
                $fi = Get-Item -LiteralPath $ef -ErrorAction SilentlyContinue
                if ($fi -and $fi.Length -lt 500KB) {
                    $obj = Get-Content -LiteralPath $ef -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                    if ($obj.PSObject.Properties['resource'] -and $obj.resource) {
                        $p = ConvertFrom-FileUri ([string]$obj.resource)
                        if ($p) { return "原文件：$p" }
                    }
                }
            }
            return $null
        }

        # 插件数据目录：globalStorage\<publisher.extension>
        if ($IsDirectory -and $pl -eq 'globalstorage') {
            if ($Name -match '^[^\.]+\.[^\.]+$') { return "插件「$Name」的数据" }
            return $null
        }

        # 会话/任务目录：尝试从 session.json / meta.json 里读出标题
        if ($IsDirectory -and $pl -match '^(sessions?|conversations?|chats?|threads?|tasks?|runs?)$') {
            foreach ($f in @('session.json', 'meta.json', 'index.json', 'info.json')) {
                $fp = Join-Path $FullPath $f
                if (Test-Path -LiteralPath $fp) {
                    $fi = Get-Item -LiteralPath $fp -ErrorAction SilentlyContinue
                    if ($fi -and $fi.Length -lt 200KB) {
                        $obj = Get-Content -LiteralPath $fp -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                        foreach ($k in @('title', 'name', 'subject', 'summary', 'query')) {
                            if ($obj.PSObject.Properties[$k] -and $obj.$k) { return "关联会话/任务：$([string]$obj.$k)" }
                        }
                    }
                    break
                }
            }
        }
    } catch { }
    return $null
}

function Format-FileSize {
    param([Parameter(Mandatory, ValueFromPipeline)][long]$Bytes)
    process {
        if ($Bytes -eq 0) { return "0 B" }
        $units = @('B', 'KB', 'MB', 'GB', 'TB', 'PB')
        $idx = 0; $val = [double]$Bytes
        while ($val -ge 1024 -and $idx -lt $units.Count - 1) { $val /= 1024; $idx++ }
        if ($idx -eq 0) { return "$([math]::Round($val)) B" }
        return "$([math]::Round($val, 2)) $($units[$idx])"
    }
}

function Get-DaysSinceModify {
    param([DateTime]$LastWriteTime)
    return [math]::Round(((Get-Date) - $LastWriteTime).TotalDays, 0)
}

function Get-AIToolData {
    param([string]$ToolId)
    $jsonPath = Join-Path $PSScriptRoot "..\Data\tools.json"
    if (-not (Test-Path -LiteralPath $jsonPath)) { Write-Error "tools.json not found"; return @() }
    try {
        $data = (Get-Content -LiteralPath $jsonPath -Raw -Encoding UTF8) | ConvertFrom-Json
        $tools = @($data.tools)

        # 合并远端工具库覆盖层（remote-tools.json，由 Update-AIToolDatabase -Apply 写入；
        # 按 id 覆盖内置定义，新工具追加。加载失败静默跳过，回退内置库）
        $remotePath = Join-Path $PSScriptRoot "..\Data\remote-tools.json"
        if (Test-Path -LiteralPath $remotePath) {
            try {
                $remoteData = (Get-Content -LiteralPath $remotePath -Raw -Encoding UTF8) | ConvertFrom-Json
                if ($remoteData.tools) {
                    foreach ($rt in @($remoteData.tools)) {
                        $idx = $null
                        for ($i = 0; $i -lt $tools.Count; $i++) {
                            if ($tools[$i].id -eq $rt.id) { $idx = $i; break }
                        }
                        if ($null -ne $idx) { $tools[$idx] = $rt } else { $tools = @($tools) + @($rt) }
                    }
                }
            } catch { }
        }

        # 合并用户自定义工具（custom-tools.json，GUI「添加目录」生成）
        $customPath = Join-Path $PSScriptRoot "..\Data\custom-tools.json"
        if (Test-Path -LiteralPath $customPath) {
            try {
                $custom = (Get-Content -LiteralPath $customPath -Raw -Encoding UTF8) | ConvertFrom-Json
                if ($custom.tools) { $tools = @($tools) + @($custom.tools) }
            } catch { }
        }

        if ($ToolId) {
            $t = $tools | Where-Object { $_.id -eq $ToolId }
            # PS 5.1 不支持 `return if (...) {...}` 这种写法（会被解析成语法错误），必须分开写
            if ($t) { return @($t) }
            return @()
        }
        return $tools
    } catch { Write-Error "Parse tools.json failed: $_"; return @() }
}

function Get-CommonSkills {
    <#
    .SYNOPSIS
    读取常用 Skill 推荐清单（tools.json 顶层 commonSkills；远端覆盖层整表替换）
    .DESCRIPTION
    条目字段（与桌面版 CommonSkillEntry 一致）：
    name / intro / kind（builtin/link）/ target（builtin 为本地 skills 子目录名，link 为下载地址）。
    返回 [pscustomobject]@{ Skills=@(); Error=$null }，异常时 Error 带中文原因。
    #>
    $result = @{ Skills = @(); Error = $null }
    $doc = $null
    try {
        $doc = (Get-Content -LiteralPath (Join-Path $PSScriptRoot "..\Data\tools.json") -Raw -Encoding UTF8) | ConvertFrom-Json
    } catch {
        $result.Error = "读取工具库失败：$($_.Exception.Message)"; return [pscustomobject]$result
    }
    # 远端覆盖层：带 commonSkills 则整表替换（与工具按 id 覆盖同层优先级）
    $remotePath = Join-Path $PSScriptRoot "..\Data\remote-tools.json"
    if (Test-Path -LiteralPath $remotePath) {
        try {
            $remoteData = (Get-Content -LiteralPath $remotePath -Raw -Encoding UTF8) | ConvertFrom-Json
            $prop = $remoteData.PSObject.Properties['commonSkills']
            if ($prop -and $prop.Value) { $doc = $remoteData }
        } catch { }
    }
    $prop = $doc.PSObject.Properties['commonSkills']
    if (-not $prop -or -not $prop.Value) { return [pscustomobject]$result }
    $result.Skills = @($prop.Value)
    return [pscustomobject]$result
}

function Test-ToolInstalled {
    param([Parameter(Mandatory)]$Tool)
    if (-not $Tool.installChecks -or $Tool.installChecks.Count -eq 0) { return $false }
    foreach ($check in $Tool.installChecks) {
        $p = Resolve-EnvironmentMacros $check.path
        switch ($check.type) {
            'directory' { if (Test-Path -LiteralPath $p -PathType Container -ErrorAction SilentlyContinue) { return $true } }
            'command'   { if (Get-Command $check.path -ErrorAction SilentlyContinue) { return $true } }
            'file'      { if (Test-Path -LiteralPath $p -PathType Leaf -ErrorAction SilentlyContinue) { return $true } }
        }
    }
    return $false
}

<#
.SYNOPSIS
    智能评估一个子目录/文件是否可安全清理

.DESCRIPTION
    综合评估路径的多个特征：
    - 路径名称模式（hooks_env, sandbox, .old.log 等）
    - 文件扩展名（.db, .log, .wal, .bak）
    - 最后修改时间（35 天前 vs 今天）
    - 文件类型（SQLite 数据库、二进制运行时等）

    返回 PSCustomObject：
    { assessment, confidence, reason, suggestion }
#>
function Invoke-AssessCleanability {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$BaseTool,
        [string]$SubName,
        [long]$SizeBytes,
        [datetime]$LastWriteTime,
        [bool]$IsDirectory,
        [string]$UserNote = ""
    )

    $days = Get-DaysSinceModify -LastWriteTime $LastWriteTime
    $name = if ($SubName) { $SubName } else { Split-Path $Path -Leaf }
    $ext  = [System.IO.Path]::GetExtension($name).ToLower()

    $result = [PSCustomObject]@{
        assessment = "unknown"      # safe / safe-but-check / warning / unknown / danger
        confidence = "low"          # high / medium / low
        reason     = ""
        suggestion = ""             # 给用户的建议
        riskLevel  = 0              # 0=安全 1=偏低 2=谨慎 3=危险
    }

    # ========== RULE 1: 路径/名称模式匹配（最高置信度） ==========

    # --- 显然安全的临时/缓存 ---
    if ($name -match '^(cache|caches|temp|tmp|crashpad|crash|logs?$|gpucache|cachedata|cachedextensionvsixs|code\s*cache|codecache)$') {
        $result.assessment = "safe"; $result.confidence = "high"
        $result.reason = "标准缓存/日志目录名"; $result.suggestion = "可安全删除，应用会自动重建"
        if ($days -lt 1) { $result.reason += "（刚修改过，可能正在被使用）" }
        return $result
    }

    # --- 按日期命名的日志子目录 ---
    if ($name -match '^\d{4}-\d{2}-\d{2}$') {
        if ($days -gt 7) {
            $result.assessment = "safe"; $result.confidence = "high"
            $result.reason = "$days 天前的历史日志目录"; $result.suggestion = "删除后释放空间，当前会话不受影响"
        } elseif ($days -gt 1) {
            $result.assessment = "safe-but-check"; $result.confidence = "medium"
            $result.reason = "$days 天前的日志目录"; $result.suggestion = "大概率安全，但 App 可能仍在引用"
        } else {
            $result.assessment = "warning"; $result.confidence = "high"
            $result.reason = "今日或昨日的日志"; $result.suggestion = "App 正在运行时会持续写入，建议先关闭 App"
        }
        return $result
    }

    # --- hooks_env / install / startup 等一次性脚本 ---
    if ($name -match '^(hooks?_env|install(er)?|startup|installer\.log|register\.log)$') {
        $result.assessment = "safe"; $result.confidence = "high"
        $result.reason = "安装/初始化残留"; $result.suggestion = "安装完成后不再需要"
        if ($days -gt 30) { $result.reason += "（$days 天前，确定废弃）" }
        return $result
    }

    # --- sandbox / telemetry ---
    if ($name -match '^(sandbox|telemetry|perf|diagnostic|diag)$') {
        $result.assessment = "safe"; $result.confidence = "medium"
        $result.reason = "临时运行环境/遥测数据"; $result.suggestion = "清理后可能丢失沙箱快照"
        return $result
    }

    # --- WebView / web crawler session ---
    if ($name -match 'webview|web-crawler|browser-runtime') {
        $result.assessment = "safe-but-check"; $result.confidence = "medium"
        $result.reason = "内嵌浏览器会话缓存"; $result.suggestion = "删除会清除内嵌浏览器状态，但自动重建"
        if ($days -gt 14) { $result.assessment = "safe"; $result.confidence = "high"; $result.reason += "（两周没用）" }
        return $result
    }

    # --- Partitions 下的 webview 目录 ---
    if ($name -eq 'Partitions') {
        # Partitions 是容器，需要递归内部
        $result.assessment = "unknown"; $result.confidence = "low"
        $result.reason = "Partitions 容器"; $result.suggestion = "请看内部子目录"
        return $result
    }

    # --- .thumbnails / file-tree-manifests ---
    if ($name -match 'thumbnail|manifest|snapshot.*cache|file.?tree') {
        $result.assessment = "safe"; $result.confidence = "medium"
        $result.reason = "缩略图/文件树缓存"; $result.suggestion = "清理后重新索引"
        return $result
    }

    # --- connectors-marketplace / skills marketplace sources ---
    if ($name -match 'marketplace|connectors.*sources|extension.*download|plugin.*download') {
        $result.assessment = "safe-but-check"; $result.confidence = "medium"
        $result.reason = "扩展/连接器下载缓存"; $result.suggestion = "删除后会重新下载，但需要联网"
        if ($days -gt 30) { $result.assessment = "safe"; $result.confidence = "high"; $result.reason += "（一个月未更新）" }
        return $result
    }

    # --- 旧版本备份 .backup / .bak ---
    if ($name -match '\.backup$|\.bak$|\.old$|\.old\.') {
        $result.assessment = "safe"; $result.confidence = "high"
        $result.reason = "备份/旧版本副本"; $result.suggestion = "已被新版本替代，可安全删除"
        return $result
    }

    # ========== RULE 2: 文件扩展名匹配 ==========

    # --- .old.log / .old.jsonl / .old.txt（轮转的旧日志）---
    if ($name -match '\.old\.log$|\.old\.jsonl$|\.old\.txt$') {
        $result.assessment = "safe"; $result.confidence = "high"
        $result.reason = "轮转的旧日志文件"; $result.suggestion = "已被当前 .log 替代，可删"
        if ($days -gt 30) { $result.reason += "（$days 天前，绝对安全）" }
        return $result
    }

    # --- .log / .jsonl（活跃日志）---
    if ($ext -eq '.log' -or $ext -eq '.jsonl') {
        if ($days -lt 1) {
            $result.assessment = "warning"; $result.confidence = "high"
            $result.reason = "今日活跃日志"; $result.suggestion = "App 正在运行，日志被锁定无法删除"
        } elseif ($days -lt 7) {
            $result.assessment = "safe-but-check"; $result.confidence = "medium"
            $result.reason = "$days 天前的日志"; $result.suggestion = "大概率安全，但 App 可能仍在写"
        } else {
            $result.assessment = "safe"; $result.confidence = "high"
            $result.reason = "$days 天前的旧日志"; $result.suggestion = "完全安全删除"
        }
        return $result
    }

    # --- 小 JSON/JS/TS/MD/TXT 配置/源码文件 ---
    if ($ext -in @('.json', '.jsonc', '.js', '.ts', '.jsx', '.tsx', '.md', '.txt', '.yaml', '.yml')) {
        if ($days -gt 60) {
            $result.assessment = "safe-but-check"; $result.confidence = "medium"
            $result.reason = "60 天未修改的配置/源码文件"; $result.suggestion = "极大概率是废弃版本，但确认后再删"
        } else {
            $result.assessment = "warning"; $result.confidence = "high"
            $result.reason = "App 配置/状态文件"; $result.suggestion = "删除可能导致 App 重置或功能失效"
        }
        return $result
    }

    # --- SQLite WAL/SHM 临时文件 ---
    if ($ext -in @('.wal', '.shm')) {
        $result.assessment = "safe-but-check"; $result.confidence = "medium"
        $result.reason = "SQLite 运行时日志"; $result.suggestion = "关闭 App 后可删除；App 运行时删除可能报错"
        if ($days -gt 1) { $result.assessment = "safe"; $result.reason += "（App 已关闭多天）" }
        return $result
    }

    # --- SQLite 数据库文件 ---
    if ($ext -eq '.db' -or $ext -eq '.sqlite' -or $ext -eq '.sqlite3') {
        $result.assessment = "warning"; $result.confidence = "high"
        $result.reason = "SQLite 数据库"; $result.suggestion = "包含 AI 会话/状态。建议用 VACUUM 压缩而非删除整个文件。"
        return $result
    }

    # --- .db.backup ---
    if ($name -match '\.db\.backup$|\.db-$') {
        $result.assessment = "safe"; $result.confidence = "high"
        $result.reason = "数据库备份副本"; $result.suggestion = "已被当前 .db 替代"
        return $result
    }

    # ========== RULE 2.5: 结构性危险项（修改时间不影响其危险性，必须在时间启发式之前检查）==========

    # --- App 本体 / 内嵌运行时 / 二进制 ---
    if ($name -match 'binaries|runtime|native.runtime|embedded|uv\.exe|python3|^(app|resources|dist|out)$') {
        $result.assessment = "danger"; $result.confidence = "high"
        $result.reason = "App 核心运行时/本体"; $result.suggestion = "删除会导致 App 无法启动或卸载功能组件"
        return $result
    }

    # --- 插件/扩展本体 ---
    if ($name -match '^(extensions|plugins|skills?|builtin)$') {
        $result.assessment = "danger"; $result.confidence = "high"
        $result.reason = "插件/扩展本体"; $result.suggestion = "删除后功能消失，App 会尝试重装但需要联网"
        return $result
    }

    # --- AI 会话/状态存储 ---
    if ($name -match 'workspaceStorage|globalStorage|sessions?|projects$|ModularData') {
        $result.assessment = "warning"; $result.confidence = "high"
        $result.reason = "AI 会话/项目状态存储"; $result.suggestion = "删除会丢失对话历史或重置项目状态"
        return $result
    }

    # ========== RULE 3: 修改时间启发式（只在非结构性危险时生效）==========

    # --- 超过 90 天 ---
    if ($days -gt 90) {
        $result.assessment = "safe-but-check"; $result.confidence = "medium"
        $result.reason = "$days 天未修改"; $result.suggestion = "极大概率安全，但先确认不是你刻意保留的"
        return $result
    }

    # --- 超过 30 天 ---
    if ($days -gt 30) {
        $result.assessment = "safe-but-check"; $result.confidence = "medium"
        $result.reason = "$days 天未修改"; $result.suggestion = "大概率安全"
        return $result
    }

    # ========== RULE 4: 兜底 ==========

    # 0 字节空文件 → 垃圾
    if ($SizeBytes -eq 0) {
        $result.assessment = "safe"; $result.confidence = "medium"
        $result.reason = "空文件（0 B）"; $result.suggestion = "内容已清空或从未写入，直接删除"
        return $result
    }

    # 小文件（< 1MB）没匹配到任何规则 → 检查后决定（不是 unknown）
    if ($SizeBytes -lt 1MB) {
        $result.assessment = "safe-but-check"; $result.confidence = "low"
        $result.reason = "小文件（$(Format-FileSize $SizeBytes)），未匹配到已知类型"; $result.suggestion = "请查看名称后决定是否删除"
        return $result
    }

    # 大目录/大文件但不确定 → 检查后决定
    $result.assessment = "safe-but-check"; $result.confidence = "low"
    $result.reason = "目录/文件（$(Format-FileSize $SizeBytes)），未匹配到已知类型"; $result.suggestion = "请查看内部内容后决定是否删除"
    return $result
}

function Show-Assessment {
    param(
        [Parameter(Mandatory)]$Assessment,
        [string]$Name,
        [string]$SizeStr,
        [string]$PathStr
    )

    # 安全级颜色
    switch ($Assessment.assessment) {
        'safe'          { $fg = [ConsoleColor]::DarkGreen;   $icon = "[OK] " }
        'safe-but-check'{ $fg = [ConsoleColor]::Yellow;       $icon = "[OK?]" }
        'warning'       { $fg = [ConsoleColor]::DarkYellow;   $icon = "[!!] " }
        'unknown'       { $fg = [ConsoleColor]::DarkCyan;     $icon = "[??] " }
        'danger'        { $fg = [ConsoleColor]::DarkRed;      $icon = "[XX] " }
        default         { $fg = [ConsoleColor]::Gray;         $icon = "[??] " }
    }

    # 置信度标记
    $confTag = switch ($Assessment.confidence) {
        'high'   { "" }
        'medium' { "[medium] " }
        'low'    { "[不确定] " }
        default  { "" }
    }

    Write-Host "  $icon" -NoNewline -ForegroundColor $fg
    Write-Host "$SizeStr" -NoNewline -ForegroundColor White
    Write-Host "  $confTag$Name" -ForegroundColor Gray
    Write-Host "       └─ $($Assessment.reason)" -ForegroundColor DarkGray
    Write-Host "          ⓘ $($Assessment.suggestion)" -ForegroundColor DarkCyan
    Write-Host "          📁 $PathStr" -ForegroundColor DarkGray
}

function Get-RiskSort {
    param([string]$Assessment)
    switch ($Assessment) {
        'safe'          { return 0 }
        'safe-but-check'{ return 1 }
        'warning'       { return 2 }
        'unknown'       { return 3 }
        'danger'        { return 4 }
        default         { return 5 }
    }
}

function Write-Divider {
    param([string]$Title = "")
    if ($Title) {
        $line = "─" * 70
        Write-Host $line -ForegroundColor DarkCyan
        Write-Host "  $Title" -ForegroundColor Cyan
        Write-Host $line -ForegroundColor DarkCyan
    } else {
        Write-Host ("─" * 70) -ForegroundColor DarkCyan
    }
}

# ============ 操作日志 + 回收站删除 ============
function Get-AIOperationLogPath {
    $root = Split-Path $PSScriptRoot -Parent
    $dir = Join-Path $root 'logs'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    return (Join-Path $dir 'operations.jsonl')
}

function Write-OperationLog {
    <#
    .SYNOPSIS
    追加一条操作记录（JSON Lines），失败不影响主流程
    #>
    param(
        [Parameter(Mandatory)][string]$Action,
        [string]$Target = '',
        [long]$SizeBytes = 0,
        [string]$Result = 'ok',
        [string]$Detail = '',
        [string]$ToolId = ''
    )
    try {
        $rec = [ordered]@{
            time      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            action    = $Action
            tool      = $ToolId
            target    = $Target
            sizeBytes = $SizeBytes
            size      = (Format-FileSize $SizeBytes)
            result    = $Result
            detail    = $Detail
        }
        $line = $rec | ConvertTo-Json -Compress
        Add-Content -LiteralPath (Get-AIOperationLogPath) -Value $line -Encoding UTF8
    } catch { }
}

function Remove-ToRecycleBin {
    <#
    .SYNOPSIS
    把文件/目录移动到回收站（可还原），失败返回 $false
    #>
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) { return $true }
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction Stop
        if (Test-Path -LiteralPath $Path -PathType Container) {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory(
                $Path,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
        } else {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                $Path,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
        }
        return (-not (Test-Path -LiteralPath $Path))
    } catch { return $false }
}

function Get-PathLinkage {
    <#
    .SYNOPSIS
    检测目录/文件是否被环境变量或注册表（已安装程序信息）引用

    .DESCRIPTION
    用于“目录转移”前的关联检查：
      1) 用户/系统环境变量（值可能是分号分隔的路径列表）
      2) 已安装程序的 Uninstall 注册表项（InstallLocation / DisplayIcon / UninstallString）
    注意：迁移后会在原路径建立目录联接，因此这些引用无需修改；检测结果只用于提示用户。
    #>
    param([Parameter(Mandatory)][string]$Path)

    $target = "$Path".TrimEnd('\')
    $envHits = New-Object System.Collections.ArrayList
    $regHits = New-Object System.Collections.ArrayList

    # 1) 环境变量
    foreach ($scope in @('User', 'Machine')) {
        try {
            $vars = [Environment]::GetEnvironmentVariables($scope)
            foreach ($k in @($vars.Keys)) {
                $raw = [string]$vars[$k]
                if ([string]::IsNullOrWhiteSpace($raw)) { continue }
                $expanded = [Environment]::ExpandEnvironmentVariables($raw)
                $matched = $false
                foreach ($part in ($expanded -split ';')) {
                    $p = $part.Trim().TrimEnd('\')
                    if (-not $p) { continue }
                    if ($p -ieq $target -or
                        $p.StartsWith($target + '\', [System.StringComparison]::OrdinalIgnoreCase) -or
                        $target.StartsWith($p + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                        $matched = $true
                        break
                    }
                }
                if ($matched) {
                    [void]$envHits.Add([PSCustomObject]@{ name = [string]$k; scope = $scope; value = $raw })
                }
            }
        } catch { }
    }

    # 2) 已安装程序注册表项
    $uninstallKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($k in $uninstallKeys) {
        try {
            foreach ($item in @(Get-ItemProperty -Path $k -ErrorAction SilentlyContinue)) {
                foreach ($prop in @('InstallLocation', 'DisplayIcon', 'UninstallString')) {
                    $v = [string]$item.$prop
                    if ([string]::IsNullOrWhiteSpace($v)) { continue }
                    $v2 = $v.Trim('"').TrimEnd('\')
                    if ($v2 -ieq $target -or $v2.StartsWith($target + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                        [void]$regHits.Add([PSCustomObject]@{
                            name  = [string]$item.DisplayName
                            key   = "$k".Replace('\*', '')
                            value = "$prop = $v"
                        })
                        break
                    }
                }
            }
        } catch { }
    }

    return [PSCustomObject]@{
        path     = $target
        envVars  = @($envHits)
        registry = @($regHits)
        hasLink  = (($envHits.Count + $regHits.Count) -gt 0)
    }
}

function New-DirectoryJunction {
    <#
    .SYNOPSIS
    在 $LinkPath 创建指向 $TargetPath 的目录联接（junction）

    .DESCRIPTION
    通过 Win32 DeviceIoControl 设置重解析点，不依赖 cmd.exe / mklink，
    因此不受命令行策略限制，也不会出现引号转义问题。
    #>
    param(
        [Parameter(Mandatory)][string]$LinkPath,
        [Parameter(Mandatory)][string]$TargetPath
    )

    if (Test-Path -LiteralPath $LinkPath) { throw "链接位置已存在，无法创建：$LinkPath" }
    if (-not (Test-Path -LiteralPath $TargetPath -PathType Container)) { throw "目标目录不存在：$TargetPath" }

    if (-not ('AIJunction' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public static class AIJunction
{
    const uint GENERIC_WRITE = 0x40000000;
    const uint OPEN_EXISTING = 3;
    const uint FILE_FLAG_BACKUP_SEMANTICS = 0x02000000;
    const uint FILE_FLAG_OPEN_REPARSE_POINT = 0x00200000;
    const uint FSCTL_SET_REPARSE_POINT = 0x000900A4;
    const uint IO_REPARSE_TAG_MOUNT_POINT = 0xA0000003;

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern IntPtr CreateFile(string lpFileName, uint dwDesiredAccess, uint dwShareMode,
        IntPtr lpSecurityAttributes, uint dwCreationDisposition, uint dwFlagsAndAttributes, IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(IntPtr hDevice, uint ioControlCode,
        IntPtr inBuffer, uint inBufferSize, IntPtr outBuffer, uint outBufferSize,
        out uint bytesReturned, IntPtr overlapped);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool CloseHandle(IntPtr hObject);

    public static void Create(string linkPath, string targetPath)
    {
        if (!Directory.Exists(targetPath)) throw new DirectoryNotFoundException("目标目录不存在：" + targetPath);
        if (Directory.Exists(linkPath)) throw new IOException("链接位置已存在：" + linkPath);

        Directory.CreateDirectory(linkPath);

        IntPtr h = CreateFile(linkPath, GENERIC_WRITE, 0, IntPtr.Zero, OPEN_EXISTING,
            FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, IntPtr.Zero);
        if (h == new IntPtr(-1))
        {
            int e = Marshal.GetLastWin32Error();
            try { Directory.Delete(linkPath); } catch { }
            throw new Win32Exception(e, "打开目录失败");
        }

        byte[] data;
        try
        {
            string sub = @"\??\" + targetPath;
            string print = targetPath;
            int subLen = Encoding.Unicode.GetByteCount(sub);
            int printLen = Encoding.Unicode.GetByteCount(print);
            int pathBuf = subLen + 2 + printLen + 2;
            int dataLen = 8 + pathBuf;

            data = new byte[8 + dataLen];
            using (var ms = new MemoryStream(data))
            using (var bw = new BinaryWriter(ms))
            {
                bw.Write(IO_REPARSE_TAG_MOUNT_POINT);
                bw.Write((ushort)dataLen);
                bw.Write((ushort)0);
                bw.Write((ushort)0);
                bw.Write((ushort)subLen);
                bw.Write((ushort)(subLen + 2));
                bw.Write((ushort)printLen);
                bw.Write(Encoding.Unicode.GetBytes(sub));
                bw.Write((ushort)0);
                bw.Write(Encoding.Unicode.GetBytes(print));
                bw.Write((ushort)0);
            }
        }
        catch
        {
            CloseHandle(h);
            try { Directory.Delete(linkPath); } catch { }
            throw;
        }

        IntPtr buf = Marshal.AllocHGlobal(data.Length);
        uint ret = 0;
        try
        {
            Marshal.Copy(data, 0, buf, data.Length);
            if (!DeviceIoControl(h, FSCTL_SET_REPARSE_POINT, buf, (uint)data.Length, IntPtr.Zero, 0, out ret, IntPtr.Zero))
            {
                int e = Marshal.GetLastWin32Error();
                CloseHandle(h);
                try { Directory.Delete(linkPath); } catch { }
                throw new Win32Exception(e, "设置目录联接失败");
            }
        }
        finally
        {
            Marshal.FreeHGlobal(buf);
            CloseHandle(h);
        }

        if ((File.GetAttributes(linkPath) & FileAttributes.ReparsePoint) == 0)
            throw new IOException("目录联接创建后校验失败：" + linkPath);
    }
}
'@ -ErrorAction Stop
    }

    [AIJunction]::Create($LinkPath, $TargetPath)
    return $true
}

function Move-ToLinkedLocation {
    <#
    .SYNOPSIS
    把目录搬到新位置，并在原路径建立目录联接（原路径继续可用）

    .DESCRIPTION
    流程：
      1. 前置校验（源是目录且不是链接、目标不是源自身/子目录、源与目标卷均为 NTFS、目标空间足够）
      2. robocopy /MOVE 跨盘搬移（保留时间戳，失败重试 1 次）
      3. 校验源已被清空，否则判定为文件被占用并回滚
      4. 原位置创建目录联接；失败则把数据移回原位置

    迁移后原路径仍是有效目录，因此环境变量、注册表、程序配置都不需要修改。
    #>
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$TargetParent
    )

    if (-not (Test-Path -LiteralPath $SourcePath -PathType Container)) { throw "源目录不存在：$SourcePath" }
    if (-not (Test-Path -LiteralPath $TargetParent -PathType Container)) { throw "目标位置不存在：$TargetParent" }

    $srcItem = Get-Item -LiteralPath $SourcePath -Force
    $src = $srcItem.FullName.TrimEnd('\')
    if ($srcItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw "该目录已经是链接/联接，无需再次转移"
    }

    $parentItem = Get-Item -LiteralPath $TargetParent -Force
    $parent = $parentItem.FullName.TrimEnd('\')
    if ($parent -ieq $src -or $parent.StartsWith($src + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "目标位置不能是源目录本身或其子目录"
    }
    if ($parent -ieq (Split-Path $src -Parent)) {
        throw "目标位置与源目录的父目录相同，无需转移"
    }

    $srcRoot = [System.IO.Path]::GetPathRoot($src)
    $dstRoot = [System.IO.Path]::GetPathRoot($parent)
    foreach ($r in @($srcRoot, $dstRoot)) {
        try {
            $fmt = (New-Object System.IO.DriveInfo($r)).DriveFormat
            if ($fmt -ne 'NTFS') { throw "目录联接需要 NTFS 卷，$r 当前格式为 $fmt" }
        } catch [System.ArgumentException] {
            throw "无法识别磁盘：$r"
        }
    }

    $size = [long](Get-PathSize $src)
    $free = (New-Object System.IO.DriveInfo($dstRoot)).AvailableFreeSpace
    if ($free -lt ($size + 100MB)) {
        throw ("目标磁盘空间不足：需要 {0}，当前可用 {1}" -f (Format-FileSize $size), (Format-FileSize $free))
    }

    # 目标子目录（重名自动加序号）
    $name = Split-Path $src -Leaf
    $dest = Join-Path $parent $name
    $i = 1
    while (Test-Path -LiteralPath $dest) {
        $dest = Join-Path $parent ("{0} ({1})" -f $name, $i)
        $i++
        if ($i -gt 99) { throw "目标位置同名目录过多，请换一个位置" }
    }

    try {
        New-Item -ItemType Directory -Path $dest -Force | Out-Null
        $robo = & robocopy.exe $src $dest /MOVE /E /COPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS /NP 2>&1
        $code = $LASTEXITCODE
        if ($code -ge 8) {
            throw "搬移数据失败（robocopy 代码 $code）：$(@($robo | Select-Object -Last 3) -join ' ')"
        }
        if (Test-Path -LiteralPath $src) {
            throw "源目录未能完全搬移（可能被程序占用），请关闭对应程序后重试；已复制的数据保留在 $dest"
        }
        New-DirectoryJunction -LinkPath $src -TargetPath $dest | Out-Null
        return [PSCustomObject]@{
            ok        = $true
            source    = $src
            target    = $dest
            sizeBytes = $size
            error     = ''
        }
    } catch {
        $err = $_.Exception.Message
        # 源已被搬走但联接创建失败时，把数据移回原位
        try {
            if (-not (Test-Path -LiteralPath $src) -and (Test-Path -LiteralPath $dest)) {
                Move-Item -LiteralPath $dest -Destination $src -Force -ErrorAction Stop
            }
        } catch { }
        return [PSCustomObject]@{
            ok        = $false
            source    = $src
            target    = ''
            sizeBytes = $size
            error     = $err
        }
    }
}

function Get-FileLockProcesses {
    <#
    .SYNOPSIS
    检测哪些进程正在占用给定路径（使用 Windows Restart Manager 官方 API）

    .DESCRIPTION
    返回 PSCustomObject 数组：{ ProcessId, ProcessName, AppName }。
    检测不到占用或 API 失败时返回空数组。不影响目标进程，只做查询。
    #>
    param([string[]]$Paths)

    $paths = @($Paths | Where-Object { $_ -and (Test-Path -LiteralPath $_ -ErrorAction SilentlyContinue) })
    if ($paths.Count -eq 0) { return @() }

    if (-not ('AIRestartManager' -as [type])) {
        try {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class AIRestartManager
{
    [StructLayout(LayoutKind.Sequential)]
    public struct RM_UNIQUE_PROCESS
    {
        public int dwProcessId;
        public int ProcessStartTimeLow;
        public int ProcessStartTimeHigh;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct RM_PROCESS_INFO
    {
        public RM_UNIQUE_PROCESS Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string strAppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string strServiceShortName;
        public int ApplicationType;
        public uint AppStatus;
        public uint TSSessionId;
        [MarshalAs(UnmanagedType.Bool)] public bool bRestartable;
    }

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    public static extern int RmStartSession(out uint pSessionHandle, int dwSessionFlags, string strSessionKey);

    [DllImport("rstrtmgr.dll")]
    public static extern int RmEndSession(uint pSessionHandle);

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    public static extern int RmRegisterResources(uint pSessionHandle, uint nFiles, string[] rgsFilenames,
        uint nApplications, RM_UNIQUE_PROCESS[] rgApplications, uint nServices, string[] rgsServiceNames);

    [DllImport("rstrtmgr.dll")]
    public static extern int RmGetList(uint dwSessionHandle, out uint pnProcInfoNeeded,
        ref uint pnProcInfo, [In, Out] RM_PROCESS_INFO[] rgAffectedApps, ref uint lpdwRebootReasons);
}
'@ -ErrorAction Stop
        } catch { return @() }
    }

    $session = [uint32]0
    $key = [Guid]::NewGuid().ToString()
    try {
        if ([AIRestartManager]::RmStartSession([ref]$session, 0, $key) -ne 0) { return @() }
    } catch { return @() }

    $result = @()
    try {
        $null = [AIRestartManager]::RmRegisterResources($session, [uint32]$paths.Count, [string[]]$paths, 0, $null, 0, $null)
        $needed = [uint32]0
        $count = [uint32]10
        $reasons = [uint32]0
        $info = New-Object 'AIRestartManager+RM_PROCESS_INFO[]' 10
        $rc = [AIRestartManager]::RmGetList($session, [ref]$needed, [ref]$count, $info, [ref]$reasons)
        if ($rc -eq 234) {
            # ERROR_MORE_DATA：先取需要的数量再重取
            $count = $needed
            if ($count -le 0) { return @() }
            $info = New-Object 'AIRestartManager+RM_PROCESS_INFO[]' $count
            $rc = [AIRestartManager]::RmGetList($session, [ref]$needed, [ref]$count, $info, [ref]$reasons)
        }
        if ($rc -ne 0) { return @() }

        for ($i = 0; $i -lt [Math]::Min($count, $info.Length); $i++) {
            $pid2 = $info[$i].Process.dwProcessId
            if ($pid2 -le 0) { continue }
            $pname = ''
            try { $pname = (Get-Process -Id $pid2 -ErrorAction Stop).ProcessName } catch { }
            if (-not $pname) { $pname = $info[$i].strAppName }
            $result += [PSCustomObject]@{
                ProcessId   = $pid2
                ProcessName = $pname
                AppName     = $info[$i].strAppName
            }
        }
    } catch { }
    finally {
        try { $null = [AIRestartManager]::RmEndSession($session) } catch { }
    }
    return @($result)
}

function Stop-LockProcess {
    <#
    .SYNOPSIS
    关闭占用进程：先尝试礼貌关闭主窗口，超时未退出再强制结束
    #>
    param([int]$ProcessId)
    try {
        $p = Get-Process -Id $ProcessId -ErrorAction Stop
        try { if ($p.CloseMainWindow()) { $null = $p.WaitForExit(5000) } } catch { }
        try {
            if (-not $p.HasExited) { $p.Kill(); $null = $p.WaitForExit(5000) }
        } catch { }
        return (-not (Get-Process -Id $ProcessId -ErrorAction SilentlyContinue))
    } catch { return $false }
}

function Restore-TransferredDirectory {
    <#
    .SYNOPSIS
    还原已转移的目录：删除目录联接，把真实数据从新位置移回原路径

    .DESCRIPTION
    流程（安全优先）：
      1. 校验：原路径是目录联接、真实目录存在且不是链接、无循环
      2. 空间检查：原路径所在卷剩余空间 ≥ 真实数据大小
      3. 删除联接（只删链接本身，不动数据）
      4. robocopy 全量复制回原路径（保留源，非移动——失败可无损回滚）
      5. 复制成功后再删除新位置数据；个别被占用文件删不掉时保留并提示
      6. 任一步失败：重新创建联接回滚，数据无损
    #>
    param([Parameter(Mandatory)][string]$LinkPath)

    $link = $LinkPath.TrimEnd('\')
    $real = $null
    try {
        $item = Get-Item -LiteralPath $link -Force -ErrorAction Stop
        if (-not ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
            return [PSCustomObject]@{ ok = $false; link = $link; realTarget = ''; sizeBytes = [long]0; leftover = ''; error = '该目录不是目录联接，无需还原' }
        }
        if ("$($item.LinkType)" -ne 'Junction') {
            return [PSCustomObject]@{ ok = $false; link = $link; realTarget = ''; sizeBytes = [long]0; leftover = ''; error = "不支持的链接类型：$($item.LinkType)" }
        }
        $real = "$($item.Target)"
        if ($real) { $real = $real.TrimEnd('\') }
        if (-not $real -or -not (Test-Path -LiteralPath $real -PathType Container)) {
            return [PSCustomObject]@{ ok = $false; link = $link; realTarget = "$real"; sizeBytes = [long]0; leftover = ''; error = "联接指向的目录不存在：$real" }
        }
        $realItem = Get-Item -LiteralPath $real -Force -ErrorAction Stop
        if ($realItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            return [PSCustomObject]@{ ok = $false; link = $link; realTarget = $real; sizeBytes = [long]0; leftover = ''; error = '联接指向的又是链接，数据异常，已取消' }
        }
        if ($real.StartsWith($link + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
            return [PSCustomObject]@{ ok = $false; link = $link; realTarget = $real; sizeBytes = [long]0; leftover = ''; error = '联接指向自身内部，数据异常，已取消' }
        }
    } catch {
        return [PSCustomObject]@{ ok = $false; link = $link; realTarget = ''; sizeBytes = [long]0; leftover = ''; error = "读取联接失败：$($_.Exception.Message)" }
    }

    $size = Get-PathSize -Path $real
    try {
        $driveRoot = [System.IO.Path]::GetPathRoot($link)
        $drive = New-Object System.IO.DriveInfo($driveRoot)
        if ($drive.AvailableFreeSpace -lt ($size + 64MB)) {
            $needGB = [Math]::Round(($size + 64MB) / 1GB, 2)
            $freeGB = [Math]::Round($drive.AvailableFreeSpace / 1GB, 2)
            return [PSCustomObject]@{ ok = $false; link = $link; realTarget = $real; sizeBytes = [long]$size; leftover = ''; error = "原位置所在磁盘空间不足：需要约 ${needGB} GB，剩余 ${freeGB} GB" }
        }
    } catch {
        return [PSCustomObject]@{ ok = $false; link = $link; realTarget = $real; sizeBytes = [long]$size; leftover = ''; error = "检查磁盘空间失败：$($_.Exception.Message)" }
    }

    # 删除联接本身（Directory.Delete 非递归对联接只删除链接，不跟进目标）
    try {
        [System.IO.Directory]::Delete($link, $false)
    } catch {
        return [PSCustomObject]@{ ok = $false; link = $link; realTarget = $real; sizeBytes = [long]$size; leftover = ''; error = "删除目录联接失败：$($_.Exception.Message)" }
    }

    # 全量复制回原路径（保留源，失败可无损回滚）
    $robo = & robocopy.exe $real $link /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS /NP 2>&1
    $code = $LASTEXITCODE
    if ($code -ge 8) {
        # 复制失败 → 回滚：重建联接，数据无损
        try {
            if (-not (Test-Path -LiteralPath $link)) { New-DirectoryJunction -LinkPath $link -TargetPath $real | Out-Null }
        } catch { }
        return [PSCustomObject]@{ ok = $false; link = $link; realTarget = $real; sizeBytes = [long]$size; leftover = ''; error = "复制数据回原位置失败（robocopy 代码 $code），已回滚，数据仍在 $real" }
    }

    # 复制成功 → 删除新位置数据；个别占用文件保留并提示
    $leftover = ''
    try {
        Remove-Item -LiteralPath $real -Recurse -Force -ErrorAction Stop
    } catch {
        $rest = Get-ChildItem -LiteralPath $real -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object
        if ($rest.Count -gt 0) { $leftover = "$real（$($rest.Count) 个被占用项）" }
    }

    return [PSCustomObject]@{
        ok        = $true
        link      = $link
        realTarget = $real
        sizeBytes = [long]$size
        leftover  = $leftover
        error     = ''
    }
}

function New-LinkFromExisting {
    <#
    .SYNOPSIS
    模式B：原路径已空/不存在，真实数据目录已手动搬走 → 只建一个目录联接指向真实位置

    .DESCRIPTION
    流程：
      1. 校验真实目录存在、不是链接、路径互不包含
      2. 原路径：不存在或为空目录（非链接），非空则报错让用户先搬数据
      3. 清理原空目录（如果存在）
      4. 两个卷都必须是 NTFS
      5. 在原位置创建目录联接

    典型场景：你手动把 C:\...\Tencent 搬到了 D:\BigData\Tencent，
    现在需要在 C:\...\Tencent 重建联接指回去 —— 用模式B一步完成。
    #>
    param(
        [Parameter(Mandatory)][string]$LinkPath,
        [Parameter(Mandatory)][string]$TargetPath
    )

    $link = $LinkPath.TrimEnd('\')
    $target = $TargetPath.TrimEnd('\')

    if (-not (Test-Path -LiteralPath $target -PathType Container)) {
        throw "真实数据目录不存在：$target"
    }
    $tItem = Get-Item -LiteralPath $target -Force -ErrorAction Stop
    if ($tItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw "真实数据目录本身是链接，请选择实际存放数据的位置"
    }
    if ($link -ieq $target -or $link.StartsWith($target + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "原路径与真实目录不能相同，也不能互相包含"
    }
    if ($target.StartsWith($link + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "原路径与真实目录不能相同，也不能互相包含"
    }

    if (-not (Test-Path -LiteralPath (Split-Path $link -Parent) -PathType Container)) {
        throw "原路径的上级目录不存在：$(Split-Path $link -Parent)"
    }

    # 原路径存在时的校验：必须是空目录，不是链接/文件
    if (Test-Path -LiteralPath $link -ErrorAction SilentlyContinue) {
        $lItem = Get-Item -LiteralPath $link -Force -ErrorAction Stop
        if ($lItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "原路径已经是链接/目录联接，无需重复创建"
        }
        if (-not $lItem.PSIsContainer) {
            throw "原路径上已存在同名文件，无法创建联接：$link"
        }
        $children = Get-ChildItem -LiteralPath $link -Force -ErrorAction SilentlyContinue
        if ($children -and $children.Count -gt 0) {
            throw "原路径仍是非空目录，请先把数据搬到真实目录，或用「自动搬移」模式"
        }
        # 清理空目录
        Remove-Item -LiteralPath $link -Force -ErrorAction Stop
    }

    # 两个卷都必须 NTFS
    foreach ($r in @(
        [System.IO.Path]::GetPathRoot($link),
        [System.IO.Path]::GetPathRoot($target)
    )) {
        try {
            $fmt = (New-Object System.IO.DriveInfo($r)).DriveFormat
            if ($fmt -ne 'NTFS') { throw "目录联接需要 NTFS 卷，$r 当前格式为 $fmt" }
        } catch [System.ArgumentException] {
            throw "无法识别磁盘：$r"
        }
    }

    New-DirectoryJunction -LinkPath $link -TargetPath $target | Out-Null

    $size = Get-PathSize -Path $target
    return [PSCustomObject]@{
        ok        = $true
        link      = $link
        target    = $target
        sizeBytes = $size
        sizeHuman = Format-FileSize $size
        error     = ''
    }
}

function Get-ToolTransferPlan {
    <#
    .SYNOPSIS
    计算某个 AI 工具「整个应用目录」的转移方案

    .DESCRIPTION
    从工具路径定义中挑出实际存在的最浅层数据根目录（如 %USERPROFILE%\.workbuddy），
    并判断哪些可转移：排除系统/程序安装目录、非 NTFS 卷、已是联接的目录、含程序本体的目录。
    返回 movable / roots（可转移）/ blocked（不可转移及原因）/ reason（整体不可转移原因）。
    #>
    param([Parameter(Mandatory)][string]$ToolId)

    $tool = Get-AIToolData | Where-Object { $_.id -eq $ToolId } | Select-Object -First 1
    if (-not $tool) {
        return [PSCustomObject]@{
            toolId = $ToolId; name = $ToolId; installed = $false
            movable = $false; roots = @(); blocked = @(); reason = '未知工具'
        }
    }

    $installed = Test-ToolInstalled -Tool $tool

    # 1. 收集所有实际存在的数据目录
    $dirs = @()
    foreach ($p in @($tool.paths)) {
        if ("$($p.type)" -ne 'directory') { continue }
        try { $rp = Resolve-EnvironmentMacros $p.resolve } catch { continue }
        if (-not $rp) { continue }
        if (Test-Path -LiteralPath $rp -PathType Container) {
            $it = Get-Item -LiteralPath $rp -Force -ErrorAction SilentlyContinue
            if ($it) { $dirs += $it }
        }
    }

    # 2. 去重 + 只保留最浅层根（去掉被其它根包含的子目录）
    $seen = @{}
    $uniq = @()
    foreach ($d in ($dirs | Sort-Object { $_.FullName.Length })) {
        $k = $d.FullName.ToLowerInvariant()
        if (-not $seen.ContainsKey($k)) { $seen[$k] = 1; $uniq += $d }
    }
    $roots = @()
    foreach ($d in $uniq) {
        $covered = $false
        foreach ($r in $roots) {
            if ($d.FullName.StartsWith($r.FullName + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                $covered = $true; break
            }
        }
        if (-not $covered) { $roots += $d }
    }

    # 3. 判定每个根目录是否可转移
    $sysRoots = @($env:WINDIR, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData,
                  (Join-Path $env:LOCALAPPDATA 'Programs')) | Where-Object { $_ }

    $movable = @()
    $blocked = @()

    foreach ($r in $roots) {
        $fp = $r.FullName.TrimEnd('\')
        $why = $null

        if ($r.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            $why = '已经是目录联接'
        } elseif ([System.IO.Path]::GetPathRoot($fp).TrimEnd('\') -ieq $fp) {
            $why = '这是磁盘根目录'
        } else {
            foreach ($sp in $sysRoots) {
                if ($fp.StartsWith($sp.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                    $why = '位于系统或程序安装目录'; break
                }
            }
            if (-not $why) {
                try {
                    $fmt = (New-Object System.IO.DriveInfo([System.IO.Path]::GetPathRoot($fp))).DriveFormat
                    if ($fmt -ne 'NTFS') { $why = "所在磁盘不是 NTFS（$fmt）" }
                } catch { $why = '无法识别所在磁盘' }
            }
            if (-not $why) {
                $exe = Get-ChildItem -LiteralPath $fp -Filter *.exe -File -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($exe) { $why = '目录内有程序本体（属于安装目录）' }
            }
        }

        if ($why) {
            $blocked += [PSCustomObject]@{ path = $fp; reason = $why }
        } else {
            $movable += [PSCustomObject]@{ path = $fp; name = (Split-Path $fp -Leaf) }
        }
    }

    $reason = ''
    if (-not $installed) {
        $reason = '未检测到该工具'
    } elseif ($roots.Count -eq 0) {
        $reason = '未找到数据目录'
    } elseif ($movable.Count -eq 0) {
        if ($blocked.Count -gt 0) { $reason = $blocked[0].reason } else { $reason = '没有可转移的目录' }
    }

    return [PSCustomObject]@{
        toolId    = $ToolId
        name      = $tool.name
        installed = $installed
        movable   = ($movable.Count -gt 0)
        roots     = @($movable)
        blocked   = @($blocked)
        reason    = $reason
    }
}
