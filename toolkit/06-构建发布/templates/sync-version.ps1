#Requires -Version 5.1
<#
.SYNOPSIS
  单一版本源同步模板：一个版本文件 → 同步到各端清单。默认 dry-run。

.DESCRIPTION
  版本源默认是仓库根目录的 version.json：
    { "version": "1.2.3", "build": 4 }
  也接受纯文本版本源（文件里只有一行 1.2.3，build 按 0 算）。

  脚本按文件分组改写，每个文件只写一次；任何一步失败会用备份还原全部文件。
  默认只打印计划，加 -Apply 才真正写文件。

  边界（必读）：
    - 不同技术栈的清单格式不同，$mappings 里的 Pattern / Replace 是示例，必须按你的项目改。
    - 一条映射只允许匹配到 1 处；匹配到多处直接报错，避免改错字段。
    - 标了 Monotonic 的映射（如 versionCode）只许增不许减；降版本号会让已装设备无法升级。
    - 脚本不会替你打 tag；tag 与版本文件的一致性由发布人核对。

  兼容 Windows PowerShell 5.1。

.PARAMETER VersionFile
  版本源文件，默认 <仓库根>\version.json。

.PARAMETER Apply
  真正写文件。不加时是 dry-run，只打印计划。

.PARAMETER Strict
  目标文件缺失时直接报错。默认是跳过并提示（多端项目不一定每端都在本机）。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\sync-version.ps1

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\sync-version.ps1 -Apply

.NOTES
  退出码：0 成功；2 版本源或映射配置错误；3 拒绝降级；5 写文件失败并已回滚。
#>
[CmdletBinding()]
param(
    [string]$VersionFile = '',
    [switch]$Apply,
    [switch]$Strict
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } catch { }
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

function Fail {
    param([string]$Message, [int]$Code)
    Write-Host ''
    Write-Host "错误：$Message" -ForegroundColor Red
    exit $Code
}

