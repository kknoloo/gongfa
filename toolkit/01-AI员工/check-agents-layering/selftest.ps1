[CmdletBinding()]
param(
    [string]$ScriptPath
)

# 默认路径要在脚本体内算：Windows PowerShell 5.1 在参数绑定阶段 $PSScriptRoot 还是空的
if ([string]::IsNullOrWhiteSpace($ScriptPath)) {
    $ScriptPath = Join-Path $PSScriptRoot 'check-agents-layering.ps1'
}

$ErrorActionPreference = 'Stop'
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    $OutputEncoding = [Console]::OutputEncoding
} catch {
}

$checker = (Get-Item -LiteralPath $ScriptPath -Force).FullName
$fixtures = Join-Path $PSScriptRoot 'fixtures'
$wide = Join-Path $fixtures 'wide.md'
$narrowBad = Join-Path $fixtures 'narrow-bad.md'
$narrowGood = Join-Path $fixtures 'narrow-good.md'
$narrowWarn = Join-Path $fixtures 'narrow-warn.md'
$personalBad = Join-Path $fixtures 'personal-bad.md'
$personalGood = Join-Path $fixtures 'personal-good.md'
$personalMachineGood = Join-Path $fixtures 'personal-machine-good.md'
$personalMachineBad = Join-Path $fixtures 'personal-machine-bad.md'
$broadBad = Join-Path $fixtures 'broad-bad.md'
$broadExample = Join-Path $fixtures 'broad-example.md'
$broadExampleContext = Join-Path $fixtures 'broad-example-context.md'
$broadExamplePrivate = Join-Path $fixtures 'broad-example-private.md'
$narrowConditional = Join-Path $fixtures 'narrow-conditional.md'
$narrowEscape = Join-Path $fixtures 'narrow-escape.md'
$narrowEscapeAbuse = Join-Path $fixtures 'narrow-escape-abuse.md'

$powershellExe = (Get-Command powershell.exe -ErrorAction Stop).Source

