#Requires -Version 5.1
<#
.SYNOPSIS
  通用构建入口模板：参数快照、日志落盘、产物归档、SHA256 校验。默认 dry-run。

.DESCRIPTION
  默认只打印「将要做什么」，不加 -Apply 不执行构建、不写任何文件。
  加 -Apply 之后才会：
    1. 在 -WorkingDirectory 执行 -BuildCommand，输出同时写进 <输出目录>\build.log；
    2. 把 -ArtifactSource 指向的文件或目录复制到 <OutputRoot>\<项目名>\<版本>\；
    3. 写 build-params.json（命令、模式、版本、提交号、分支、工作区是否脏、产物清单）。

  撤销方式：删除本次的输出目录即可；脚本不修改仓库里的任何源码文件。
  构建工具自己生成的中间目录（如 dist\、build\）按版本库状态自行恢复。

  兼容 Windows PowerShell 5.1；要求 Windows。

.PARAMETER ProjectName
  项目名，默认取仓库根目录的文件夹名。用于产物目录名和产物文件名。

.PARAMETER BuildCommand
  必填。构建命令，例如 'npm run build'、'flutter build apk --release'。
  作为一条 PowerShell 命令，在 -WorkingDirectory 下执行。

.PARAMETER ArtifactSource
  构建产物所在的文件或目录，相对 -WorkingDirectory；例如 dist、build\app.apk。
  不填则只执行构建，不做复制归档。

.PARAMETER OutputRoot
  产物根目录，默认 <仓库根>\artifacts。必须被 .gitignore 覆盖，或者放到仓库外。

.PARAMETER WorkingDirectory
  执行构建的目录，默认仓库根。

.PARAMETER Version
  版本号，例如 1.2.3。不填则读 <仓库根>\version.json 的 version + build；
  再没有就用当前时间戳（yyyyMMdd-HHmmss）。

.PARAMETER Mode
  debug 或 release，只用于产物命名和参数记录，默认 debug。

.PARAMETER Apply
  真正执行构建。不加时是 dry-run。

.PARAMETER AllowDirty
  允许在 git 工作区有未提交改动时构建。默认拒绝，避免「包里不是我以为的代码」。

.PARAMETER AllowUnignoredOutput
  允许把产物写进一个没有被 .gitignore 覆盖的仓库内目录。默认拒绝。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\build.ps1 -BuildCommand 'npm run build' -ArtifactSource dist

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\build.ps1 -BuildCommand 'npm run build' -ArtifactSource dist -Version 1.2.3 -Mode release -Apply

.NOTES
  退出码：0 成功；2 参数错误；3 环境不满足被拒绝（工作区脏 / 产物目录未忽略）；
          5 环境或构建失败。
