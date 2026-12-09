#requires -Version 5.1
<#
.SYNOPSIS
    环境自检：只检查，不改系统，不装任何东西。

.DESCRIPTION
    逐项检查 git / node / npm / pnpm / Python / Flutter / Dart / JDK / Docker / PowerShell / VS Code，
    每一项告诉你怎么装、现在装的够不够用；最后给一张汇总表和「最小可开工条件是否满足」的结论。

    本脚本对系统的唯一动作是「运行 --version 之类的只读命令」。它不写注册表、不改 PATH、不装软件。
    装了没装、版本多少，全部现场跑命令得出，不读记忆、不猜。

    退出码：0 = 必需项全部满足；1 = 有必需项不满足。可以放进 CI 或交给 AI 判断。

.PARAMETER Require
    哪些项算「必需」。默认 git,node,npm,powershell。
    做 App 项目可以加：-Require git,node,npm,powershell,java,flutter
    起容器做后端可以加 docker。

.PARAMETER Json
    输出 JSON（给脚本或 AI 用），不打印中文排版。

.PARAMETER SkipFlutter
    跳过 Flutter / Dart 检查。flutter --version 第一次跑可能要几分钟（它在建缓存），
    不想等就用这个开关。

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\doctor.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\doctor.ps1 -Require git,node,npm,powershell,java,flutter
#>
[CmdletBinding()]
param(
    [string[]]$Require = @('git', 'node', 'npm', 'powershell'),
    [switch]$Json,
    [switch]$SkipFlutter
)

$ErrorActionPreference = 'Continue'

# ---- 中文输出：Windows PowerShell 5.1 默认按 GBK 写控制台，中文会成乱码，这里强制 UTF-8 ----
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8
} catch {
    # 个别宿主（比如被重定向的管道）改不了，忽略即可，不影响检查结果
}

# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

function Get-DisplayWidth {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return 0 }
    $width = 0
    $chars = $Text.ToCharArray()
    for ($i = 0; $i -lt $chars.Length; $i++) {
        $code = [int][char]$chars[$i]
        if ($code -eq 0xFE0F) { continue }                       # 变体选择符，不占位
        if ($code -ge 0x1F300) { $width += 2; continue }         # emoji
        if ($code -ge 0x2600 -and $code -le 0x27BF) { $width += 2; continue } # ✅ ⚠ ❌ 这类符号
        if (($code -ge 0x2E80 -and $code -le 0xA4CF) -or
            ($code -ge 0xAC00 -and $code -le 0xD7A3) -or
            ($code -ge 0xF900 -and $code -le 0xFAFF) -or
            ($code -ge 0xFF00 -and $code -le 0xFF60)) {
            $width += 2
        } else {
            $width += 1
        }
    }
    return $width
}

function Format-Cell {
    param([string]$Text, [int]$Width, [switch]$Truncate)
    $w = Get-DisplayWidth $Text
    if ($w -gt $Width -and $Truncate) {
        $cut = $Text
        while ($cut.Length -gt 0 -and (Get-DisplayWidth ($cut + '…')) -gt $Width) {
            $cut = $cut.Substring(0, $cut.Length - 1)
        }
        $Text = $cut + '…'
        $w = Get-DisplayWidth $Text
    }
    $pad = $Width - $w
    if ($pad -lt 0) { $pad = 0 }
    return $Text + (' ' * $pad)
}

function Invoke-NativeCommand {
    param([string]$FilePath, [string[]]$ArgList)
    $text = ''
    $code = $null
    try {
        if ($null -eq $ArgList -or $ArgList.Count -eq 0) {
            $raw = & $FilePath 2>&1
        } else {
            $raw = & $FilePath @ArgList 2>&1
        }
        $code = $LASTEXITCODE
        $text = (($raw | ForEach-Object { "$_" }) -join "`n").Trim()
    } catch {
        $text = $_.Exception.Message
        $code = -1
    }
    return [pscustomobject]@{ Text = $text; ExitCode = $code }
}