function Read-Text {
    param([string]$FilePath)
    return [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
}

function Write-Text {
    param([string]$FilePath, [string]$Text)
    [System.IO.File]::WriteAllText($FilePath, $Text, [System.Text.UTF8Encoding]::new($false))
}

# =====================================================================
# 按你的项目改这里：每条映射 = 一个文件里的一个版本字段
#   File          相对仓库根的文件路径
#   Label         打印用的人话名字
#   Pattern       正则；必须只匹配 1 处
#   Replace       替换文本；可用占位符 {version} {build} {version_build} {numeric_code}
#   Monotonic     $true 表示替换出来的数字只许比原值大（用于 versionCode）
#   NumberPattern Monotonic 为 $true 时必填，用来取出旧值和新值里的数字
# =====================================================================
$mappings = @(
    @{
        File          = 'package.json'
        Label         = 'Node 包清单（例）'
        Pattern       = '"version"\s*:\s*"[^"]*"'
        Replace       = '"version": "{version}"'
        Monotonic     = $false
        NumberPattern = ''
    },
    @{
        File          = 'app/pubspec.yaml'
        Label         = 'Flutter 应用清单（例）'
        Pattern       = '(?m)^version:[ \t]*[^\r\n]*'
        Replace       = 'version: {version}+{build}'
        Monotonic     = $false
        NumberPattern = ''
    },
    @{
        File          = 'app/AppScope/app.json5'
        Label         = '鸿蒙应用清单 versionName（例）'
        Pattern       = '"versionName"\s*:\s*"[^"]*"'
        Replace       = '"versionName": "{version}"'
        Monotonic     = $false
        NumberPattern = ''
    },
    @{
        File          = 'app/AppScope/app.json5'
        Label         = '鸿蒙应用清单 versionCode（例，只增不减）'
        Pattern       = '"versionCode"\s*:\s*\d+'
        Replace       = '"versionCode": {numeric_code}'
        Monotonic     = $true
        NumberPattern = '"versionCode"\s*:\s*(\d+)'
    },
    @{
        File          = 'VERSION'
        Label         = '纯文本版本文件（例）'
        Pattern       = '(?m)^[^\r\n]+'
        Replace       = '{version}'
        Monotonic     = $false
        NumberPattern = ''
    }
)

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

# ---------- 定位仓库根 ----------
$startDir = (Get-Location).ProviderPath
$root = ''
if ($null -ne (Get-Command git -ErrorAction SilentlyContinue)) {
    $probe = Invoke-Git -At $startDir -Arguments @('rev-parse', '--show-toplevel')
    $top = ($probe.Lines -join "`n").Trim()
    if ($probe.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($top)) {
        $root = $top
    }
}
if ([string]::IsNullOrWhiteSpace($root)) {
    $root = Split-Path -Parent $PSScriptRoot
    if ([string]::IsNullOrWhiteSpace($root)) { $root = $startDir }
}
if ([string]::IsNullOrWhiteSpace($VersionFile)) {
    $VersionFile = Join-Path $root 'version.json'
}
if (-not (Test-Path -LiteralPath $VersionFile)) {
    Fail "找不到版本源文件：$VersionFile。先建一个 version.json，内容如 { ""version"": ""1.2.3"", ""build"": 1 }。" 2
}

# ---------- 读版本源 ----------
$rawVersion = Read-Text $VersionFile
$version = ''
$build = 0
if ($rawVersion.TrimStart().StartsWith('{')) {
    try {
        $meta = $rawVersion | ConvertFrom-Json
    } catch {
        Fail "版本源不是合法 JSON：$($_.Exception.Message)" 2
    }
    $version = [string]$meta.version
    if ($null -ne $meta.build -and [string]$meta.build -ne '') {
        $buildText = [string]$meta.build
        if ($buildText -notmatch '^\d+$') { Fail "version.json 的 build 必须是非负整数，实际为 '$buildText'。" 2 }
        $build = [int]$buildText
    }
} else {
    $version = $rawVersion.Trim()
    $build = 0
}
if ($version -notmatch '^(\d+)\.(\d+)\.(\d+)$') {
    Fail "版本号必须是 x.y.z 三段数字，实际为 '$version'。" 2
}
$major = [int]$Matches[1]
$minor = [int]$Matches[2]
$patch = [int]$Matches[3]
# 这个编码公式是示例（鸿蒙 / 安卓常见做法）；你的平台规则不同就改这一行。
$numericCode = ($major * 1000000) + ($minor * 10000) + ($patch * 100) + $build
$versionBuild = "$version+$build"

function Expand-Template {
    param([string]$Template)
    $result = $Template
    $result = $result.Replace('{version_build}', $versionBuild)
    $result = $result.Replace('{version}', $version)
    $result = $result.Replace('{build}', [string]$build)
    $result = $result.Replace('{numeric_code}', [string]$numericCode)
    return $result
}

Write-Host ''
Write-Host '=== 版本同步（默认 dry-run） ===' -ForegroundColor Cyan
Write-Host "仓库根: $root"
Write-Host "版本源: $VersionFile"
Write-Host "目标版本: $version（build $build）/ version_build=$versionBuild / numeric_code=$numericCode"
Write-Host ''
Write-Host '会动什么：只改下面列出的文件（加 -Apply 时）'
Write-Host '怎么撤销：-Apply 时每个文件先备份为 <文件名>.syncversion.bak；失败自动还原，成功后删除备份。'
Write-Host '          已经提交的改动用 git checkout -- <文件> 撤回。'

# ---------- 按文件分组 ----------
$fileOrder = New-Object System.Collections.ArrayList
$fileMappings = @{}
foreach ($mapping in $mappings) {
    if (-not $fileMappings.ContainsKey($mapping.File)) {
        $fileMappings[$mapping.File] = New-Object System.Collections.ArrayList
        [void]$fileOrder.Add($mapping.File)
    }
    [void]$fileMappings[$mapping.File].Add($mapping)
}

$missing = New-Object System.Collections.ArrayList
$plans = New-Object System.Collections.ArrayList
$notes = New-Object System.Collections.ArrayList

foreach ($file in $fileOrder) {
    $filePath = Join-Path $root $file
    if (-not (Test-Path -LiteralPath $filePath)) {
        if ($Strict) { Fail "缺少目标文件：$file（-Strict 模式不允许跳过）。" 2 }
        [void]$missing.Add($file)
        continue
    }

    $original = Read-Text $filePath
    $current = $original
    $changes = New-Object System.Collections.ArrayList

    foreach ($mapping in $fileMappings[$file]) {
        $count = [regex]::Matches($current, $mapping.Pattern).Count
        if ($count -eq 0) {
            [void]$notes.Add("[$($mapping.Label)] 在 $file 里找不到匹配，跳过；如果你项目里没有这个字段，删掉这条映射。")
            continue
        }
        if ($count -gt 1) {
            Fail "[$($mapping.Label)] 在 $file 里匹配到 $count 处，拒绝自动改写。把 Pattern 改得更精确（只命中 1 处）再跑。" 2
        }

        $oldMatch = [regex]::Match($current, $mapping.Pattern).Value
        $newText = [regex]::Replace($current, $mapping.Pattern, (Expand-Template $mapping.Replace))
        $newMatch = [regex]::Match($newText, $mapping.Pattern).Value

        if ($mapping.Monotonic) {
            $oldNumberMatch = [regex]::Match($current, $mapping.NumberPattern)
            $newNumberMatch = [regex]::Match($newText, $mapping.NumberPattern)
            if (-not $oldNumberMatch.Success -or -not $newNumberMatch.Success) {
                Fail "[$($mapping.Label)] 取不到 versionCode 数字，检查 NumberPattern：$($mapping.NumberPattern)" 2
            }
            $oldNumber = [int64]$oldNumberMatch.Groups[1].Value
            $newNumber = [int64]$newNumberMatch.Groups[1].Value
            if ($newNumber -lt $oldNumber) {
                Fail "[$($mapping.Label)] 拒绝降级：新值 $newNumber 小于现值 $oldNumber。已装设备会拒绝升级；请提高版本源里的 version 或 build。" 3
            }
            if ($newNumber -eq $oldNumber -and $current -ne $newText) {
                [void]$notes.Add("[$($mapping.Label)] 版本变了但数字没变（$newNumber），确认这是你要的编码规则。")
            }
        }

        if ($newText -ne $current) {
            [void]$changes.Add([pscustomobject]@{ Label = $mapping.Label; Old = $oldMatch; New = $newMatch })
            $current = $newText
        }
    }

    if ($current -ne $original) {
        [void]$plans.Add([pscustomobject]@{
            File     = $file
            Path     = $filePath
            Label    = (($fileMappings[$file] | ForEach-Object { $_.Label }) -join ' + ')
            OldText  = $original
            NewText  = $current
            Changes  = $changes
        })
    } else {
        [void]$notes.Add("$file 已与版本源一致，跳过。")
    }
}

if ($missing.Count -gt 0) {
    Write-Host ''
    Write-Host ("提示：这些文件不存在，已跳过：{0}。删掉用不到的映射，或在项目里建好文件。" -f ($missing -join '、')) -ForegroundColor Yellow
}
foreach ($note in $notes) {
    Write-Host "提示：$note" -ForegroundColor Yellow
}

if ($plans.Count -eq 0) {
    Write-Host ''
    Write-Host '所有目标文件都已一致，无需改动。' -ForegroundColor Green
    exit 0
}

Write-Host ''
Write-Host ('--- 计划改动 {0} 个文件 ---' -f $plans.Count) -ForegroundColor Cyan
foreach ($plan in $plans) {
    Write-Host "[将写入] $($plan.File)（$($plan.Label)）"
    foreach ($change in $plan.Changes) {
        Write-Host ("  旧: {0}" -f $change.Old)
        Write-Host ("  新: {0}" -f $change.New)
    }
}

if (-not $Apply) {
    Write-Host ''
    Write-Host 'DryRun：以上只是计划，没有写任何文件。确认无误后重跑同一条命令并加 -Apply。' -ForegroundColor Yellow
    exit 0
}

# ---------- 写文件 + 失败还原 ----------
$backups = @{}
$written = @()
try {
    foreach ($plan in $plans) {
        $backupPath = $plan.Path + '.syncversion.bak'
        Copy-Item -LiteralPath $plan.Path -Destination $backupPath -Force
        $backups[$plan.Path] = $backupPath
        Write-Text -FilePath $plan.Path -Text $plan.NewText
        $written += $plan.Path
    }

    # 复核：把同样的映射再套一次，文本应保持不变（幂等），否则说明没落盘或匹配到了别处。
    foreach ($plan in $plans) {
        $after = Read-Text $plan.Path
        $check = $after
        foreach ($mapping in $fileMappings[$plan.File]) {
            if ([regex]::Matches($check, $mapping.Pattern).Count -eq 1) {
                $check = [regex]::Replace($check, $mapping.Pattern, (Expand-Template $mapping.Replace))
            }
        }
        if ($check -ne $after) {
            throw "复核失败：$($plan.File) 写入后再次套用映射仍会变化。"
        }
    }
} catch {
    $message = $_.Exception.Message
    Write-Host ''
    Write-Host "同步失败，开始还原：$message" -ForegroundColor Red
    foreach ($entry in $backups.GetEnumerator()) {
        try {
            Copy-Item -LiteralPath $entry.Value -Destination $entry.Key -Force
            Remove-Item -LiteralPath $entry.Value -Force -ErrorAction SilentlyContinue
            Write-Host "已还原: $($entry.Key)"
        } catch {
            Write-Host "还原失败，备份保留在：$($entry.Value)" -ForegroundColor Red
        }
    }
    exit 5
}

foreach ($backupPath in $backups.Values) {
    Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host ('=== 已同步 {0} 个文件 ===' -f $written.Count) -ForegroundColor Green
foreach ($path in $written) {
    Write-Host "  $path"
}
Write-Host '备份已删除。撤销请用版本库：git checkout -- <文件>'
exit 0
