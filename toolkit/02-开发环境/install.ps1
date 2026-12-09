#requires -Version 5.1
<#
.SYNOPSIS
    装齐开发依赖：默认只打印将要执行的命令（dry-run），加 -Apply 才真的装。

.DESCRIPTION
    覆盖 git / node / pnpm / python / vscode(可选) / docker(可选) / flutter(可选)。
    按「winget 优先 → 其次 choco → 都没有就给官方下载链接」的顺序给命令。

    三条硬约束（写死在脚本里，不给开关）：
      1. 默认 dry-run，只打印不执行；
      2. 不静默改系统 PATH、不改注册表、不动项目文件；
      3. 真要改环境变量时，脚本一律拒绝自动做，只打印「改什么、怎么撤销」。

    -Apply 前的保护：先打印「会做什么 / 怎么撤销 / 怎么验证」，再要求手工输入大写 YES。
    输错或直接回车 = 取消，什么都不执行。

    退出码：0 = 全部已满足或全部执行成功；1 = 有命令失败；2 = 用户取消。

.PARAMETER Apply
    真的执行安装命令。不加就只打印。

.PARAMETER Only
    只处理这几项，逗号分隔，例如 -Only git,node,pnpm。默认处理基础四项（git,node,pnpm,python）。

.PARAMETER Include
    额外加装可选件，逗号分隔，可取值 code、docker、flutter，例如 -Include code,docker。

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
    # 只是看看要装什么、用什么命令、怎么撤销

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Include code,docker -Apply
    # 真的装：会先问一次，输入 YES 才开始
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [string[]]$Only = @(),
    [string[]]$Include = @()
)

$ErrorActionPreference = 'Continue'

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8
} catch { }

# ---------------------------------------------------------------------------
# 参数归一化：兼容 -Only 'git,node' 与 -Only git node 两种写法
# ---------------------------------------------------------------------------
function Expand-NameList {
    param([string[]]$InputList)
    $out = @()
    foreach ($raw in $InputList) {
        if ([string]::IsNullOrWhiteSpace($raw)) { continue }
        foreach ($part in ($raw -split ',')) {
            $t = $part.Trim().ToLower()
            if (-not [string]::IsNullOrWhiteSpace($t)) { $out += $t }
        }
    }
    return $out
}

$onlySet = Expand-NameList -InputList $Only
$includeSet = Expand-NameList -InputList $Include

if ($onlySet.Count -eq 0) { $onlySet = @('git', 'node', 'pnpm', 'python') }
foreach ($extra in $includeSet) {
    if ($onlySet -notcontains $extra) { $onlySet += $extra }
}

# ---------------------------------------------------------------------------
# 选包管理器：winget 优先，其次 choco，都没有就只能给下载链接
# ---------------------------------------------------------------------------
$winget = Get-Command 'winget' -ErrorAction SilentlyContinue
$choco = Get-Command 'choco' -ErrorAction SilentlyContinue

if ($null -ne $winget) {
    $packageManager = 'winget'
} elseif ($null -ne $choco) {
    $packageManager = 'choco'
} else {
    $packageManager = 'manual'
}

