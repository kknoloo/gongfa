#Requires -Version 5.1
<#
.SYNOPSIS
  通用仓库体检脚本（只读）：大文件、被跟踪的产物、疑似密钥、TODO 数量、未跟踪临时文件。

.DESCRIPTION
  只读脚本：只运行 git 查询、读取文件内容、读取文件元数据。
  不写文件、不改配置、不删文件、不装依赖、不访问网络，因此不需要 -Apply，也没有撤销步骤。

  输出分三级：
    致命 —— 必须处理，退出码 1（产物被跟踪、密钥被跟踪、大文件超上限）
    警告 —— 应尽快处理（5–10 MB 文件、忽略规则缺 .env、未跟踪的临时文件）
    提示 —— 了解即可（TODO 数量、普通未跟踪文件）

  兼容 Windows PowerShell 5.1；中文路径安全。

.PARAMETER Path
  仓库根目录，默认当前目录。不是 git 仓库也能跑（只做文件系统级检查）。

.PARAMETER LargeFileMb
  大文件阈值（MB），默认 10。超过即「致命」。

.PARAMETER WarnFileMb
  体积预警阈值（MB），默认 5。介于两者之间报「警告」。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File 脚本\doctor-repo.ps1 -Path 'D:\你的项目'

.NOTES
  退出码：0 = 无致命项；1 = 至少一项致命；5 = 路径不存在或环境错误。
  这个脚本只报「文件名像密钥」，不做内容级密钥扫描；内容级扫描请用项目自己的安全工具。
#>
[CmdletBinding()]
param(
    [string]$Path = '.',
    [int]$LargeFileMb = 10,
    [int]$WarnFileMb = 5
)

$ErrorActionPreference = 'Stop'

# 中文输出统一走 UTF-8，避免 Windows PowerShell 5.1 控制台按本地代码页显示成乱码。
try { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } catch { }
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

if (-not (Test-Path -LiteralPath $Path)) {
    Write-Host "路径不存在：$Path" -ForegroundColor Red
    exit 5
}
$root = (Resolve-Path -LiteralPath $Path).ProviderPath
if (-not (Test-Path -LiteralPath $root -PathType Container)) {
    Write-Host "不是目录：$root" -ForegroundColor Red
    exit 5
}

$largeBytes = [int64]$LargeFileMb * 1MB
$warnBytes = [int64]$WarnFileMb * 1MB
$findings = New-Object System.Collections.ArrayList

function Add-Finding {
    param([string]$Level, [string]$Area, [string]$Message)
    [void]$findings.Add([pscustomobject]@{ Level = $Level; Area = $Area; Message = $Message })
}

