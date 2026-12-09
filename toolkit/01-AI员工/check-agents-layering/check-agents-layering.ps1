[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Broad,

    [Parameter(Mandatory = $true)]
    [string]$Narrow,

    [string]$Personal,

    [ValidateSet('warn', 'error')]
    [string]$FailOn = 'error'
)

$ErrorActionPreference = 'Stop'
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    $OutputEncoding = [Console]::OutputEncoding
} catch {
    # 编码设置失败不影响检查，只可能影响控制台中文显示。
}

$script:Findings = New-Object System.Collections.ArrayList
$script:RuleExtensions = @('.md', '.mdc', '.markdown', '.txt')
$script:ListRegex = '^\s*(?:[-*+]|\d+[.)])\s+'
$script:RulePattern = '必须|禁止|一律|不允许|不得|严禁|只能|应当|务必'
$script:ReasonPattern = '因为|原因|考虑到|由于|理由'
$script:AllowMarkerPattern = '<!--\s*layering:\s*allow=(example|machine)\s*(?:;\s*reason=(?<reason>[^>\r\n]*?))?\s*-->'
$script:EscapeCache = @{}

function Get-Excerpt {
    param([string]$Text, [int]$MaxLength = 160)

    if ($null -eq $Text) { return '' }
    $oneLine = ($Text.Trim() -replace '\s+', ' ')
    if ($oneLine.Length -le $MaxLength) { return $oneLine }
    return $oneLine.Substring(0, $MaxLength - 3) + '...'
}

function Add-Finding {
    param(
        [string]$Code,
        [string]$Severity,
        [string]$Category,
        [string]$Title,
        [string]$Path,
        [int]$LineNumber,
        [string]$Excerpt,
        [string]$Advice,
        [string]$MatchedPath = '',
        [int]$MatchedLine = 0,
        [string]$MatchedExcerpt = ''
    )

    $finding = [pscustomobject]@{
        Code           = $Code
        Severity       = $Severity
        Category       = $Category
        Title          = $Title
        Path           = $Path
        LineNumber     = $LineNumber
        Excerpt        = $Excerpt
        Advice         = $Advice
        MatchedPath    = $MatchedPath
        MatchedLine    = $MatchedLine
        MatchedExcerpt = $MatchedExcerpt
    }
    [void]$script:Findings.Add($finding)
}

function Get-NormalizedText {
    param([string]$Text)

    if ([string]::IsNullOrEmpty($Text)) { return '' }
    try {
        $normalized = $Text.Normalize([System.Text.NormalizationForm]::FormKC)
    } catch {
        $normalized = $Text
    }
    $normalized = $normalized.ToLowerInvariant()

    $builder = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $normalized.Length; $i++) {
        $ch = $normalized[$i]
        if ([char]::IsWhiteSpace($ch)) { continue }

        $category = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch)
        $categoryNumber = [int]$category
        # Punctuation: ConnectorPunctuation(18) ... OtherPunctuation(24)
        if ($categoryNumber -ge 18 -and $categoryNumber -le 24) { continue }

        [void]$builder.Append($ch)
    }
    return $builder.ToString()
}

function Get-Sha256Hex {
    param([string]$Text)

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        $hashBytes = $sha.ComputeHash($bytes)
    } finally {
        $sha.Dispose()
    }
    return ([System.BitConverter]::ToString($hashBytes)).Replace('-', '').ToLowerInvariant()
}

