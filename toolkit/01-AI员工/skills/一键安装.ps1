<#
.SYNOPSIS
    把本工具包里的 AI 技能装进技能目录。默认只打印，不执行。

.DESCRIPTION
    ⚠ 这个脚本会改什么：把你确认要装的技能文件夹，复制到 AI 的技能目录（默认
      C:\Users\<你>\.agents\skills\）。它不联网、不改系统设置、不改注册表、不删任何东西。

    ⚠ 怎么撤销：脚本跑完会把「这次新复制的每个路径」列出来。要撤销就逐个删掉那些路径；
      或者删掉整个目标目录（只有在你确认里面没有别的技能时才这么做）。
      一次性撤销写法（把 <路径> 换成列表里的一条）：
          Remove-Item -LiteralPath '<路径>' -Recurse -Force

    默认（不带 -Apply）只打印它会执行的命令，不动一个文件。加 -Apply 才真的复制。

    装什么：
      1. 随包原创技能取自 skills\自有\ 下包含 SKILL.md 的目录，保留各自的 LICENSE。
      2. 你自己下载的第三方技能：用 -Sources 指向存放目录，脚本会把其中带 SKILL.md 的
         子目录一并安装。第三方技能不随包提供（上游会更新，只记来源，见 skills\清单.md）。

.PARAMETER Dest
    AI 技能目录。默认 "$env:USERPROFILE\.agents\skills"。
    Codex 常见目录是 "$env:USERPROFILE\.codex\skills"，用 -Dest 指定。

.PARAMETER Sources
    额外要安装的技能所在目录，可给多个。只装里面带 SKILL.md 的一级子目录。

.PARAMETER Apply
    真的执行复制。不加就只打印。

.PARAMETER List
    只列清单（技能名、来源、体积），不打印复制命令。

.EXAMPLE
    .\一键安装.ps1
    看它会装什么（不动任何文件）。

.EXAMPLE
    .\一键安装.ps1 -Apply
    装进默认技能目录。

.EXAMPLE
    .\一键安装.ps1 -Dest "$env:USERPROFILE\.codex\skills" -Sources 'D:\下载\skills-bundle' -Apply
    装进 Codex 技能目录，并顺带装下载来的第三方技能包。
#>

[CmdletBinding()]
param(
    [string]$Dest = "$env:USERPROFILE\.agents\skills",
    [string[]]$Sources = @(),
    [switch]$Apply,
    [switch]$List
)

# 中文路径与中文输出：显式设 UTF-8，否则 PowerShell 5.1 会乱码
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$ErrorActionPreference = 'Stop'

function Write-Line { param([string]$Text = '') Write-Host $Text }

function Get-SkillDirs {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    Get-ChildItem -LiteralPath $Path -Directory -Force |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') }
}

function Get-DirSize {
    param([string]$Path)
    $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue |
            Measure-Object Length -Sum).Sum
    if (-not $sum) { return '0 KB' }
    return ([math]::Round($sum / 1KB, 1).ToString() + ' KB')
}

Write-Line '================================================================'
Write-Line ' AI 技能安装（默认只看不装）'
Write-Line '================================================================'
Write-Line ("会改什么：把下面列出的技能文件夹复制到 -> " + $Dest)
Write-Line '不会做什么：不联网、不改系统设置、不删任何文件、不覆盖已存在的技能目录。'
Write-Line '怎么撤销：脚本结尾会列出这次新复制的每个路径，逐个 Remove-Item 即可。'
Write-Line ''

# 目标目录现状
if (Test-Path -LiteralPath $Dest) {
    $existing = @(Get-ChildItem -LiteralPath $Dest -Directory -Force -ErrorAction SilentlyContinue)
    Write-Line ("目标目录已存在，当前有 " + $existing.Count + " 个技能目录。")
} else {
    Write-Line '目标目录还不存在。'
}
Write-Line ''

# 组计划
$plan = New-Object System.Collections.ArrayList

$ownRoot = Join-Path $PSScriptRoot '自有'
$ownDirs = @(Get-SkillDirs -Path $ownRoot)
foreach ($d in $ownDirs) {
    [void]$plan.Add([pscustomobject]@{ Name = $d.Name; From = $d.FullName; Kind = '自有'; Size = (Get-DirSize -Path $d.FullName) })
}
if ($ownDirs.Count -eq 0) {
    Write-Line ('未找到自有技能目录：' + $ownRoot)
}

foreach ($s in $Sources) {
    if (-not (Test-Path -LiteralPath $s)) {
        Write-Line ('跳过不存在的来源目录：' + $s)
        continue
    }
    $found = @(Get-SkillDirs -Path $s)
    if ($found.Count -eq 0) {
        Write-Line ('该来源目录下没有带 SKILL.md 的子目录：' + $s)
        continue
    }
    foreach ($d in $found) {
        [void]$plan.Add([pscustomobject]@{ Name = $d.Name; From = $d.FullName; Kind = '第三方'; Size = (Get-DirSize -Path $d.FullName) })
    }
}