function Format-Size {
    param([int64]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    return ('{0:N2} MB' -f ($Bytes / 1MB))
}

# Windows PowerShell 5.1 在 $ErrorActionPreference=Stop 时，会把原生命令写到 stderr 的
# 普通提示当成终止性错误。git 在非仓库目录一定会往 stderr 写一行，所以这里统一包一层。
function Invoke-Git {
    param([string]$At, [string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = @(& git -C $At @Arguments 2>$null)
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    if ($null -eq $code) { $code = -1 }
    return [pscustomobject]@{ Lines = $lines; ExitCode = $code }
}

# ---------- 判断是不是 git 仓库 ----------
$isGit = $false
$head = ''
$gitOk = $null -ne (Get-Command git -ErrorAction SilentlyContinue)
if ($gitOk) {
    $topResult = Invoke-Git -At $root -Arguments @('rev-parse', '--show-toplevel')
    $top = ($topResult.Lines -join "`n").Trim()
    if ($topResult.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($top)) {
        $isGit = $true
        $root = $top
        $headResult = Invoke-Git -At $root -Arguments @('rev-parse', '--short', 'HEAD')
        $head = ($headResult.Lines -join "`n").Trim()
    }
}

Write-Host ''
Write-Host '=== 仓库体检（只读） ===' -ForegroundColor Cyan
Write-Host "仓库根目录: $root"
Write-Host "Git 仓库: $(if ($isGit) { '是' } else { '否（只做文件系统级检查）' })"
if ($head) { Write-Host "当前提交: $head" }
Write-Host "阈值: 大文件 > $LargeFileMb MB（致命），$WarnFileMb–$LargeFileMb MB（警告）"
Write-Host '本脚本只读：不写文件、不改配置、不删文件、不装依赖。'

# ---------- 收集被跟踪文件（路径 + 体积）----------
$tracked = New-Object System.Collections.ArrayList
$trackedTotalBytes = [int64]0
if ($isGit) {
    $lsTree = Invoke-Git -At $root -Arguments @('-c', 'core.quotepath=false', 'ls-tree', '-r', '-l', '-z', 'HEAD')
    $raw = ($lsTree.Lines -join '')
    if ($lsTree.ExitCode -eq 0 -and -not [string]::IsNullOrEmpty($raw)) {
        foreach ($entry in $raw.Split([char]0, [System.StringSplitOptions]::None)) {
            if ([string]::IsNullOrEmpty($entry)) { continue }
            $tab = $entry.IndexOf("`t")
            if ($tab -lt 0) { continue }
            $meta = $entry.Substring(0, $tab)
            $filePath = $entry.Substring($tab + 1)
            $parts = $meta -split '\s+'
            if ($parts.Count -lt 4) { continue }
            if ($parts[1] -ne 'blob') { continue }   # 子模块（commit）没有体积，跳过
            $size = [int64]0
            if (-not [int64]::TryParse($parts[3], [ref]$size)) { continue }
            [void]$tracked.Add([pscustomobject]@{ Path = $filePath; Bytes = $size })
            $trackedTotalBytes += $size
        }
    } elseif ($lsTree.ExitCode -ne 0) {
        Add-Finding '警告' 'Git' '读不到 HEAD 的文件清单（可能是空仓库或浅克隆），本轮跳过「被跟踪文件」相关检查。'
    }
}

Write-Host ("被跟踪文件: {0} 个，合计 {1}" -f $tracked.Count, (Format-Size $trackedTotalBytes))

# ---------- 1. 大文件 ----------
$largeList = @($tracked | Where-Object { $_.Bytes -gt $largeBytes } | Sort-Object Bytes -Descending)
$warnList = @($tracked | Where-Object { $_.Bytes -gt $warnBytes -and $_.Bytes -le $largeBytes } | Sort-Object Bytes -Descending)
foreach ($item in ($largeList | Select-Object -First 10)) {
    Add-Finding '致命' '大文件' ("{0}（{1}），超过 {2} MB 上限；从这个文件不该进版本库，改用归档或对象存储。" -f $item.Path, (Format-Size $item.Bytes), $LargeFileMb)
}
if ($largeList.Count -gt 10) {
    Add-Finding '致命' '大文件' ("另有 {0} 个超大文件未逐条列出。" -f ($largeList.Count - 10))
}
foreach ($item in ($warnList | Select-Object -First 10)) {
    Add-Finding '警告' '大文件' ("{0}（{1}），已接近上限；确认是否必须进版本库。" -f $item.Path, (Format-Size $item.Bytes))
}

if (-not $isGit) {
    # 非 git 目录：直接扫磁盘，跳过 .git 与常见依赖目录，避免又慢又吵。
    $skipDirs = @('.git', 'node_modules', '.venv', 'venv', '.dart_tool', '.gradle')
    $fsLarge = @()
    foreach ($file in (Get-ChildItem -LiteralPath $root -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        $relative = $file.FullName.Substring($root.Length).TrimStart('\', '/')
        $skip = $false
        foreach ($dir in $skipDirs) {
            if ($relative -match ('(^|[\\/])' + [regex]::Escape($dir) + '([\\/]|$)')) { $skip = $true; break }
        }
        if ($skip) { continue }
        if ($file.Length -gt $warnBytes) { $fsLarge += $file }
    }
    foreach ($file in ($fsLarge | Sort-Object Length -Descending | Select-Object -First 10)) {
        $level = '警告'
        if ($file.Length -gt $largeBytes) { $level = '致命' }
        Add-Finding $level '大文件' ("{0}（{1}）" -f $file.FullName, (Format-Size $file.Length))
    }
}

# ---------- 2. 被跟踪的产物目录 ----------
$artifactDirs = @(
    [pscustomobject]@{ Name = 'node_modules'; Regex = '(^|/)node_modules/' },
    [pscustomobject]@{ Name = 'dist';         Regex = '(^|/)dist/' },
    [pscustomobject]@{ Name = 'build';        Regex = '(^|/)build/' },
    [pscustomobject]@{ Name = 'output';       Regex = '(^|/)output/' },
    [pscustomobject]@{ Name = 'target';       Regex = '(^|/)target/' },
    [pscustomobject]@{ Name = 'coverage';     Regex = '(^|/)coverage/' },
    [pscustomobject]@{ Name = '__pycache__';  Regex = '(^|/)__pycache__/' },
    [pscustomobject]@{ Name = '.dart_tool';   Regex = '(^|/)\.dart_tool/' },
    [pscustomobject]@{ Name = '.gradle';      Regex = '(^|/)\.gradle/' },
    [pscustomobject]@{ Name = '.next';        Regex = '(^|/)\.next/' },
    [pscustomobject]@{ Name = 'Pods';         Regex = '(^|/)Pods/' }
)
if ($isGit -and $tracked.Count -gt 0) {
    $artifactTotal = 0
    foreach ($artifact in $artifactDirs) {
        $hits = @($tracked | Where-Object { $_.Path -match $artifact.Regex })
        if ($hits.Count -eq 0) { continue }
        $artifactTotal += $hits.Count
        $samples = ($hits | Select-Object -First 3 | ForEach-Object { $_.Path }) -join '；'
        Add-Finding '致命' '被跟踪的产物' ("{0} 个文件在 {1}/ 下被跟踪（例：{2}）。构建产物不许进仓库：把它们移出索引（git rm --cached）并确认忽略规则真的命中。" -f $hits.Count, $artifact.Name, $samples)
    }
    if ($artifactTotal -eq 0) {
        Add-Finding '提示' '被跟踪的产物' '没有发现常见产物目录被跟踪。'
    }
}

# ---------- 3. 疑似密钥文件（只看文件名）----------
function Test-SecretName {
    param([string]$FileName)
    if ($FileName -match '^\.env$') { return $true }
    if ($FileName -match '^\.env\.' -and $FileName -notmatch '\.(example|sample|template|dist)$') { return $true }
    if ($FileName -match '^id_(rsa|dsa|ecdsa|ed25519)$') { return $true }
    if ($FileName -match '\.(pem|key|pfx|p12|keystore|jks)$') { return $true }
    return $false
}

$secretHits = @()
if ($isGit) {
    foreach ($item in $tracked) {
        $leaf = ($item.Path -split '/')[-1]
        if (Test-SecretName $leaf) { $secretHits += $item.Path }
    }
} else {
    foreach ($file in (Get-ChildItem -LiteralPath $root -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        if ($file.FullName -match '[\\/]\.git[\\/]') { continue }
        if (Test-SecretName $file.Name) { $secretHits += $file.FullName }
    }
}
foreach ($hit in ($secretHits | Select-Object -First 10)) {
    Add-Finding '致命' '疑似密钥' ("{0} 被跟踪（或存在于仓库目录）。真实密钥不许进版本库：先作废/轮换，再从历史里清掉。" -f $hit)
}
if ($secretHits.Count -gt 10) {
    Add-Finding '致命' '疑似密钥' ("另有 {0} 个疑似密钥文件未逐条列出。" -f ($secretHits.Count - 10))
}
if ($secretHits.Count -eq 0) {
    Add-Finding '提示' '疑似密钥' '没有发现 .env / id_rsa / *.pem 这类文件名。'
}

if ($isGit) {
    $gitignorePath = Join-Path $root '.gitignore'
    if (-not (Test-Path -LiteralPath $gitignorePath)) {
        Add-Finding '警告' '忽略规则' '仓库没有 .gitignore；至少把 .env、构建产物目录、依赖目录写进去。'
    } else {
        $ignoreText = [System.IO.File]::ReadAllText($gitignorePath, [System.Text.Encoding]::UTF8)
        if ($ignoreText -notmatch '(?m)^\s*\.env') {
            Add-Finding '警告' '忽略规则' '.gitignore 里没有 .env 规则；一次 git add -A 就可能把真实配置提交进去。'
        }
    }
}

# ---------- 4. TODO / FIXME 数量 ----------
$todoLines = @()
if ($isGit) {
    $grepResult = Invoke-Git -At $root -Arguments @('grep', '-n', '-I', '-E', 'TODO|FIXME', '--', '.')
    if ($grepResult.ExitCode -eq 0) { $todoLines = @($grepResult.Lines) } else { $todoLines = @() }
} else {
    foreach ($file in (Get-ChildItem -LiteralPath $root -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        if ($file.FullName -match '[\\/]\.git[\\/]') { continue }
        if ($file.Length -gt 2MB) { continue }
        $matches = Select-String -LiteralPath $file.FullName -Pattern 'TODO|FIXME' -ErrorAction SilentlyContinue
        foreach ($m in $matches) {
            $todoLines += ("{0}:{1}:{2}" -f $file.FullName.Substring($root.Length).TrimStart('\', '/'), $m.LineNumber, $m.Line.Trim())
        }
    }
}

$todoTotal = $todoLines.Count
$todoByFile = @{}
foreach ($line in $todoLines) {
    $filePart = ($line -split ':', 2)[0]
    if ($todoByFile.ContainsKey($filePart)) { $todoByFile[$filePart]++ } else { $todoByFile[$filePart] = 1 }
}
$todoTop = ''
if ($todoByFile.Count -gt 0) {
    $todoTop = (($todoByFile.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 5 | ForEach-Object { "{0}（{1}）" -f $_.Key, $_.Value }) -join '；')
}
if ($todoTotal -eq 0) {
    Add-Finding '提示' 'TODO' '代码里没有 TODO / FIXME。'
} else {
    Add-Finding '提示' 'TODO' ("代码里有 {0} 处 TODO / FIXME，分布在 {1} 个文件；最多的是：{2}。这只是观察指标，不是门禁。" -f $todoTotal, $todoByFile.Count, $todoTop)
}

# ---------- 5. 未跟踪文件与临时文件 ----------
if ($isGit) {
    $statusResult = Invoke-Git -At $root -Arguments @('-c', 'core.quotepath=false', 'status', '--porcelain=v1', '--untracked-files=normal')
    $statusLines = @($statusResult.Lines)
    $untracked = @()
    foreach ($line in $statusLines) {
        if ($line.StartsWith('??')) {
            $untracked += $line.Substring(3).Trim()
        }
    }
    $tempRegex = '\.(tmp|temp|log|bak|orig|rej|swp)$|^~\$|(^|/)(Thumbs\.db|\.DS_Store|desktop\.ini)$'
    $tempFiles = @($untracked | Where-Object { $_ -match $tempRegex })
    $otherUntracked = @($untracked | Where-Object { $_ -notmatch $tempRegex })

    foreach ($item in ($tempFiles | Select-Object -First 10)) {
        Add-Finding '警告' '未跟踪临时文件' ("{0} 是临时/日志/备份文件且没有被忽略；加进 .gitignore，别让 git add -A 收进去。" -f $item)
    }
    if ($tempFiles.Count -gt 10) {
        Add-Finding '警告' '未跟踪临时文件' ("另有 {0} 个临时文件未逐条列出。" -f ($tempFiles.Count - 10))
    }
    if ($otherUntracked.Count -gt 0) {
        $samples = (($otherUntracked | Select-Object -First 5) -join '；')
        Add-Finding '提示' '未跟踪文件' ("有 {0} 个未跟踪文件/目录，例：{1}。提交前确认哪些该进仓库、哪些该忽略。" -f $otherUntracked.Count, $samples)
    } elseif ($tempFiles.Count -eq 0) {
        Add-Finding '提示' '未跟踪文件' '工作区没有未跟踪文件。'
    }
}

# ---------- 输出分级结果 ----------
$levels = @(
    @{ Name = '致命'; Color = 'Red' },
    @{ Name = '警告'; Color = 'Yellow' },
    @{ Name = '提示'; Color = 'Gray' }
)
$counts = @{}
foreach ($level in $levels) {
    $items = @($findings | Where-Object { $_.Level -eq $level.Name })
    $counts[$level.Name] = $items.Count
    Write-Host ''
    Write-Host ("--- {0}（{1}）---" -f $level.Name, $items.Count) -ForegroundColor $level.Color
    if ($items.Count -eq 0) {
        Write-Host '（无）'
        continue
    }
    foreach ($item in $items) {
        Write-Host ("[{0}] {1}：{2}" -f $item.Level, $item.Area, $item.Message) -ForegroundColor $level.Color
    }
}

$fatalCount = [int]$counts['致命']
Write-Host ''
Write-Host '=== 汇总 ===' -ForegroundColor Cyan
Write-Host ("致命 {0} / 警告 {1} / 提示 {2}" -f $fatalCount, $counts['警告'], $counts['提示'])
if ($fatalCount -gt 0) {
    Write-Host '结论：有致命项，提交或发布前必须处理。' -ForegroundColor Red
    exit 1
}
Write-Host '结论：没有致命项。警告项按项目节奏处理，提示项不用管。' -ForegroundColor Green
exit 0