function Remove-EscapeMarkers {
    param([string]$Text)

    if ([string]::IsNullOrEmpty($Text)) { return '' }
    return [regex]::Replace($Text, $script:AllowMarkerPattern, '', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function Get-EscapeMarkers {
    param([string]$Text)

    $markers = New-Object System.Collections.ArrayList
    if ([string]::IsNullOrEmpty($Text)) { return @() }

    $markerMatches = [regex]::Matches($Text, $script:AllowMarkerPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    foreach ($match in $markerMatches) {
        $reason = ''
        if ($match.Groups['reason'].Success) {
            $reason = $match.Groups['reason'].Value.Trim()
        }
        $withoutMarker = $Text.Remove($match.Index, $match.Length)
        $hasReason = ($reason.Length -gt 0) -or [regex]::IsMatch($withoutMarker, $script:ReasonPattern)

        [void]$markers.Add([pscustomobject]@{
            Type      = $match.Groups[1].Value.ToLowerInvariant()
            Reason    = $reason
            HasReason = $hasReason
            Raw       = $match.Value
        })
    }
    return @($markers)
}

function Get-EscapeStatus {
    param(
        [string]$Path,
        [int]$LineNumber,
        [string]$Text
    )

    $key = "$Path|$LineNumber"
    if ($script:EscapeCache.ContainsKey($key)) {
        return $script:EscapeCache[$key]
    }

    $markers = @(Get-EscapeMarkers -Text $Text)
    $valid = @($markers | Where-Object { $_.HasReason })
    $invalid = @($markers | Where-Object { -not $_.HasReason })

    if ($valid.Count -gt 0) {
        $types = @($valid | ForEach-Object { $_.Type } | Select-Object -Unique)
        $reasons = @($valid | ForEach-Object {
            if ($_.Reason) { $_.Reason } else { '同行有理由词' }
        })
        Add-Finding -Code 'E-ALLOW' -Severity 'INFO' -Category 'E' `
            -Title '逃生标记已放行，该行/段落免检' `
            -Path $Path -LineNumber $LineNumber -Excerpt (Get-Excerpt $Text) `
            -Advice ("类型=" + ($types -join ',') + "；理由=" + ($reasons -join '；') + "。审阅时请核对是否滥用。")
    }

    if ($invalid.Count -gt 0) {
        Add-Finding -Code 'E-ABUSE' -Severity 'WARN' -Category 'E' `
            -Title '逃生标记缺少理由，视为滥用' `
            -Path $Path -LineNumber $LineNumber -Excerpt (Get-Excerpt $Text) `
            -Advice '标记不生效。请写成 <!-- layering: allow=...; reason=... -->，或在同一行写清理由。'
    }

    $status = [pscustomobject]@{
        HasValid   = ($valid.Count -gt 0)
        HasInvalid = ($invalid.Count -gt 0)
    }
    $script:EscapeCache[$key] = $status
    return $status
}

function Get-UnitEscapeStatus {
    param(
        [string]$Path,
        [object[]]$Lines
    )

    $hasValid = $false
    $hasInvalid = $false
    foreach ($line in $Lines) {
        $status = Get-EscapeStatus -Path $Path -LineNumber ([int]$line.LineNo) -Text ([string]$line.Raw)
        if ($status.HasValid) { $hasValid = $true }
        if ($status.HasInvalid) { $hasInvalid = $true }
    }
    return [pscustomobject]@{ HasValid = $hasValid; HasInvalid = $hasInvalid }
}

function Get-ProjectNameReasons {
    param(
        [string]$Line,
        [string[]]$ProjectNames
    )

    $reasons = New-Object System.Collections.ArrayList
    $ignoreCase = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    foreach ($name in $ProjectNames) {
        if ([regex]::IsMatch($Line, [regex]::Escape($name), $ignoreCase)) {
            [void]$reasons.Add("项目名「$name」")
        }
    }
    return @($reasons | Select-Object -Unique)
}

function Get-PrivatePathReasons {
    param([string]$Line)

    $reasons = New-Object System.Collections.ArrayList
    $privatePaths = [regex]::Matches($Line, '(?i)\b[A-Za-z]:\\(?:Users|Develope)\\(?!(?:<|\{|\[|（|\(|项目名|项目目录|路径|\.\.\.|…))[^\s`，。；、,;\)\]\}]+')
    foreach ($privatePath in $privatePaths) {
        [void]$reasons.Add("本机私有路径 $($privatePath.Value)")
    }
    return @($reasons | Select-Object -Unique)
}

function Test-ExampleContext {
    param(
        [string]$Line,
        [string]$PreviousNonEmptyLine
    )

    $context = [string]$Line
    if (-not [string]::IsNullOrWhiteSpace($PreviousNonEmptyLine)) {
        $context = $context + "`n" + $PreviousNonEmptyLine
    }
    return ($context -match '例[：:]|案例|快照|详见\s*附录')
}

function Get-BClassification {
    param([string]$Text)

    $clean = Remove-EscapeMarkers -Text $Text
    $clauses = @([regex]::Split($clean, '[。；;！!？?\r\n]+') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $hasImperative = $false
    $downgrades = New-Object System.Collections.ArrayList

    foreach ($clause in $clauses) {
        $ruleMatch = [regex]::Match($clause, $script:RulePattern)
        if (-not $ruleMatch.Success) { continue }

        $before = $clause.Substring(0, $ruleMatch.Index).Trim()
        $after = $clause.Substring($ruleMatch.Index + $ruleMatch.Length)
        $conditional = [regex]::IsMatch($clause, '如果|若|当|一旦|假如|倘若|要是')
        $nounModifier = $false

        if (-not $conditional -and $before.Length -gt 0) {
            $lookAhead = $after
            if ($lookAhead.Length -gt 12) { $lookAhead = $lookAhead.Substring(0, 12) }
            if ($lookAhead -match '^[^。；;]{0,12}?的') {
                $nounModifier = $true
            }
        }

        if ($conditional) {
            [void]$downgrades.Add([pscustomobject]@{
                Code   = 'B-CONDITIONAL'
                Reason = '条件句（含如果/若/当…时），降为 info'
            })
        } elseif ($nounModifier) {
            [void]$downgrades.Add([pscustomobject]@{
                Code   = 'B-NONIMPERATIVE'
                Reason = '非祈使式（规则词修饰“的”后名词），降为 info'
            })
        } else {
            $hasImperative = $true
        }
    }

    return [pscustomobject]@{
        HasImperative = $hasImperative
        Downgrades    = @($downgrades)
    }
}

function Get-RuleFiles {
    param(
        [string]$Path,
        [string]$Label
    )

    $item = Get-Item -LiteralPath $Path -Force
    if ($item.PSIsContainer) {
        $files = @(Get-ChildItem -LiteralPath $item.FullName -Recurse -File -Force -ErrorAction Stop |
            Where-Object { $script:RuleExtensions -contains $_.Extension.ToLowerInvariant() } |
            Sort-Object FullName)
        if ($files.Count -eq 0) {
            throw "$Label 目录中没有找到可检查的 Markdown/文本文件（.md/.mdc/.markdown/.txt）：$($item.FullName)"
        }
        return $files
    }
    return @($item)
}

function Read-Utf8Lines {
    param([string]$Path)

    return @(Get-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop)
}

function New-ParagraphUnit {
    param([object[]]$Lines)

    if ($null -eq $Lines -or $Lines.Count -eq 0) { return $null }
    $texts = New-Object System.Collections.ArrayList
    foreach ($line in $Lines) { [void]$texts.Add([string]$line.Raw) }

    return [pscustomobject]@{
        StartLine = [int]$Lines[0].LineNo
        FirstLine = ([string]$Lines[0].Raw).Trim()
        Text      = ($texts -join "`n")
        Lines     = @($Lines)
    }
}

function ConvertTo-MarkdownUnits {
    param([object[]]$BlockLines)

    $units = New-Object System.Collections.ArrayList
    if ($null -eq $BlockLines -or $BlockLines.Count -eq 0) { return @() }

    $hasList = $false
    foreach ($line in $BlockLines) {
        if (([string]$line.Text) -match $script:ListRegex) {
            $hasList = $true
            break
        }
    }

    if (-not $hasList) {
        [void]$units.Add((New-ParagraphUnit -Lines $BlockLines))
        return @($units)
    }

    $intro = New-Object System.Collections.ArrayList
    $current = $null

    foreach ($line in $BlockLines) {
        if (([string]$line.Text) -match $script:ListRegex) {
            if ($null -ne $current -and $current.Count -gt 0) {
                [void]$units.Add((New-ParagraphUnit -Lines @($current)))
            }
            $current = New-Object System.Collections.ArrayList
            if ($intro.Count -gt 0) {
                [void]$units.Add((New-ParagraphUnit -Lines @($intro)))
                $intro.Clear()
            }
            [void]$current.Add($line)
        } elseif ($null -ne $current) {
            [void]$current.Add($line)
        } else {
            [void]$intro.Add($line)
        }
    }

    if ($null -ne $current -and $current.Count -gt 0) {
        [void]$units.Add((New-ParagraphUnit -Lines @($current)))
    }
    if ($intro.Count -gt 0) {
        [void]$units.Add((New-ParagraphUnit -Lines @($intro)))
    }

    return @($units)
}

function Get-MarkdownUnits {
    param([string[]]$Lines)

    $entries = New-Object System.Collections.ArrayList
    $inFence = $false

    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $raw = [string]$Lines[$i]
        $trimmed = $raw.Trim()

        if ($trimmed -match '^(```|~~~)') {
            $inFence = -not $inFence
            continue
        }
        if ($inFence) { continue }

        if ([string]::IsNullOrWhiteSpace($raw)) {
            [void]$entries.Add([pscustomobject]@{
                LineNo = $i + 1
                Raw    = $raw
                Text   = ''
                Blank  = $true
            })
        } else {
            [void]$entries.Add([pscustomobject]@{
                LineNo = $i + 1
                Raw    = $raw
                Text   = $trimmed
                Blank  = $false
            })
        }
    }

    $units = New-Object System.Collections.ArrayList
    $block = New-Object System.Collections.ArrayList

    foreach ($entry in $entries) {
        if ($entry.Blank) {
            if ($block.Count -gt 0) {
                foreach ($unit in @(ConvertTo-MarkdownUnits -BlockLines @($block))) {
                    [void]$units.Add($unit)
                }
                $block.Clear()
            }
        } else {
            [void]$block.Add($entry)
        }
    }

    if ($block.Count -gt 0) {
        foreach ($unit in @(ConvertTo-MarkdownUnits -BlockLines @($block))) {
            [void]$units.Add($unit)
        }
    }

    return @($units)
}

function Get-ProjectNames {
    param(
        [string]$NarrowPath,
        [object[]]$NarrowFiles
    )

    $names = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
    $narrowItem = Get-Item -LiteralPath $NarrowPath -Force

    # 只有项目根下的 AGENTS.md，或直接传入项目规则目录时，才从路径推断项目名。
    $allowPathInference = $narrowItem.PSIsContainer -or ($narrowItem.Name -ieq 'AGENTS.md')
    if ($allowPathInference) {
        $parts = @($narrowItem.FullName -split '[\\/]+')
        $developeIndex = -1
        for ($i = 0; $i -lt $parts.Count; $i++) {
            if ($parts[$i] -ieq 'Develope') {
                $developeIndex = $i
                break
            }
        }
        if ($developeIndex -ge 0 -and ($developeIndex + 1) -lt $parts.Count) {
            $candidate = $parts[$developeIndex + 1]
            if ($candidate -and $candidate -ine $narrowItem.Name) {
                [void]$names.Add($candidate)
            }
        }
    }

    # 从窄侧第一个 H1 推断项目名，例如“# 春考生项目约定” -> “春考生”。
    if ($NarrowFiles.Count -gt 0) {
        $firstLines = @(Read-Utf8Lines -Path $NarrowFiles[0].FullName)
        $headLimit = [Math]::Min($firstLines.Count, 30)
        for ($i = 0; $i -lt $headLimit; $i++) {
            $line = [string]$firstLines[$i]
            if ($line -match '^#\s+(.+?)\s*$') {
                $candidate = $Matches[1].Trim()
                $candidate = $candidate -replace '[（(].*$', ''
                $candidate = $candidate -replace '(项目约定|项目规则|AI规则|规则|AGENTS\.md).*$', ''
                $candidate = $candidate.Trim(' ', '-', '_', '·', ':', '：')
                if ($candidate.Length -ge 2 -and $candidate.Length -le 30 -and
                    $candidate -notmatch '^(全局|公司|通用|开发|项目|规则|约定|AGENTS|README)') {
                    [void]$names.Add($candidate)
                }
                break
            }
        }
    }

    return @($names)
}

function Get-PersonalReasons {
    param(
        [string]$Line,
        [string[]]$ProjectNames
    )

    $reasons = New-Object System.Collections.ArrayList
    $seen = @{}
    $ignoreCase = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase

    function Add-PersonalReason {
        param([string]$Type, [string]$Text)

        $key = "$Type|$Text"
        if (-not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            [void]$reasons.Add([pscustomobject]@{ Type = $Type; Text = $Text })
        }
    }

    foreach ($name in $ProjectNames) {
        if ([regex]::IsMatch($Line, [regex]::Escape($name), $ignoreCase)) {
            Add-PersonalReason -Type 'ProjectName' -Text "项目名「$name」"
        }
    }

    $pathMatches = [regex]::Matches($Line, '(?i)\b[A-Za-z]:\\Develope\\(?!(?:<|\{|\[|（|\(|项目名|项目目录|路径|\.\.\.|…))[^\s`，。；、,;\)\]\}]+')
    foreach ($pathMatch in $pathMatches) {
        Add-PersonalReason -Type 'ProjectPath' -Text "项目路径 $($pathMatch.Value)"
    }

    $dirMatch = [regex]::Match($Line, '(?i)(?<![A-Za-z0-9_-])(?<value>(?:app|server|admin)[/\\])')
    if ($dirMatch.Success) {
        Add-PersonalReason -Type 'Directory' -Text "项目目录 $($dirMatch.Groups['value'].Value)"
    }

    $portPatterns = @(
        '(?i)\b(?:localhost|127\.0\.0\.1|0\.0\.0\.0)\s*:\s*(?<value>\d{2,5})\b',
        '(?:端口|port)\s*[:：=]?\s*(?<value>\d{2,5})\b',
        '\b(?<value>\d{2,5})\s*(?:端口|port)\b'
    )
    foreach ($pattern in $portPatterns) {
        $portMatch = [regex]::Match($Line, $pattern)
        if ($portMatch.Success) {
            Add-PersonalReason -Type 'Port' -Text "具体端口 $($portMatch.Groups['value'].Value)"
        }
    }

    $accountMatch = [regex]::Match($Line, '(?i)(?:账号|账户|用户名|account|username|user)\s*[:：=]\s*(?<value>[A-Za-z0-9_.@-]{2,})')
    if ($accountMatch.Success) {
        Add-PersonalReason -Type 'Account' -Text "具体账号 $($accountMatch.Groups['value'].Value)"
    }

    $apiMatch = [regex]::Match($Line, '(?i)(?<![A-Za-z0-9_])/(?:api|v\d+|auth|login|logout|users?|admin|orders?|pay|payment|upload|health)(?:/[A-Za-z0-9_{}.\-]+)+')
    if ($apiMatch.Success) {
        Add-PersonalReason -Type 'Api' -Text "接口路径 $($apiMatch.Value)"
    }

    return @($reasons)
}

# 参数与路径校验
try {
    if ([string]::IsNullOrWhiteSpace($Broad)) { throw '-Broad 不能为空。' }
    if ([string]::IsNullOrWhiteSpace($Narrow)) { throw '-Narrow 不能为空。' }
    if (-not (Test-Path -LiteralPath $Broad)) { throw "宽侧路径不存在：$Broad" }
    if (-not (Test-Path -LiteralPath $Narrow)) { throw "窄侧路径不存在：$Narrow" }

    $broadItem = Get-Item -LiteralPath $Broad -Force
    $narrowItem = Get-Item -LiteralPath $Narrow -Force
    $personalItem = $null
    if (-not [string]::IsNullOrWhiteSpace($Personal)) {
        if (-not (Test-Path -LiteralPath $Personal)) { throw "个人配置路径不存在：$Personal" }
        $personalItem = Get-Item -LiteralPath $Personal -Force
    }

    $broadFiles = @(Get-RuleFiles -Path $broadItem.FullName -Label '宽侧')
    $narrowFiles = @(Get-RuleFiles -Path $narrowItem.FullName -Label '窄侧')
    $personalFiles = @()
    if ($null -ne $personalItem) {
        $personalFiles = @(Get-RuleFiles -Path $personalItem.FullName -Label '个人配置')
    }
} catch {
    Write-Output '[ERROR][INPUT] 输入路径或参数无效'
    Write-Output ("  {0}" -f $_.Exception.Message)
    Write-Output '退出码: 2'
    exit 2
}

$projectNames = @(Get-ProjectNames -NarrowPath $narrowItem.FullName -NarrowFiles $narrowFiles)

# A. 宽侧段落哈希索引
$broadIndex = @{}
$broadUnitCount = 0

foreach ($file in $broadFiles) {
    $lines = @(Read-Utf8Lines -Path $file.FullName)
    foreach ($unit in @(Get-MarkdownUnits -Lines $lines)) {
        $unitEscape = Get-UnitEscapeStatus -Path $file.FullName -Lines $unit.Lines
        if ($unitEscape.HasValid) { continue }

        $normalized = Get-NormalizedText -Text (Remove-EscapeMarkers -Text $unit.Text)
        if ([string]::IsNullOrEmpty($normalized)) { continue }
        $broadUnitCount++
        $hash = Get-Sha256Hex -Text $normalized
        if (-not $broadIndex.ContainsKey($hash)) {
            $broadIndex[$hash] = [pscustomobject]@{
                Path      = $file.FullName
                Line      = $unit.StartLine
                FirstLine = $unit.FirstLine
            }
        }
    }
}

# 逐窄侧文件检查 A 与 B
foreach ($file in $narrowFiles) {
    $lines = @(Read-Utf8Lines -Path $file.FullName)
    foreach ($unit in @(Get-MarkdownUnits -Lines $lines)) {
        $unitEscape = Get-UnitEscapeStatus -Path $file.FullName -Lines $unit.Lines
        if ($unitEscape.HasValid) { continue }

        $cleanText = Remove-EscapeMarkers -Text $unit.Text
        $normalized = Get-NormalizedText -Text $cleanText
        if ([string]::IsNullOrEmpty($normalized)) { continue }
        $hash = Get-Sha256Hex -Text $normalized

        if ($broadIndex.ContainsKey($hash)) {
            $hit = $broadIndex[$hash]
            Add-Finding -Code 'A-DUP' -Severity 'ERROR' -Category 'A' `
                -Title '重复正文，请改成指针' `
                -Path $file.FullName -LineNumber $unit.StartLine -Excerpt (Get-Excerpt $unit.FirstLine) `
                -Advice '删除这段正文，改成一句指向公司标准真源的指针；需要特化时写明理由。' `
                -MatchedPath $hit.Path -MatchedLine $hit.Line -MatchedExcerpt (Get-Excerpt $hit.FirstLine)
            continue
        }

        if (-not [regex]::IsMatch($cleanText, $script:RulePattern)) { continue }
        if ([regex]::IsMatch($cleanText, $script:ReasonPattern)) { continue }

        $classification = Get-BClassification -Text $unit.Text
        if (-not $classification.HasImperative -and $classification.Downgrades.Count -eq 0) { continue }

        $ruleLine = $unit.Lines[0]
        foreach ($candidateLine in $unit.Lines) {
            if (([string]$candidateLine.Text) -match $script:RulePattern) {
                $ruleLine = $candidateLine
                break
            }
        }

        if ($classification.HasImperative) {
            Add-Finding -Code 'B-REASON' -Severity 'WARN' -Category 'B' `
                -Title '祈使式强制规则缺少理由' `
                -Path $file.FullName -LineNumber ([int]$ruleLine.LineNo) -Excerpt (Get-Excerpt $ruleLine.Raw) `
                -Advice '改成「公司标准要求 X；本项目因为 Y，改成 Z」；写不出 Y 就不写这条。'
        }

        foreach ($downgrade in $classification.Downgrades) {
            Add-Finding -Code $downgrade.Code -Severity 'INFO' -Category 'B' `
                -Title '规则措辞已降噪为 info' `
                -Path $file.FullName -LineNumber ([int]$ruleLine.LineNo) -Excerpt (Get-Excerpt $ruleLine.Raw) `
                -Advice ($downgrade.Reason + '；不计警告，不要求理由词。')
        }
    }
}

# C. 个人偏好层越界
if ($personalFiles.Count -gt 0) {
    foreach ($file in $personalFiles) {
        $lines = @(Read-Utf8Lines -Path $file.FullName)
        $machineLevel = 0
        $inMachineSection = $false

        for ($i = 0; $i -lt $lines.Count; $i++) {
            $lineText = [string]$lines[$i]

            $headingMatch = [regex]::Match($lineText, '^(#{1,6})\s+(.+?)\s*$')
            if ($headingMatch.Success) {
                $headingLevel = $headingMatch.Groups[1].Value.Length
                $headingText = $headingMatch.Groups[2].Value
                if ($headingText -match '本机|本地|环境|工作区') {
                    $inMachineSection = $true
                    $machineLevel = $headingLevel
                } elseif ($inMachineSection -and $headingLevel -le $machineLevel) {
                    $inMachineSection = $false
                    $machineLevel = 0
                }
            }

            $escape = Get-EscapeStatus -Path $file.FullName -LineNumber ($i + 1) -Text $lineText
            if ($escape.HasValid) { continue }

            $reasons = @(Get-PersonalReasons -Line $lineText -ProjectNames $projectNames)

            if ($inMachineSection) {
                $pathTypes = @('ProjectName', 'ProjectPath')
                $allowed = @($reasons | Where-Object { $pathTypes -contains $_.Type })
                $reasons = @($reasons | Where-Object { $pathTypes -notcontains $_.Type })
                if ($allowed.Count -gt 0) {
                    Add-Finding -Code 'C-MACHINE-ALLOW' -Severity 'INFO' -Category 'C' `
                        -Title '本机/工作区标题下的盘符、目录或工具路径已放行' `
                        -Path $file.FullName -LineNumber ($i + 1) -Excerpt (Get-Excerpt $lineText) `
                        -Advice ("按本机环境事实放行：" + (($allowed | ForEach-Object { $_.Text }) -join '；') + '；app/server/admin、端口、账号、接口路径仍会报。')
                }
            }

            if ($reasons.Count -eq 0) { continue }
            $reasonText = ($reasons | ForEach-Object { $_.Text }) -join '；'
            Add-Finding -Code 'C-PERSONAL' -Severity 'ERROR' -Category 'C' `
                -Title '个人偏好层写了项目要求，请移到项目或公司层' `
                -Path $file.FullName -LineNumber ($i + 1) -Excerpt (Get-Excerpt $lineText) `
                -Advice ("删除个人层的项目要求。命中依据：" + $reasonText)
        }
    }
}

# D. 公司真源污染
foreach ($file in $broadFiles) {
    $lines = @(Read-Utf8Lines -Path $file.FullName)
    $previousNonEmpty = ''

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $lineText = [string]$lines[$i]

        $escape = Get-EscapeStatus -Path $file.FullName -LineNumber ($i + 1) -Text $lineText
        if ($escape.HasValid) {
            if (-not [string]::IsNullOrWhiteSpace($lineText)) { $previousNonEmpty = $lineText }
            continue
        }

        $nameReasons = @(Get-ProjectNameReasons -Line $lineText -ProjectNames $projectNames)
        $pathReasons = @(Get-PrivatePathReasons -Line $lineText)

        if ($nameReasons.Count -gt 0 -and (Test-ExampleContext -Line $lineText -PreviousNonEmptyLine $previousNonEmpty)) {
            Add-Finding -Code 'D-EXAMPLE' -Severity 'INFO' -Category 'D' `
                -Title '项目名处于例子/案例上下文，按允许处理' `
                -Path $file.FullName -LineNumber ($i + 1) -Excerpt (Get-Excerpt $lineText) `
                -Advice ("同行或最近上文含例：/案例/快照/详见 附录：" + ($nameReasons -join '；') + '；不计错误。仍会检查本机私有路径。')
            $nameReasons = @()
        }

        $reasons = @($nameReasons) + @($pathReasons)
        if ($reasons.Count -gt 0) {
            Add-Finding -Code 'D-SOURCE' -Severity 'ERROR' -Category 'D' `
                -Title '公司真源里出现项目/本机专属内容' `
                -Path $file.FullName -LineNumber ($i + 1) -Excerpt (Get-Excerpt $lineText) `
                -Advice ("把项目/本机专属内容移到项目层或本机层，真源只留中性表述。命中依据：" + ($reasons -join '；'))
        }

        if (-not [string]::IsNullOrWhiteSpace($lineText)) { $previousNonEmpty = $lineText }
    }
}

$countA = @($script:Findings | Where-Object { $_.Category -eq 'A' -and $_.Severity -eq 'ERROR' }).Count
$countB = @($script:Findings | Where-Object { $_.Category -eq 'B' -and $_.Severity -eq 'WARN' }).Count
$countC = @($script:Findings | Where-Object { $_.Category -eq 'C' -and $_.Severity -eq 'ERROR' }).Count
$countD = @($script:Findings | Where-Object { $_.Category -eq 'D' -and $_.Severity -eq 'ERROR' }).Count
$countEAbuse = @($script:Findings | Where-Object { $_.Category -eq 'E' -and $_.Severity -eq 'WARN' }).Count
$infoA = @($script:Findings | Where-Object { $_.Category -eq 'A' -and $_.Severity -eq 'INFO' }).Count
$infoB = @($script:Findings | Where-Object { $_.Category -eq 'B' -and $_.Severity -eq 'INFO' }).Count
$infoC = @($script:Findings | Where-Object { $_.Category -eq 'C' -and $_.Severity -eq 'INFO' }).Count
$infoD = @($script:Findings | Where-Object { $_.Category -eq 'D' -and $_.Severity -eq 'INFO' }).Count
$infoE = @($script:Findings | Where-Object { $_.Category -eq 'E' -and $_.Severity -eq 'INFO' }).Count
$infoCount = @($script:Findings | Where-Object { $_.Severity -eq 'INFO' }).Count
$errorCount = $countA + $countC + $countD
$warnCount = $countB + $countEAbuse

Write-Output ''
Write-Output '============================================================'
Write-Output '规则分层检查器（唯一真源 + 引用规则）'
Write-Output '============================================================'
Write-Output ("宽侧（公司真源）: {0}" -f $broadItem.FullName)
Write-Output ("  文件数: {0}；纳入比对的段落数: {1}" -f $broadFiles.Count, $broadUnitCount)
Write-Output ("窄侧（项目规则）: {0}" -f $narrowItem.FullName)
Write-Output ("  文件数: {0}" -f $narrowFiles.Count)
if ($null -ne $personalItem) {
    Write-Output ("个人配置（本机）: {0}" -f $personalItem.FullName)
    Write-Output ("  文件数: {0}" -f $personalFiles.Count)
} else {
    Write-Output '个人配置（本机）: 未提供，跳过 C'
}
if ($projectNames.Count -gt 0) {
    Write-Output ("推断的项目名: {0}" -f ($projectNames -join '、'))
} else {
    Write-Output '推断的项目名: 未识别到（C/D 仍会检查目录、端口、账号、接口路径和私有路径）'
}
Write-Output ("失败阈值: -FailOn {0}" -f $FailOn)
Write-Output ''

$categories = @(
    @{ Code = 'A'; Name = 'A 重复正文' },
    @{ Code = 'B'; Name = 'B 特例缺理由' },
    @{ Code = 'C'; Name = 'C 个人越界' },
    @{ Code = 'D'; Name = 'D 真源污染' },
    @{ Code = 'E'; Name = 'E 逃生标记滥用' }
)

foreach ($category in $categories) {
    $items = @($script:Findings | Where-Object { $_.Category -eq $category.Code -and $_.Severity -ne 'INFO' })
    if ($items.Count -eq 0) { continue }
    Write-Output ("---- {0}（{1} 条）----" -f $category.Name, $items.Count)
    foreach ($finding in $items) {
        Write-Output ("[{0}][{1}] {2}" -f $finding.Severity, $finding.Code, $finding.Title)
        Write-Output ("  位置: {0}:{1}" -f $finding.Path, $finding.LineNumber)
        Write-Output ("  首行: {0}" -f $finding.Excerpt)
        if ($finding.MatchedPath) {
            Write-Output ("  命中宽侧: {0}:{1}" -f $finding.MatchedPath, $finding.MatchedLine)
            Write-Output ("  宽侧原文: {0}" -f $finding.MatchedExcerpt)
        }
        Write-Output ("  建议: {0}" -f $finding.Advice)
        Write-Output ''
    }
}

$infoItems = @($script:Findings | Where-Object { $_.Severity -eq 'INFO' })
if ($infoItems.Count -gt 0) {
    Write-Output ("---- 放行/降噪提示（{0} 条，不计错误/警告）----" -f $infoItems.Count)
    foreach ($finding in $infoItems) {
        Write-Output ("[INFO][{0}] {1}" -f $finding.Code, $finding.Title)
        Write-Output ("  位置: {0}:{1}" -f $finding.Path, $finding.LineNumber)
        Write-Output ("  首行: {0}" -f $finding.Excerpt)
        Write-Output ("  说明: {0}" -f $finding.Advice)
        Write-Output ''
    }
}

Write-Output '------------------------ 统计 ------------------------'
Write-Output ("A 重复正文        : {0} 个错误" -f $countA)
Write-Output ("B 特例缺理由      : {0} 个警告（{1} 条降噪提示）" -f $countB, $infoB)
Write-Output ("C 个人越界        : {0} 个错误（{1} 条放行提示）" -f $countC, $infoC)
Write-Output ("D 真源污染        : {0} 个错误（{1} 条放行提示）" -f $countD, $infoD)
Write-Output ("E 逃生标记        : {0} 条提示，{1} 个滥用警告" -f $infoE, $countEAbuse)
Write-Output ("合计              : {0} 个错误，{1} 个警告，{2} 条提示" -f $errorCount, $warnCount, $infoCount)

$exitCode = 0
if ($errorCount -gt 0) {
    $exitCode = 1
    Write-Output '结论: 不通过（存在错误）'
} elseif ($warnCount -gt 0 -and $FailOn -eq 'warn') {
    $exitCode = 1
    Write-Output '结论: 不通过（-FailOn warn 将警告视为失败）'
} elseif ($warnCount -gt 0) {
    Write-Output '结论: 通过（有警告；-FailOn error 不阻断）'
} elseif ($infoCount -gt 0) {
    Write-Output '结论: 通过（仅有放行/降噪提示，不计错误和警告）'
} else {
    Write-Output '结论: 通过（未发现形式问题；语义冲突仍需人裁决）'
}
Write-Output ("退出码: {0}" -f $exitCode)

exit $exitCode