$cases = @(
    [pscustomobject]@{
        Name          = 'bad narrow: duplicate body + missing reason'
        Broad         = $wide
        Narrow        = $narrowBad
        Personal      = ''
        FailOn        = 'error'
        ExpectedExit  = 1
        MustMatch     = @('A-DUP', 'B-REASON')
        MustNotMatch  = @()
    },
    [pscustomobject]@{
        Name          = 'good narrow: pointer + justified exception'
        Broad         = $wide
        Narrow        = $narrowGood
        Personal      = ''
        FailOn        = 'error'
        ExpectedExit  = 0
        MustMatch     = @()
        MustNotMatch  = @('[ERROR]')
    },
    [pscustomobject]@{
        Name          = 'warning only: -FailOn error allows'
        Broad         = $wide
        Narrow        = $narrowWarn
        Personal      = ''
        FailOn        = 'error'
        ExpectedExit  = 0
        MustMatch     = @('B-REASON')
        MustNotMatch  = @('[ERROR]')
    },
    [pscustomobject]@{
        Name          = 'warning only: -FailOn warn blocks'
        Broad         = $wide
        Narrow        = $narrowWarn
        Personal      = ''
        FailOn        = 'warn'
        ExpectedExit  = 1
        MustMatch     = @('B-REASON')
        MustNotMatch  = @()
    },
    [pscustomobject]@{
        Name          = 'personal layer contains project requirements'
        Broad         = $wide
        Narrow        = $narrowGood
        Personal      = $personalBad
        FailOn        = 'error'
        ExpectedExit  = 1
        MustMatch     = @('C-PERSONAL')
        MustNotMatch  = @()
    },
    [pscustomobject]@{
        Name          = 'broad source contains project/private content'
        Broad         = $broadBad
        Narrow        = $narrowGood
        Personal      = $personalGood
        FailOn        = 'error'
        ExpectedExit  = 1
        MustMatch     = @('D-SOURCE')
        MustNotMatch  = @()
    },
    [pscustomobject]@{
        Name          = 'D allows project name in same-line example context'
        Broad         = $broadExample
        Narrow        = $narrowGood
        Personal      = ''
        FailOn        = 'error'
        ExpectedExit  = 0
        MustMatch     = @('D-EXAMPLE')
        MustNotMatch  = @('[ERROR]')
    },
    [pscustomobject]@{
        Name          = 'D allows project name with example marker on previous line'
        Broad         = $broadExampleContext
        Narrow        = $narrowGood
        Personal      = ''
        FailOn        = 'error'
        ExpectedExit  = 0
        MustMatch     = @('D-EXAMPLE')
        MustNotMatch  = @('[ERROR]')
    },
    [pscustomobject]@{
        Name          = 'D example context still reports private path'
        Broad         = $broadExamplePrivate
        Narrow        = $narrowGood
        Personal      = ''
        FailOn        = 'error'
        ExpectedExit  = 1
        MustMatch     = @('D-SOURCE')
        MustNotMatch  = @()
    },
    [pscustomobject]@{
        Name          = 'C allows machine path under workspace heading'
        Broad         = $wide
        Narrow        = $narrowGood
        Personal      = $personalMachineGood
        FailOn        = 'error'
        ExpectedExit  = 0
        MustMatch     = @('C-MACHINE-ALLOW')
        MustNotMatch  = @('[ERROR]')
    },
    [pscustomobject]@{
        Name          = 'C still reports app/ under workspace heading'
        Broad         = $wide
        Narrow        = $narrowGood
        Personal      = $personalMachineBad
        FailOn        = 'error'
        ExpectedExit  = 1
        MustMatch     = @('C-PERSONAL')
        MustNotMatch  = @()
    },
    [pscustomobject]@{
        Name          = 'B conditional sentence downgraded to info'
        Broad         = $wide
        Narrow        = $narrowConditional
        Personal      = ''
        FailOn        = 'error'
        ExpectedExit  = 0
        MustMatch     = @('B-CONDITIONAL')
        MustNotMatch  = @('B-REASON', '[WARN]')
    },
    [pscustomobject]@{
        Name          = 'escape marker with reason exempts line'
        Broad         = $wide
        Narrow        = $narrowEscape
        Personal      = ''
        FailOn        = 'error'
        ExpectedExit  = 0
        MustMatch     = @('E-ALLOW')
        MustNotMatch  = @('B-REASON', '[WARN]')
    },
    [pscustomobject]@{
        Name          = 'escape marker without reason is abuse and does not exempt'
        Broad         = $wide
        Narrow        = $narrowEscapeAbuse
        Personal      = ''
        FailOn        = 'warn'
        ExpectedExit  = 1
        MustMatch     = @('E-ABUSE', 'B-REASON')
        MustNotMatch  = @()
    }
)

$failed = 0
foreach ($case in $cases) {
    $arguments = @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-File', $checker,
        '-Broad', $case.Broad,
        '-Narrow', $case.Narrow,
        '-FailOn', $case.FailOn
    )
    if (-not [string]::IsNullOrWhiteSpace($case.Personal)) {
        $arguments += @('-Personal', $case.Personal)
    }

    $output = & $powershellExe @arguments 2>&1 | Out-String
    $exitCode = $LASTEXITCODE
    $problems = New-Object System.Collections.ArrayList

    if ($exitCode -ne $case.ExpectedExit) {
        [void]$problems.Add("exit code was $exitCode, expected $($case.ExpectedExit)")
    }
    foreach ($marker in $case.MustMatch) {
        if ($output -notmatch [regex]::Escape($marker)) {
            [void]$problems.Add("missing marker $marker")
        }
    }
    foreach ($marker in $case.MustNotMatch) {
        if ($output -match [regex]::Escape($marker)) {
            [void]$problems.Add("unexpected marker $marker")
        }
    }

    if ($problems.Count -eq 0) {
        Write-Output ("PASS  {0}" -f $case.Name)
    } else {
        Write-Output ("FAIL  {0}" -f $case.Name)
        foreach ($problem in $problems) {
            Write-Output ("      - {0}" -f $problem)
        }
        $preview = $output
        if ($preview.Length -gt 4000) { $preview = $preview.Substring(0, 4000) + '...' }
        Write-Output '      ---- child output ----'
        Write-Output $preview
        Write-Output '      ----------------------'
        $failed++
    }
}

Write-Output ''
if ($failed -eq 0) {
    Write-Output ("SELFTEST PASS: {0}/{1} cases" -f $cases.Count, $cases.Count)
    exit 0
}
Write-Output ("SELFTEST FAIL: {0}/{1} cases failed" -f $failed, $cases.Count)
exit 1