# ---------------------------------------------------------------------------
# 每一项的定义
#   Key        内部键
#   Name       显示名
#   Command    用来判断「装没装」的命令
#   Why        为什么要装
#   WingetId   winget 包 ID（用 winget search 核对过再执行）
#   ChocoName  choco 包名
#   ManualUrl  没有包管理器时的官方下载页
#   Verify     装完怎么验证
#   Undo       怎么撤销
#   Note       额外说明（可选）
#   DependsOn  依赖项：依赖没满足就先不装这一项
#   Custom     非包管理器的命令（数组：可执行文件 + 参数），例如 pnpm
# ---------------------------------------------------------------------------
$definitions = @{
    git = [pscustomobject]@{
        Key = 'git'; Name = 'Git'; Command = 'git'
        Why = '版本管理。拉代码、提交、开分支，没有它什么都做不了。'
        WingetId = 'Git.Git'; ChocoName = 'git'
        ManualUrl = 'https://git-scm.com/download/win'
        Verify = 'git --version'
        Undo = 'winget uninstall Git.Git  （choco：choco uninstall git -y）'
        Note = '装完还要配一次身份：git config --global user.name / user.email，否则提交记录是空的。'
    }
    node = [pscustomobject]@{
        Key = 'node'; Name = 'Node.js LTS'; Command = 'node'
        Why = '跑前端构建、脚本、绝大多数 AI 命令行工具。请装 LTS 版，不要装 Current。'
        WingetId = 'OpenJS.NodeJS.LTS'; ChocoName = 'nodejs-lts'
        ManualUrl = 'https://nodejs.org/zh-cn/download'
        Verify = 'node --version'
        Undo = 'winget uninstall OpenJS.NodeJS.LTS  （choco：choco uninstall nodejs-lts -y）'
        Note = '装完要新开一个终端才认得到 node；同一个终端里 PATH 不会自动刷新。'
    }
    pnpm = [pscustomobject]@{
        Key = 'pnpm'; Name = 'pnpm'; Command = 'pnpm'
        Why = '多数新前端项目实际用的包管理器；仓库里写了 pnpm-lock.yaml 就必须用它。'
        WingetId = $null; ChocoName = $null
        ManualUrl = 'https://pnpm.io/installation'
        Verify = 'pnpm --version'
        Undo = 'npm uninstall -g pnpm'
        Note = '通过 npm 全局安装，所以必须先有 Node.js。'
        DependsOn = 'node'
    }
    python = [pscustomobject]@{
        Key = 'python'; Name = 'Python 3.12'; Command = 'python'
        Why = '数据处理脚本、部分构建与证书工具用得上。'
        WingetId = 'Python.Python.3.12'; ChocoName = 'python312'
        ManualUrl = 'https://www.python.org/downloads/windows/'
        Verify = 'python --version'
        Undo = 'winget uninstall Python.Python.3.12  （choco：choco uninstall python312 -y）'
        Note = 'Windows 自带一个「应用商店占位符」python.exe，装完要确认命令真的生效；' +
               '如果还是打不开，到「设置 → 应用 → 高级应用设置 → 应用执行别名」把 python.exe / python3.exe 关掉。'
    }
    code = [pscustomobject]@{
        Key = 'code'; Name = 'VS Code'; Command = 'code'
        Why = '写代码的编辑器。用别的编辑器也行，只是本工具包的路径写法按 VS Code 举的例子。'
        WingetId = 'Microsoft.VisualStudioCode'; ChocoName = 'vscode'
        ManualUrl = 'https://code.visualstudio.com/download'
        Verify = 'code --version'
        Undo = 'winget uninstall Microsoft.VisualStudioCode  （choco：choco uninstall vscode -y）'
    }
    docker = [pscustomobject]@{
        Key = 'docker'; Name = 'Docker Desktop'; Command = 'docker'
        Why = '用容器起数据库等本地依赖，减少「在我电脑上能跑」。不用容器可以不装。'
        WingetId = 'Docker.DockerDesktop'; ChocoName = 'docker-desktop'
        ManualUrl = 'https://www.docker.com/products/docker-desktop/'
        Verify = 'docker --version；再跑 docker info 确认引擎在运行'
        Undo = 'winget uninstall Docker.DockerDesktop  （choco：choco uninstall docker-desktop -y）'
        Note = 'Windows 家庭版可能需要 WSL2；装完要手动启动一次 Docker Desktop，右上角绿灯才算可用。公司电脑装它要先问 IT。'
    }
    flutter = [pscustomobject]@{
        Key = 'flutter'; Name = 'Flutter SDK'; Command = 'flutter'
        Why = '做手机 / 桌面 App 才需要。只写网页或后端可以不装。'
        WingetId = $null; ChocoName = $null
        ManualUrl = 'https://docs.flutter.dev/get-started/install/windows'
        Verify = 'flutter --version；再跑 flutter doctor 看整条工具链'
        Undo = '删掉解压出来的 flutter 目录，并把你加到 PATH 里的那一行删掉。脚本不动 PATH，所以一般不需要撤销。'
        Note = 'Flutter 官方只提供「下载压缩包」和「git clone」两种装法，没有一条命令装完的官方方式，' +
               '所以本脚本不替你装，只告诉你步骤（见下面「手动步骤」）。'
    }
}