#>
[CmdletBinding()]
param(
    [string]$ProjectName = '',
    [string]$BuildCommand = '',
    [string]$ArtifactSource = '',
    [string]$OutputRoot = '',
    [string]$WorkingDirectory = '',
    [string]$Version = '',
    [ValidateSet('debug', 'release')]
    [string]$Mode = 'debug',
    [switch]$Apply,
    [switch]$AllowDirty,
    [switch]$AllowUnignoredOutput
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

function Write-JsonFile {
    param([string]$FilePath, $Object)
    $json = $Object | ConvertTo-Json -Depth 8
    Write-Text -FilePath $FilePath -Text ($json + "`r`n")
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

if ([string]::IsNullOrWhiteSpace($BuildCommand)) {
    Fail '缺少 -BuildCommand。构建必须显式给出命令，例如 -BuildCommand ''npm run build''。' 2
}

# ---------- 定位工作目录与仓库根 ----------
$startDir = (Get-Location).ProviderPath
if ([string]::IsNullOrWhiteSpace($WorkingDirectory)) {
    $WorkingDirectory = $startDir
}
if (-not (Test-Path -LiteralPath $WorkingDirectory -PathType Container)) {
    Fail "工作目录不存在：$WorkingDirectory" 5
}
$workDir = (Resolve-Path -LiteralPath $WorkingDirectory).ProviderPath

$root = $startDir
$isGit = $false
if ($null -ne (Get-Command git -ErrorAction SilentlyContinue)) {
    foreach ($candidate in @($startDir, $workDir)) {
        if ($isGit) { break }
        $probe = Invoke-Git -At $candidate -Arguments @('rev-parse', '--show-toplevel')
        $top = ($probe.Lines -join "`n").Trim()
        if ($probe.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($top)) {
            $isGit = $true
            $root = $top
        }
    }
}
if ([string]::IsNullOrWhiteSpace($ProjectName)) {
    $ProjectName = Split-Path -Leaf $root
}
if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = Join-Path $root 'artifacts'
}
$outRoot = [System.IO.Path]::GetFullPath($OutputRoot)

# ---------- 版本 ----------
if ([string]::IsNullOrWhiteSpace($Version)) {
    $versionFile = Join-Path $root 'version.json'
    if (Test-Path -LiteralPath $versionFile) {
        try {
            $versionMeta = (Read-Text $versionFile) | ConvertFrom-Json
        } catch {
            Fail "version.json 不是合法 JSON：$($_.Exception.Message)" 5
        }
        $fileVersion = [string]$versionMeta.version
        if ($fileVersion -notmatch '^\d+\.\d+\.\d+$') {
            Fail "version.json 的 version 必须是 x.y.z，实际为 '$fileVersion'。" 5
        }
        $fileBuild = [int]$versionMeta.build
        $Version = "$fileVersion+$fileBuild"
    } else {
        $Version = (Get-Date).ToString('yyyyMMdd-HHmmss')
    }
}
if ($Version -notmatch '^[0-9A-Za-z][0-9A-Za-z\.\+\-]*$') {
    Fail "-Version '$Version' 含非法字符；只用字母、数字、点、加号、减号，且不要含空格或中文。" 2
}

# ---------- git 状态 ----------
$commit = ''
$branch = ''
$dirty = $false
if ($isGit) {
    $commitResult = Invoke-Git -At $root -Arguments @('rev-parse', 'HEAD')
    $commit = ($commitResult.Lines -join "`n").Trim()
    $branchResult = Invoke-Git -At $root -Arguments @('rev-parse', '--abbrev-ref', 'HEAD')
    $branch = ($branchResult.Lines -join "`n").Trim()
    $statusResult = Invoke-Git -At $root -Arguments @('status', '--porcelain')
    $dirty = (($statusResult.Lines -join "`n").Trim().Length -gt 0)
}

$outDir = Join-Path (Join-Path $outRoot $ProjectName) $Version
$logPath = Join-Path $outDir 'build.log'
$paramsPath = Join-Path $outDir 'build-params.json'

# ---------- 产物目录是否被忽略 ----------
$outInsideRepo = $false
$outIgnored = $false
if ($outDir.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
    $outInsideRepo = $true
}
if ($isGit -and $outInsideRepo) {
    $relativeOut = $outDir.Substring($root.Length).TrimStart('\', '/')
    $ignoreResult = Invoke-Git -At $root -Arguments @('check-ignore', '-q', '--', $relativeOut)
    $outIgnored = ($ignoreResult.ExitCode -eq 0)
}

# ---------- 打印计划：先说明会动什么、怎么撤销 ----------
Write-Host ''
Write-Host '=== 通用构建 ===' -ForegroundColor Cyan
Write-Host "项目名: $ProjectName"
Write-Host "仓库根: $root"
Write-Host "构建命令: $BuildCommand"
Write-Host "工作目录: $workDir"
Write-Host "模式: $Mode"
Write-Host "执行方式: $(if ($Apply) { '正式执行（-Apply）' } else { 'dry-run（不执行、不写文件）' })"
Write-Host "版本: $Version"
Write-Host "产物来源: $(if ($ArtifactSource) { $ArtifactSource } else { '未指定（只构建，不归档）' })"
Write-Host "输出目录: $outDir"
Write-Host "参数记录: $paramsPath"
Write-Host "构建日志: $logPath"
if ($isGit) {
    Write-Host "提交: $commit（分支 $branch）"
    if ($dirty) {
        Write-Host '工作区: 有未提交改动（参数记录会标记 dirty=true）' -ForegroundColor Yellow
    } else {
        Write-Host '工作区: 干净'
    }
}
Write-Host ''
Write-Host '会动什么：'
Write-Host "  - 执行命令：$BuildCommand"
Write-Host "  - 新建/写入输出目录：$outDir（含 build.log、build-params.json、复制过来的产物）"
Write-Host '  - 构建工具自己生成的中间目录（dist、build 之类，由构建命令决定）'
Write-Host '怎么撤销：'
Write-Host "  - 删除本次输出目录：$outDir"
Write-Host '  - 中间目录按版本库状态恢复（确认无用后再 git checkout / git clean）'
Write-Host '  - 本脚本不修改仓库里的源码文件'

if ($dirty -and -not $AllowDirty) {
    if ($Apply) {
        Fail '工作区有未提交改动，拒绝构建。先提交或清理，或确认风险后加 -AllowDirty。' 3
    }
    Write-Host ''
    Write-Host '注意：工作区有未提交改动，加 -Apply 时会被拒绝（除非 -AllowDirty）。' -ForegroundColor Yellow
}
if ($outInsideRepo -and $isGit -and -not $outIgnored -and -not $AllowUnignoredOutput) {
    if ($Apply) {
        Fail "输出目录在仓库内，但没有被 .gitignore 覆盖：$outDir。把产物根移到仓库外，或先加忽略规则，或确认风险后加 -AllowUnignoredOutput。" 3
    }
    Write-Host ''
    Write-Host '注意：输出目录在仓库内且没有被忽略，加 -Apply 时会被拒绝（除非 -AllowUnignoredOutput）。' -ForegroundColor Yellow
}

if (-not $Apply) {
    Write-Host ''
    Write-Host 'DryRun：以上只是计划。没有执行构建，没有写任何文件。' -ForegroundColor Yellow
    Write-Host '确认无误后重跑同一条命令并加 -Apply。'
    exit 0
}

# ---------- 真正执行 ----------
if (-not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

$shellPath = Join-Path $PSHOME 'powershell.exe'
if (-not (Test-Path -LiteralPath $shellPath)) {
    $powershellCommand = Get-Command powershell.exe -ErrorAction SilentlyContinue
    if ($null -eq $powershellCommand) {
        Fail '找不到 powershell.exe，无法执行构建命令。' 5
    }
    $shellPath = $powershellCommand.Source
}

Write-Host ''
Write-Host "执行构建（工作目录 $workDir）..." -ForegroundColor Cyan
$startedAt = Get-Date
Push-Location -LiteralPath $workDir
try {
    $buildOutput = & $shellPath -NoProfile -ExecutionPolicy Bypass -Command $BuildCommand 2>&1
    $exitCode = $LASTEXITCODE
} finally {
    Pop-Location
}
$buildText = ($buildOutput | Out-String)
Write-Text -FilePath $logPath -Text $buildText
Write-Host $buildText
if ($exitCode -ne 0) {
    Write-Host "构建失败：退出码 $exitCode。日志已保存：$logPath" -ForegroundColor Red
    Write-Host "已产生的半成品在：$outDir（本次新建的目录可以整个删掉）" -ForegroundColor Yellow
    exit 5
}
$finishedAt = Get-Date

# ---------- 归档产物 ----------
$copiedArtifact = ''
$artifactFiles = @()
if (-not [string]::IsNullOrWhiteSpace($ArtifactSource)) {
    $sourcePath = $ArtifactSource
    if (-not [System.IO.Path]::IsPathRooted($sourcePath)) {
        $sourcePath = Join-Path $workDir $sourcePath
    }
    $sourcePath = [System.IO.Path]::GetFullPath($sourcePath)
    if (-not (Test-Path -LiteralPath $sourcePath)) {
        Fail "构建结束但找不到产物来源：$sourcePath。检查 -ArtifactSource 是否写对。" 5
    }
    $sourceItem = Get-Item -LiteralPath $sourcePath
    $artifactBaseName = "$ProjectName-$Version-$Mode"
    if ($sourceItem.PSIsContainer) {
        $copiedArtifact = Join-Path $outDir $artifactBaseName
        if (Test-Path -LiteralPath $copiedArtifact) { Remove-Item -LiteralPath $copiedArtifact -Recurse -Force }
        Copy-Item -LiteralPath $sourcePath -Destination $copiedArtifact -Recurse -Force
    } else {
        $copiedArtifact = Join-Path $outDir ($artifactBaseName + $sourceItem.Extension)
        Copy-Item -LiteralPath $sourcePath -Destination $copiedArtifact -Force
    }

    $files = @(Get-ChildItem -LiteralPath $copiedArtifact -Recurse -File -Force -ErrorAction SilentlyContinue)
    if (-not (Get-Item -LiteralPath $copiedArtifact).PSIsContainer) {
        $files = @(Get-Item -LiteralPath $copiedArtifact)
    }
    $maxHash = 500
    foreach ($file in ($files | Select-Object -First $maxHash)) {
        $relative = $file.FullName.Substring($outDir.Length).TrimStart('\', '/')
        $artifactFiles += [ordered]@{
            path   = $relative
            bytes  = $file.Length
            sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        }
    }
    $artifactBytes = [int64]0
    foreach ($file in $files) { $artifactBytes += $file.Length }
    Write-Host ''
    Write-Host '产物已归档：' -ForegroundColor Green
    Write-Host "  位置: $copiedArtifact"
    Write-Host ("  文件数: {0}，合计 {1:N0} 字节" -f $files.Count, $artifactBytes)
    foreach ($entry in ($artifactFiles | Select-Object -First 5)) {
        Write-Host ("  SHA256 {0}  {1}" -f $entry.sha256, $entry.path)
    }
    if ($files.Count -gt $maxHash) {
        Write-Host "  产物文件超过 $maxHash 个，build-params.json 只记录前 $maxHash 个。" -ForegroundColor Yellow
    }
}

# ---------- 写参数记录 ----------
$snapshot = [ordered]@{
    project      = $ProjectName
    version      = $Version
    mode         = $Mode
    buildCommand = $BuildCommand
    workingDir   = $workDir
    repoRoot     = $root
    outputDir    = $outDir
    logFile      = $logPath
    artifactSource = $ArtifactSource
    copiedArtifact = $copiedArtifact
    startedAt    = $startedAt.ToString('o')
    finishedAt   = $finishedAt.ToString('o')
    exitCode     = $exitCode
    git          = [ordered]@{
        commit = $commit
        branch = $branch
        dirty  = $dirty
    }
    host         = [ordered]@{
        computerName = $env:COMPUTERNAME
        psVersion    = $PSVersionTable.PSVersion.ToString()
        os           = [System.Environment]::OSVersion.VersionString
    }
    artifacts    = $artifactFiles
    artifactCount = $artifactFiles.Count
}
Write-JsonFile -FilePath $paramsPath -Object $snapshot

Write-Host ''
Write-Host '=== 完成 ===' -ForegroundColor Cyan
Write-Host "版本: $Version（$Mode）"
Write-Host "参数记录: $paramsPath"
Write-Host "构建日志: $logPath"
Write-Host '撤销：删除输出目录即可：'
Write-Host "  $outDir"
exit 0