function Get-VersionFromText {
    param([string]$Text, [string]$Pattern)
    if ([string]::IsNullOrEmpty($Text)) { return $null }
    if ([string]::IsNullOrEmpty($Pattern)) { $Pattern = '(\d+)\.(\d+)(?:\.(\d+))?' }
    $m = [regex]::Match($Text, $Pattern)
    if (-not $m.Success) { return $null }
    $value = $m.Groups[1].Value + '.' + $m.Groups[2].Value
    if ($m.Groups.Count -ge 4 -and $m.Groups[3].Success) { $value += '.' + $m.Groups[3].Value }
    try { return [version]$value } catch { return $null }
}

function Test-MinimumVersion {
    param($Actual, [string]$Minimum)
    if ($null -eq $Actual) { return $false }
    if ([string]::IsNullOrEmpty($Minimum)) { return $true }
    $min = $null
    try { $min = [version]$Minimum } catch { return $true }
    return ($Actual.CompareTo($min) -ge 0)
}

# ---------------------------------------------------------------------------
# 检查项定义
# 说明：版本基线（Min）是本工具包给出的公司约定值，不是各工具官方的最低运行要求。
# 约定值集中写在「最低环境要求.md」，改这里要同步改那份表。
# ---------------------------------------------------------------------------
$definitions = @(
    [pscustomobject]@{
        Key = 'git'; Name = 'Git'; Command = 'git'; Arguments = @('--version'); Pattern = '(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '2.40'; Recommend = '2.45 以上'
        Purpose = '拉代码、提交、开分支，所有协作的前提'
        Install = 'winget install --id Git.Git -e --source winget'
        Undo = 'winget uninstall Git.Git'
    }
    [pscustomobject]@{
        Key = 'node'; Name = 'Node.js'; Command = 'node'; Arguments = @('--version'); Pattern = 'v?(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '20.0'; Recommend = '22 LTS 或 24 LTS'
        Purpose = '跑前端构建、脚本工具、大部分 AI 命令行工具'
        Install = 'winget install --id OpenJS.NodeJS.LTS -e --source winget'
        Undo = 'winget uninstall OpenJS.NodeJS.LTS'
    }
    [pscustomobject]@{
        Key = 'npm'; Name = 'npm'; Command = 'npm'; Arguments = @('--version'); Pattern = '(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '10.0'; Recommend = '随 Node LTS 自带即可'
        Purpose = '装 JS 依赖（Node 自带，一般不用单独装）'
        Install = '装 Node.js 时自带；单独升级：npm install -g npm@latest'
        Undo = 'npm install -g npm@<旧版本号>'
    }
    [pscustomobject]@{
        Key = 'pnpm'; Name = 'pnpm'; Command = 'pnpm'; Arguments = @('--version'); Pattern = '(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '9.0'; Recommend = '10 以上'
        Purpose = '多数新前端项目实际用的包管理器；没有它会跑不动 install'
        Install = 'npm install -g pnpm@latest'
        Undo = 'npm uninstall -g pnpm'
    }
    [pscustomobject]@{
        Key = 'powershell'; Name = 'PowerShell'; Command = $null; Arguments = $null; Pattern = $null
        Minimum = '5.1'; Recommend = '5.1（Windows 自带）'
        Purpose = '跑本工具包里的脚本；低于 5.1 很多写法会直接报错'
        Install = 'Windows 自带。升级到 PowerShell 7：winget install --id Microsoft.PowerShell -e'
        Undo = 'winget uninstall Microsoft.PowerShell（系统自带的 5.1 删不掉，也不用删）'
    }
    [pscustomobject]@{
        Key = 'python'; Name = 'Python'; Command = 'python'; Arguments = @('--version'); Pattern = '(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '3.10'; Recommend = '3.12'
        Purpose = '跑数据处理脚本、部分构建与证书工具'
        Install = 'winget install --id Python.Python.3.12 -e --source winget（装完确认没被应用商店占位符顶掉）'
        Undo = 'winget uninstall Python.Python.3.12'
    }
    [pscustomobject]@{
        Key = 'flutter'; Name = 'Flutter'; Command = 'flutter'; Arguments = @('--version'); Pattern = 'Flutter\s+(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '3.24'; Recommend = '3.24 以上，版本写进仓库锁定文件'
        Purpose = '做手机 / 桌面 App 才需要；不做 App 可以跳过'
        Install = '官方只给压缩包与 git 两种装法，见 install.ps1 的 flutter 段（含国内镜像变量说明）'
        Undo = '删掉 Flutter SDK 目录，并从 PATH 里删掉对应条目（install.ps1 不改 PATH，所以一般无需撤销）'
    }
    [pscustomobject]@{
        Key = 'dart'; Name = 'Dart'; Command = 'dart'; Arguments = @('--version'); Pattern = 'Dart SDK version:\s*(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '3.5'; Recommend = '随 Flutter 自带，不要单独装'
        Purpose = 'Dart 代码的格式化、静态检查、测试；随 Flutter 一起装'
        Install = '随 Flutter SDK 一起，不需要单独装'
        Undo = '随 Flutter 一起删'
    }
    [pscustomobject]@{
        Key = 'java'; Name = 'JDK'; Command = 'java'; Arguments = @('-version'); Pattern = 'version\s+"?(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '17'; Recommend = '17 或 21 LTS'
        Purpose = 'Android 构建、后端服务、部分企业工具；只写前端可以不装'
        Install = 'winget install --id EclipseAdoptium.Temurin.17.JDK -e --source winget'
        Undo = 'winget uninstall EclipseAdoptium.Temurin.17.JDK'
    }
    [pscustomobject]@{
        Key = 'docker'; Name = 'Docker'; Command = 'docker'; Arguments = @('--version'); Pattern = '(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '24.0'; Recommend = '最新稳定版'
        Purpose = '起数据库等本地依赖，让「我这能跑」少一半；不用容器可以不装'
        Install = 'winget install --id Docker.DockerDesktop -e --source winget（装完要手动启动一次）'
        Undo = 'winget uninstall Docker.DockerDesktop'
    }
    [pscustomobject]@{
        Key = 'code'; Name = 'VS Code'; Command = 'code'; Arguments = @('--version'); Pattern = '^(\d+)\.(\d+)(?:\.(\d+))?'
        Minimum = '1.80'; Recommend = '最新稳定版'
        Purpose = '写代码的编辑器；用别的编辑器同样可以，只是路径写法不同'
        Install = 'winget install --id Microsoft.VisualStudioCode -e --source winget'
        Undo = 'winget uninstall Microsoft.VisualStudioCode'
    }
)