# ---------------------------------------------------------------------------
# 依赖顺序：被依赖的先装
# ---------------------------------------------------------------------------
$order = @('git', 'node', 'pnpm', 'python', 'code', 'docker', 'flutter')

$plan = @()
foreach ($key in $order) {
    if ($onlySet -contains $key) { $plan += $definitions[$key] }
}
foreach ($key in $onlySet) {
    if (-not $definitions.ContainsKey($key)) {
        Write-Output ('⚠️  参数里有不认识的项：' + $key + '（可取值：git,node,pnpm,python,code,docker,flutter）')
    }
}

# ---------------------------------------------------------------------------
# 生成每一项要执行的命令
# ---------------------------------------------------------------------------
function Get-InstallCommand {
    param($Def, [string]$PackageManager)

    if ($Def.Key -eq 'pnpm') {
        return @([pscustomobject]@{ Exe = 'npm'; Args = @('install', '-g', 'pnpm@latest') })
    }
    if ($Def.Key -eq 'flutter') {
        return @()   # 没有包管理器安装方式，走「手动步骤」
    }
    if ($PackageManager -eq 'winget') {
        return @([pscustomobject]@{
            Exe  = 'winget'
            Args = @('install', '--id', $Def.WingetId, '-e', '--source', 'winget',
                     '--accept-package-agreements', '--accept-source-agreements')
        })
    }
    if ($PackageManager -eq 'choco') {
        return @([pscustomobject]@{ Exe = 'choco'; Args = @('install', $Def.ChocoName, '-y') })
    }
    return @()
}

function Format-CommandLine {
    param($Command)
    $quoted = foreach ($a in $Command.Args) {
        if ($a -match '\s') { '"' + $a + '"' } else { $a }
    }
    return ($Command.Exe + ' ' + ($quoted -join ' '))
}

# 「找到了这个命令」不等于「这个命令能用」。
# Windows 上最典型的坑：python.exe 只是应用商店占位符，能找到、跑起来无声失败（退出码 9009）。
function Test-ToolUsable {
    param($Def, $CommandInfo)
    if ($null -eq $CommandInfo) { return $false }
    if ($Def.Key -ne 'python') { return $true }
    try {
        $out = & $CommandInfo.Source --version 2>&1
        $code = $LASTEXITCODE
    } catch {
        return $false
    }
    $text = (($out | ForEach-Object { "$_" }) -join ' ').Trim()
    if ($code -ne 0 -or [string]::IsNullOrWhiteSpace($text)) { return $false }
    return $true
}

# ---------------------------------------------------------------------------
# 开头：说清楚这次会做什么
# ---------------------------------------------------------------------------
$line = '=' * 74
if ($Apply) {
    Write-Output ''
    Write-Output '=== install.ps1  执行模式（-Apply）==='
} else {
    Write-Output ''
    Write-Output '=== install.ps1  预演模式（dry-run，默认）==='
}

Write-Output ('包管理器：' + $packageManager + $(if ($packageManager -eq 'manual') { '（没找到 winget 也没找到 choco，只能给官方下载链接）' } else { '' }))
Write-Output ('要处理：' + (($plan | ForEach-Object { $_.Key }) -join ', '))
Write-Output $line
Write-Output '会做什么：'
Write-Output '  · 先检查每一项装没装；装了就跳过，不动它'
Write-Output '  · 没装的，把安装命令打印出来'
if ($Apply) {
    Write-Output '  · 加 -Apply 了：打印完会问你一次，输入大写 YES 才真的执行这些命令'
} else {
    Write-Output '  · 只是打印，一条命令都不会执行'
}
Write-Output ''
Write-Output '不会做什么：'
Write-Output '  · 不改系统 PATH、不改注册表、不改任何环境变量'
Write-Output '  · 不碰项目文件、不装没在上面列出来的东西'
Write-Output '  · 不卸载、不升级你已经装好的软件（版本偏低只会提示你手动升）'
Write-Output ''
Write-Output '怎么撤销：'
Write-Output '  · 每一行安装命令下面都写了对应的卸载命令；软件包级卸载是干净的'
Write-Output '  · 想更稳妥：动手前先在 Windows 里建一个系统还原点（搜索「创建还原点」）'
Write-Output '  · 本脚本不写 PATH，所以不需要手工回滚 PATH'
Write-Output $line

