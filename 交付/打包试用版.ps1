#requires -Version 5.1
# -OutputDirectory 必须是仓库外已存在的空目录。只生成本地文件，不联网。
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$OutputDirectory)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
$repo = (Get-Item -LiteralPath $PSScriptRoot).Parent
$target = Get-Item -LiteralPath $OutputDirectory -Force
if ($target -isnot [IO.DirectoryInfo]) { throw '请指定已存在的文件系统目录。' }

function Assert-PlainDirectory([IO.DirectoryInfo]$Directory, [switch]$Destination) {
    for ($dir = $Directory; $dir; $dir = $dir.Parent) {
        if ($Destination -and $dir.FullName -eq $repo.FullName) { throw '输出目录必须在仓库外。' }
        if ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "目录路径包含链接或重解析点 $dir" }
    }
}

Assert-PlainDirectory $target -Destination
if (Get-ChildItem -LiteralPath $target.FullName -Force | Select-Object -First 1) {
    throw '输出目录已有内容。请另选空目录，原文件已保留。'
}

# 只打包明确列出的文件。先读齐，再从相同字节生成 ZIP 与站点。
$skill = Join-Path $repo.FullName 'toolkit\01-AI员工\skills\自有\gongfa'
$files = [ordered]@{
    'index.html'      = Join-Path $PSScriptRoot '七步实践单.html'
    'README.md'       = Join-Path $PSScriptRoot '试用说明.md'
    'LICENSE'         = Join-Path $repo.FullName 'LICENSE'
    'gongfa/SKILL.md' = Join-Path $skill 'SKILL.md'
    'gongfa/LICENSE'  = Join-Path $skill 'LICENSE'
}
$contents = [ordered]@{}
foreach ($name in $files.Keys) {
    $source = Get-Item -LiteralPath $files[$name] -Force
    if ($source -isnot [IO.FileInfo] -or ($source.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "只接受普通文件 $name"
    }
    Assert-PlainDirectory $source.Directory
    $contents[$name] = [IO.File]::ReadAllBytes($source.FullName)
    if (!$contents[$name].Length) { throw "输入文件为空 $name" }
}

function Write-NewBytes([string]$Path, [byte[]]$Bytes) {
    $file = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    try { $file.Write($Bytes, 0, $Bytes.Length) } finally { $file.Dispose() }
}

$zipPath = Join-Path $target.FullName 'Gongfa-preview.zip'
$stream = [IO.File]::Open($zipPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
try {
    $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create, $true, [Text.Encoding]::UTF8)
    try {
        foreach ($name in $contents.Keys) {
            $entry = $zip.CreateEntry($name)
            $entry.LastWriteTime = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
            $part = $entry.Open()
            try { $part.Write($contents[$name], 0, $contents[$name].Length) } finally { $part.Dispose() }
        }
    } finally { $zip.Dispose() }
} finally { $stream.Dispose() }

$site = New-Item -ItemType Directory -Path (Join-Path $target.FullName 'site')
foreach ($name in 'index.html','LICENSE') {
    Write-NewBytes (Join-Path $site.FullName $name) $contents[$name]
}
$hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
Write-NewBytes "$zipPath.sha256" ([Text.Encoding]::ASCII.GetBytes("$hash  Gongfa-preview.zip" + [char]10))
Write-Output "SHA256  $hash  $zipPath"