# ---------------------------------------------------------------------------
# 逐项检查
# ---------------------------------------------------------------------------
$results = New-Object System.Collections.ArrayList

foreach ($def in $definitions) {

    if ($SkipFlutter -and ($def.Key -eq 'flutter' -or $def.Key -eq 'dart')) { continue }

    $result = [pscustomobject]@{
        Key     = $def.Key
        Name    = $def.Name
        Status  = 'missing'      # ok / warn / missing
        Version = ''
        Path    = ''
        Minimum = $def.Minimum
        Reason  = ''
        Install = $def.Install
        Undo    = $def.Undo
        Purpose = $def.Purpose
        Recommend = $def.Recommend
        Notes   = @()
    }

    # --- PowerShell 是脚本自己所在的宿主，不用去 PATH 里找 ---
    if ($def.Key -eq 'powershell') {
        $result.Version = $PSVersionTable.PSVersion.ToString()
        $result.Path = (Get-Process -Id $PID).Path
        if (Test-MinimumVersion $PSVersionTable.PSVersion $def.Minimum) {
            $result.Status = 'ok'
        } else {
            $result.Status = 'warn'
            $result.Reason = '版本低于 ' + $def.Minimum
        }
        [void]$results.Add($result)
        continue
    }

    $commandInfo = Get-Command $def.Command -ErrorAction SilentlyContinue
    if ($null -eq $commandInfo) {
        $result.Status = 'missing'
        $result.Reason = '未安装（或不在 PATH 里，见「常见故障对照表.md」第 1 条）'
        [void]$results.Add($result)
        continue
    }

    $result.Path = $commandInfo.Source
    if ([string]::IsNullOrEmpty($result.Path)) { $result.Path = $commandInfo.Definition }

    # --- Python 专有：Windows 自带的「应用商店占位符」会假装存在、跑起来静默失败 ---
    if ($def.Key -eq 'python') {
        $probe = Invoke-NativeCommand -FilePath $commandInfo.Source -ArgList $def.Arguments
        $looksLikeStoreStub = ($result.Path -like '*\WindowsApps\python*.exe')
        if ($looksLikeStoreStub -and ($probe.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($probe.Text))) {
            $result.Status = 'missing'
            $result.Reason = '只有 Windows 应用商店的占位符，真正的 Python 没有装（跑起来无声失败，退出码 ' + $probe.ExitCode + '）'
            $result.Notes += '修法：先装真正的 Python，再到「设置 → 应用 → 高级应用设置 → 应用执行别名」关掉 python.exe / python3.exe 两个别名。'
            $pyLauncher = Get-Command 'py' -ErrorAction SilentlyContinue
            if ($null -ne $pyLauncher) {
                $pyProbe = Invoke-NativeCommand -FilePath $pyLauncher.Source -ArgList @('-0p')
                $pyVersion = Get-VersionFromText -Text $pyProbe.Text -Pattern 'Python(\d+)\.(\d+)(?:\.(\d+))?'
                if ($null -ne $pyVersion) {
                    $result.Notes += ('不过 py 启动器能看到一个可用解释器：Python ' + $pyVersion.ToString() + '，可以直接用 `py` 代替 `python`。')
                }
            }
            [void]$results.Add($result)
            continue
        }
        $actual = Get-VersionFromText -Text $probe.Text -Pattern $def.Pattern
        if ($null -eq $actual) {
            $result.Status = 'warn'
            $result.Reason = '命令能跑，但读不出版本号，输出是：' + ($probe.Text -replace "`n", ' ')
            [void]$results.Add($result)
            continue
        }
        $result.Version = $actual.ToString()
        if (Test-MinimumVersion $actual $def.Minimum) { $result.Status = 'ok' } else { $result.Status = 'warn'; $result.Reason = '版本低于 ' + $def.Minimum }
        [void]$results.Add($result)
        continue
    }

    # --- 其余项：跑一次 --version，从输出里抠版本号 ---
    $probe = Invoke-NativeCommand -FilePath $commandInfo.Source -ArgList $def.Arguments
    $actual = Get-VersionFromText -Text $probe.Text -Pattern $def.Pattern

    if ($null -eq $actual) {
        $result.Status = 'warn'
        $result.Reason = '命令能跑，但读不出版本号（退出码 ' + $probe.ExitCode + '），输出：' + (($probe.Text -replace "`n", ' ').Trim())
        [void]$results.Add($result)
        continue
    }

    $result.Version = $actual.ToString()
    if (Test-MinimumVersion $actual $def.Minimum) {
        $result.Status = 'ok'
    } else {
        $result.Status = 'warn'
        $result.Reason = '版本低于 ' + $def.Minimum + '（推荐 ' + $def.Recommend + '）'
    }

    # --- Docker 专有：命令行装了 ≠ 引擎在跑，这是最常见的「明明装了却用不了」 ---
    if ($def.Key -eq 'docker' -and $result.Status -eq 'ok') {
        $daemon = Invoke-NativeCommand -FilePath $commandInfo.Source -ArgList @('info', '--format', '{{.ServerVersion}}')
        if ($daemon.ExitCode -ne 0) {
            $result.Status = 'warn'
            $result.Reason = '命令行装好了，但 Docker 引擎没在运行'
            $result.Notes += '修法：启动 Docker Desktop，等右下角鲸鱼图标变绿，再跑 `docker info` 确认没有报错。'
        } else {
            $result.Notes += ('引擎版本：' + $daemon.Text.Trim())
        }
    }

    [void]$results.Add($result)
}