# ---------------------------------------------------------------------------
# 逐项处理
# ---------------------------------------------------------------------------
$toInstall = @()
$skipped = @()
$manualOnly = @()
$index = 0

foreach ($def in $plan) {
    $index++
    Write-Output ''
    $existing = Get-Command $def.Command -ErrorAction SilentlyContinue
    $satisfied = Test-ToolUsable -Def $def -CommandInfo $existing

    # 依赖检查：例如 pnpm 需要 node
    $depMissing = $null
    if ($def.PSObject.Properties.Name -contains 'DependsOn' -and $def.DependsOn) {
        $depDef = $definitions[$def.DependsOn]
        if ($null -eq (Get-Command $depDef.Command -ErrorAction SilentlyContinue)) {
            # 依赖这一轮会被装上，就不算缺
            if ($toInstall | Where-Object { $_.Def.Key -eq $depDef.Key }) {
                $depMissing = $null
            } else {
                $depMissing = $depDef.Name
            }
        }
    }

    if ($satisfied) {
        Write-Output ('[' + $index + '/' + $plan.Count + '] ' + $def.Name + ' —— 已装，跳过')
        Write-Output ('      位置：' + $existing.Source)
        Write-Output ('      验证：' + $def.Verify)
        $skipped += $def
        continue
    }

    $commands = Get-InstallCommand -Def $def -PackageManager $packageManager

    if ($existing -and -not $satisfied) {
        Write-Output ('      注意：找到了 ' + $def.Command + '（' + $existing.Source + '），但它跑不起来，按「没装」处理。')
    }

    if ($commands.Count -eq 0) {
        Write-Output ('[' + $index + '/' + $plan.Count + '] ' + $def.Name + ' —— 没有命令行安装方式，给你手动步骤')
        Write-Output ('      为什么装：' + $def.Why)
        Write-Output ('      官方下载页：' + $def.ManualUrl)
        if ($def.Key -eq 'flutter') {
            Write-Output '      手动步骤：'
            Write-Output '        1) 打开上面的官方下载页，下 Windows 的 zip（不要用第三方整合包）'
            Write-Output '        2) 解压到一个纯英文、无空格的目录，例如 D:\dev\flutter'
            Write-Output '        3) 把该目录下的 bin 加进「用户变量」PATH（只改用户变量，不要改系统变量）'
            Write-Output '           撤销办法：把刚加的那一行删掉即可；改之前先记下原来的 PATH 全文'
            Write-Output '        4) 新开一个终端，跑 flutter --version 与 flutter doctor'
            Write-Output '        5) 国内网络下载慢时，可以设两个用户环境变量指向社区镜像：'
            Write-Output '           FLUTTER_STORAGE_BASE_URL、PUB_HOSTED_URL，具体地址以 Flutter 中文文档的中国镜像说明为准'
            Write-Output '           撤销办法：改之前把这两个变量的原值记下来，不需要时改回或删除'
        }
        Write-Output ('      装完验证：' + $def.Verify)
        Write-Output ('      怎么撤销：' + $def.Undo)
        $manualOnly += $def
        continue
    }

    Write-Output ('[' + $index + '/' + $plan.Count + '] ' + $def.Name + ' —— 需要装')
    Write-Output ('      为什么装：' + $def.Why)
    Write-Output '      将执行：'
    foreach ($cmd in $commands) {
        Write-Output ('        ' + (Format-CommandLine $cmd))
    }
    if ($depMissing) {
        Write-Output ('      ⚠️ 它依赖 ' + $depMissing + '，这个依赖不在本次计划里。先装依赖，否则这条会失败。')
    }
    Write-Output ('      装完验证：' + $def.Verify)
    Write-Output ('      怎么撤销：' + $def.Undo)
    if ($def.PSObject.Properties.Name -contains 'Note' -and $def.Note) {
        Write-Output ('      补充：' + $def.Note)
    }
    $toInstall += [pscustomobject]@{ Def = $def; Commands = $commands }
}