if ($plan.Count -eq 0) {
    Write-Line ''
    Write-Line '没有可装的技能：自有技能目录是空的，也没给 -Sources。'
    Write-Line '要装第三方技能，先看 skills\清单.md 核来源，再下载到本地目录，用 -Sources 指向它。'
    exit 1
}

Write-Line '----------------------------------------------------------------'
Write-Line ('待装技能共 ' + $plan.Count + ' 个：')
Write-Line ''
$fmt = '{0,-32} {1,-8} {2,10}  {3}'
Write-Line ($fmt -f '技能名', '来源', '体积', '来自')
Write-Line ($fmt -f ('-' * 30), ('-' * 6), ('-' * 9), ('-' * 40))
foreach ($p in $plan) {
    Write-Line ($fmt -f $p.Name, $p.Kind, $p.Size, $p.From)
}
Write-Line ''

if ($List) {
    Write-Line '（-List 模式：只列清单，不打印复制命令，也不执行。）'
    exit 0
}

# 计划动作：已存在的跳过，绝不覆盖
$todo = New-Object System.Collections.ArrayList
$skip = New-Object System.Collections.ArrayList
foreach ($p in $plan) {
    $target = Join-Path $Dest $p.Name
    if (Test-Path -LiteralPath $target) {
        [void]$skip.Add($target)
    } else {
        [void]$todo.Add([pscustomobject]@{ Name = $p.Name; From = $p.From; To = $target })
    }
}

Write-Line '----------------------------------------------------------------'
Write-Line ('将复制 ' + $todo.Count + ' 个，跳过（已存在，不覆盖）' + $skip.Count + ' 个。')
Write-Line ''

foreach ($t in $todo) {
    Write-Line ('  Copy-Item -LiteralPath ''' + $t.From + ''' -Destination ''' + $Dest + ''' -Recurse')
}
foreach ($s in $skip) {
    Write-Line ('  [跳过] 已存在：' + $s)
}
Write-Line ''

if (-not $Apply) {
    Write-Line '这是「只看不装」模式，没有动任何文件。'
    Write-Line '确认上面没问题后，加 -Apply 再跑一次：'
    Write-Line ('    ' + $MyInvocation.MyCommand.Path + ' -Apply')
    if ($Dest -ne "$env:USERPROFILE\.agents\skills") {
        Write-Line ('    （本次目标目录：' + $Dest + '）')
    }
    exit 0
}

# 执行
Write-Line '开始复制……'
if (-not (Test-Path -LiteralPath $Dest)) {
    New-Item -ItemType Directory -Force -Path $Dest | Out-Null
    Write-Line ('已创建目标目录：' + $Dest)
}

$done = New-Object System.Collections.ArrayList
$failed = New-Object System.Collections.ArrayList
foreach ($t in $todo) {
    try {
        Copy-Item -LiteralPath $t.From -Destination $t.To -Recurse -Force -ErrorAction Stop
        [void]$done.Add($t.To)
        Write-Line ('  [完成] ' + $t.Name)
    } catch {
        [void]$failed.Add(($t.Name + ' -> ' + $_.Exception.Message))
        Write-Line ('  [失败] ' + $t.Name + '：' + $_.Exception.Message)
    }
}

Write-Line ''
Write-Line '----------------------------------------------------------------'
Write-Line ('结果：成功 ' + $done.Count + ' 个，失败 ' + $failed.Count + ' 个，跳过 ' + $skip.Count + ' 个。')

if ($done.Count -gt 0) {
    Write-Line ''
    Write-Line '这次新复制的路径（要撤销就逐个删）：'
    foreach ($d in $done) { Write-Line ('  ' + $d) }
    Write-Line ''
    Write-Line '撤销示例：'
    foreach ($d in $done) { Write-Line ('  Remove-Item -LiteralPath ''' + $d + ''' -Recurse -Force') }
}

Write-Line ''
Write-Line '怎么确认装上了：'
Write-Line ('  (Get-ChildItem ''' + $Dest + ''' -Directory).Count')
if ($done.Count -gt 0) {
    $first = $done[0]
    Write-Line ('  Get-Content ''' + (Join-Path $first 'SKILL.md') + ''' -Encoding UTF8 -TotalCount 3')
}
Write-Line '  然后重开一个 AI 会话，问它「你现在有哪些技能可用」——它能报出名字才算真装上。'
Write-Line ''

if ($failed.Count -gt 0) {
    Write-Line '有失败项，逐个看清楚原因再重试（常见：目标被占用、权限不足、磁盘满）。'
    exit 1
}
exit 0