# ---------------------------------------------------------------------------
# 输出
# ---------------------------------------------------------------------------
$requireSet = @()
foreach ($item in $Require) {
    if ([string]::IsNullOrWhiteSpace($item)) { continue }
    # 兼容 -Require 'git,node' 与 -Require git node 两种写法：
    # 从命令行用 powershell -File 传参时，逗号列表可能整体变成一个字符串，这里再拆一次。
    foreach ($part in ($item -split ',')) {
        $trimmed = $part.Trim().ToLower()
        if (-not [string]::IsNullOrWhiteSpace($trimmed)) { $requireSet += $trimmed }
    }
}

$failedRequired = @()
foreach ($key in $requireSet) {
    $hit = $results | Where-Object { $_.Key -eq $key }
    if ($null -eq $hit) {
        $failedRequired += ($key + '(未检查到)')
    } elseif ($hit.Status -ne 'ok') {
        $failedRequired += ($key + '(' + $(if ($hit.Status -eq 'missing') { '缺失' } else { '不可用' }) + ')')
    }
}

# ---- 当前目录是不是一个 Git 仓库：决定"下一步"先建仓库还是先拉代码 ----
# 先看当前目录有没有 .git（目录或 worktree 的 .git 文件都算），这样 git 没装也不会误判
$inRepo = Test-Path -LiteralPath (Join-Path (Get-Location).Path '.git')
if (-not $inRepo -and (Get-Command git -ErrorAction SilentlyContinue)) {
    try {
        $probe = & git rev-parse --is-inside-work-tree 2>$null
        if ($LASTEXITCODE -eq 0 -and "$probe".Trim() -eq 'true') { $inRepo = $true }
    } catch {
        $inRepo = $false
    }
}