Write-Output ''
Write-Output $line
Write-Output ('合计：已装跳过 ' + $skipped.Count + ' 项 / 计划安装 ' + $toInstall.Count + ' 项 / 需手动 ' + $manualOnly.Count + ' 项')

if ($packageManager -eq 'choco') {
    Write-Output '注意：choco 的包名可能随版本变，执行前建议先跑 choco search <包名> 核对。'
}
if ($packageManager -eq 'manual') {
    Write-Output '注意：这台机器 winget 和 choco 都没有。可以先用「应用商店 / 官方下载页」手装，'
    Write-Output '     或者装一个 winget（Windows 10 1809 以上通常自带「应用安装程序」），再回来跑本脚本。'
}

if ($toInstall.Count -eq 0) {
    Write-Output ''
    Write-Output '没有需要用包管理器装的东西。下一步：跑 doctor.ps1 复查，然后按「新机器从零到能干活.md」继续。'
    exit 0
}

# ---------------------------------------------------------------------------
# 执行
# ---------------------------------------------------------------------------
if (-not $Apply) {
    Write-Output ''
    Write-Output '以上是预演。确认没问题后，加 -Apply 再跑一次才会真的执行：'
    Write-Output '  powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Apply'
    Write-Output '（执行前它会再问你一次，输入大写 YES 才开始；输错就是取消。）'
    exit 0
}

Write-Output ''
Write-Output '准备真的执行上面这些命令。'
Write-Output '现在按 Ctrl+C 还来得及退出。'
$answer = Read-Host '确认执行请输入大写 YES'
if ($answer -ne 'YES') {
    Write-Output '已取消，没有执行任何命令，系统没有任何改动。'
    exit 2
}

$failed = @()
foreach ($entry in $toInstall) {
    $def = $entry.Def
    Write-Output ''
    Write-Output ('--- 开始安装：' + $def.Name + ' ---')
    foreach ($cmd in $entry.Commands) {
        $cmdline = Format-CommandLine $cmd
        Write-Output ('> ' + $cmdline)
        try {
            & $cmd.Exe @($cmd.Args)
            $code = $LASTEXITCODE
        } catch {
            Write-Output ('  执行出错：' + $_.Exception.Message)
            $code = -1
        }
        if ($code -ne 0) {
            Write-Output ('  ✗ 退出码 ' + $code + '，这一项算失败。撤销：' + $def.Undo)
            $failed += $def.Name
            break
        }
        Write-Output '  ✓ 命令返回 0'
    }
    $check = Get-Command $def.Command -ErrorAction SilentlyContinue
    if ($null -eq $check) {
        Write-Output ('  ⚠️ 装完了但当前终端还找不到 ' + $def.Command + '：新开一个终端再验证，PATH 才会刷新。')
    } else {
        Write-Output ('  ✓ 现在能找到：' + $check.Source)
    }
}

Write-Output ''
Write-Output $line
if ($failed.Count -eq 0) {
    Write-Output '✅ 计划内的安装命令都返回成功了。'
    Write-Output '下一步：新开一个终端，跑 doctor.ps1 复查；再按「新机器从零到能干活.md」往下走。'
    exit 0
} else {
    Write-Output ('❌ 有 ' + $failed.Count + ' 项失败：' + ($failed -join '、'))
    Write-Output '排查顺序：① 看报错里的网络/权限关键字 → 翻「常见故障对照表.md」；'
    Write-Output '          ② 包名对不对 → winget search / choco search 核对；'
    Write-Output '          ③ 还不行就走官方下载页手装，装法见「新机器从零到能干活.md」。'
    exit 1
}