if ($Json) {
    $payload = [pscustomobject]@{
        ComputerName   = $env:COMPUTERNAME
        CheckedAt      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        PowerShell     = $PSVersionTable.PSVersion.ToString()
        CurrentDirInGitRepo = $inRepo
        Required       = $requireSet
        RequiredPassed = ($failedRequired.Count -eq 0)
        FailedRequired = $failedRequired
        Items          = $results
    }
    $payload | ConvertTo-Json -Depth 5
    if ($failedRequired.Count -gt 0) { exit 1 }
    exit 0
}

$line = '=' * 74
Write-Output ''
Write-Output '环境自检（只检查，不改系统）'
Write-Output ('机器：' + $env:COMPUTERNAME + '    时间：' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '    PowerShell：' + $PSVersionTable.PSVersion.ToString())
Write-Output $line

$index = 0
$total = $results.Count
foreach ($item in $results) {
    $index++
    $symbol = switch ($item.Status) { 'ok' { '✅' } 'warn' { '⚠️' } default { '❌' } }
    $isRequired = $requireSet -contains $item.Key
    $tag = if ($isRequired) { '[必需]' } else { '[可选]' }
    Write-Output ''
    Write-Output ('[' + $index + '/' + $total + '] ' + $item.Name + ' ' + $tag + '  ' + $symbol)
    if ($item.Version) { Write-Output ('        实际版本：' + $item.Version + '（最低要求 ' + $item.Minimum + '，推荐 ' + $item.Recommend + '）') }
    if ($item.Path) { Write-Output ('        位置：    ' + $item.Path) }
    Write-Output ('        用途：    ' + $item.Purpose)
    if ($item.Reason) { Write-Output ('        判断：    ' + $item.Reason) }
    foreach ($note in $item.Notes) { Write-Output ('        补充：    ' + $note) }
    if ($item.Status -ne 'ok') {
        Write-Output ('        该装什么（脚本不替你执行，自己复制运行）：')
        Write-Output ('          ' + $item.Install)
        Write-Output ('        怎么撤销：' + $item.Undo)
    }
}

Write-Output ''
Write-Output $line
Write-Output '汇总'
Write-Output $line

$headers = @('项目', '状态', '最低要求', '实际版本', '说明')
$colNames = @(12, 9, 10, 16, 38)
$head = ''
$sep = ''
for ($i = 0; $i -lt $headers.Count; $i++) {
    $head += Format-Cell $headers[$i] $colNames[$i]
    $sep += ('-' * $colNames[$i])
}
Write-Output $head.TrimEnd()
Write-Output $sep

foreach ($item in $results) {
    $symbol = switch ($item.Status) { 'ok' { '✅ 可用' } 'warn' { '⚠️ 待修' } default { '❌ 缺失' } }
    $note = ''
    if ($item.Status -eq 'ok') { $note = $item.Purpose }
    else { $note = $item.Reason }
    $row = (Format-Cell $item.Name $colNames[0]) +
           (Format-Cell $symbol $colNames[1]) +
           (Format-Cell $item.Minimum $colNames[2]) +
           (Format-Cell $(if ($item.Version) { $item.Version } else { '-' }) $colNames[3] -Truncate) +
           (Format-Cell $note $colNames[4] -Truncate)
    Write-Output $row.TrimEnd()
}

Write-Output $sep

$okCount = @($results | Where-Object { $_.Status -eq 'ok' }).Count
$warnCount = @($results | Where-Object { $_.Status -eq 'warn' }).Count
$missCount = @($results | Where-Object { $_.Status -eq 'missing' }).Count
Write-Output ('合计：✅ ' + $okCount + ' 项可用 / ⚠️ ' + $warnCount + ' 项待修 / ❌ ' + $missCount + ' 项缺失')

Write-Output ''
Write-Output ('必需项（' + ($requireSet -join ', ') + '）：')
if ($failedRequired.Count -eq 0) {
    Write-Output '  ✅ 最小可开工条件已满足：拉代码、装依赖、提 PR 这套流程能跑通。'
    if ($inRepo) {
        Write-Output '  下一步：当前目录已经是 Git 仓库 → 按「新机器从零到能干活.md」第 12 步装依赖、把项目跑起来（没有 package.json 就跳过）。'
    } else {
        Write-Output '  下一步（当前目录还没有 .git，还不是一个仓库）：'
        Write-Output '    ① 先看见界面：双击 toolkit\03-代码脚手架\hello\index.html，这就是你的第一个界面。'
        Write-Output '       开工标准：30 分钟内，屏幕上出现一个能看见、能点、能说的界面。'
        Write-Output '    ② 再建骨架：按 toolkit\03-代码脚手架\starter\README.md 复制骨架、git init、提第一个 PR。'
        Write-Output '    ③ 加入别人的已有项目：按「新机器从零到能干活.md」第 10 步 clone，没有权限就找带你的人开。'
    }
} else {
    Write-Output ('  ❌ 最小可开工条件还不满足，缺：' + ($failedRequired -join '、'))
    Write-Output '  下一步：按上面每项给的安装命令补齐；不会手动执行就交给 install.ps1 的 dry-run 打印再复制。'
}
Write-Output ''
Write-Output '提示：本脚本只做了「装没装、版本够不够」，没验证「项目能不能跑」。'
Write-Output '     项目能不能跑要看仓库里的环境文档和依赖安装结果，见「新机器从零到能干活.md」。'

if ($failedRequired.Count -gt 0) { exit 1 }
exit 0
