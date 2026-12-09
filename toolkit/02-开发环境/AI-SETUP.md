# AI-SETUP：让 AI 帮你配开发环境

> 这份是给 AI 员工（Claude Code / Codex / Cursor / Orca / 其它）的指令包，不是给人从头读的。
> 人要看的是 `README.md` 和 `新机器从零到能干活.md`。
>
> **一句话边界**：AI 可以查、可以打印、可以修自己权限范围内的东西；**装软件、改环境变量、改系统设置必须先问人**。

# 你能做什么

- 跑 `doctor.ps1` 体检，读懂 `-Json` 输出，逐项说清「可用 / 版本偏低 / 缺失」。
- 跑 `install.ps1` 的 dry-run，把「要装什么、用什么命令、怎么撤销」讲给人听。
- 按 `常见故障对照表.md` 的排查命令**执行只读命令**，把结果对照现象给出最可能的原因。
- 帮人按 `新机器从零到能干活.md` 走一遍，在每一步卡住时定位到具体命令和具体原因。
- 按 `templates/` 把新仓库的 6 份配置复制到位，并按每个文件顶部的「换项目要改哪里」改好。
- 写「环境基线记录」：把 `doctor.ps1 -Json` 的输出整理成一份可对比的清单。

**你绝对不能自己做（必须先问，得到明确同意才做）**：

- 加 `-Apply` 跑安装；或者绕过脚本直接 `winget install` / `choco install` / `npm i -g`。
- 改 PATH、改任何环境变量、改执行策略、改注册表、改 WSL 配置。
- 卸载、升级别人已经装好的软件。
- 把任何 token / 密钥 / 密码写进文件、命令或对话。
- 为了「让它跑起来」给仓库加 `strict-ssl=false`、`--force`、`node_modules` 之类的绕过手段。

**可以自己做的**：只读查询（`--version`、`where.exe`、`Get-Command`、`docker info`、`flutter doctor`）、写报告、复制模板、改你自己新建的文件。

# 先确认这些事实

动手前先取到下面这些事实，不要靠猜、不要凭记忆说版本。

```powershell
# ① 我在哪台机器、什么系统、什么 PowerShell
$env:COMPUTERNAME; [System.Environment]::OSVersion.VersionString; $PSVersionTable.PSVersion.ToString()

# ② 环境现状（一次拿全，机器可读）
powershell -NoProfile -ExecutionPolicy Bypass -File .\doctor.ps1 -Json

# ③ 这台机器上有没有包管理器
Get-Command winget,choco -ErrorAction SilentlyContinue | Select-Object Name,Source
winget --version

# ④ 项目要求是什么（决定了「必需项」是哪几个）
Get-ChildItem -Force . | Where-Object { $_.Name -in @('.nvmrc','.fvmrc','package.json','pnpm-lock.yaml','package-lock.json','pyproject.toml','pubspec.yaml','go.mod','Cargo.toml') } | Select-Object Name
Get-ChildItem -Force .github\workflows -ErrorAction SilentlyContinue | Select-Object Name

# ⑤ 磁盘够不够
Get-PSDrive C,D | Select-Object Name,@{n='FreeGB';e={[math]::Round($_.Free/1GB,1)}}

# ⑥ 人说「跑不起来」时，先要这三样，别自己猜
git status --short
git log --oneline -3
# 以及：完整的报错原文（不是概括）
```

判断口径（照做，别自创）：

- 项目有 `pnpm-lock.yaml` → 包管理器是 pnpm，**禁止**用 npm 装。
- 有 `.nvmrc` / `.fvmrc` → 版本以它为准，**优先服从项目**，不要按 `最低环境要求.md` 强行升级。
- CI 配置里写了版本号 → 那是发布基线，本机要向它对齐。
- `doctor.ps1 -Json` 里 `RequiredPassed: false` → 先解决 `FailedRequired`，别急着查别的。

# 步骤

1. **取事实**。跑「先确认这些事实」里的 ①–⑤，把结果贴出来（不要概括成「都正常」）。
2. **判必需项**。按项目文件决定 `-Require` 列表：纯网页默认四项；有 `pubspec.yaml` 或 `build.gradle` 加 `java,flutter`；有 `docker-compose.yml` 加 `docker`。
3. **体检**。`doctor.ps1 -Require <上一步的列表>`；把 `❌` / `⚠️` 项逐条列出来，写清「缺什么 / 最低要求多少 / 现在多少」。
4. **出方案，不动手**。跑 `install.ps1`（dry-run，**不加 -Apply**），把输出转述给人：每一项为什么装、命令是什么、怎么验证、怎么撤销。
5. **等人点头**。明确问一句「要我按这些命令装吗，还是你自己装？」。得到明确同意后，才可以在**有人看着**的情况下加 `-Apply`；没得到同意就停在这里，把命令交给人。
6. **装完复查**。新开终端（PATH 要刷新），再跑一次 `doctor.ps1`；逐项对比装之前，说清哪几项从 `❌` 变成 `✅`。
7. **跑起来才算完**。按仓库 README 装依赖、起服务；`--frozen-lockfile` 报锁文件不一致时，**停下问人**，不要删锁文件。
8. **记基线**。把最终 `doctor.ps1 -Json` 输出整理成一份清单（机器名、系统、各项版本、检查时间），交给人存进项目环境文档。
9. **别越界收尾**。你只负责「环境」，不负责「改业务代码」「升框架版本」「重装系统」。

# 失败怎么判断与回滚

## 怎么判断「失败了」，而不是「看起来不对」

| 情况 | 判定 | 你该做什么 |
|---|---|---|
| 命令退出码非 0 | 失败 | 停下来看报错，不要连着重试第三次 |
| 命令退出码 0 但输出为空 | 可疑：常见于假 `python`（退出码 9009）或输出走 stderr | 查 `$LASTEXITCODE`，再用 `常见故障对照表.md` 第 2 条 |
| `Get-Command` 有、跑起来失败 | 失败 | 同上；「能找到」不等于「能用」 |
| 装完当前终端仍找不到命令 | 不算失败 | 新开终端再验证，PATH 需要刷新 |
| `docker --version` 成功但 `docker info` 失败 | 部分可用 | 报「CLI 装了、引擎没起」，不要报「装好了」 |
| 依赖装完但项目起不来 | 未完成 | 报「环境装好了、项目还没跑通」，不要说「环境配好了」 |

**禁止把没验证的说成通过**：没跑过的命令不许写「应该可以」，没见过的界面不许写「已确认」。

## 回滚口径

- **装错了 / 装重复了**：用安装项下面写的那条卸载命令（`winget uninstall <ID>` / `npm uninstall -g <包>` / `choco uninstall <包> -y`）。
- **改过环境变量**（只在人明确同意后才会发生）：改之前**先把原值完整存一份**（`[Environment]::GetEnvironmentVariable('Path','User')`）；回滚就是把原值写回，不是「删掉那一条就算」。
- **弄脏了工作区**：`git status` 看清再动。**禁止** `git reset --hard` / `git clean -fd` 清别人未提交的改动；要清先问。
- **装到一半失败**：先按卸载命令清掉这一项，再查原因；不要在半成品上继续叠装。
- **实在回不去**：如实说「我改了什么、现在是什么状态、建议怎么恢复（系统还原点 / 重装该项）」，并把证据贴上。**不要为了看起来干净而隐瞒半成品状态。**

# 完成后必须回报什么

按这五段写，缺一段就算没交付：

1. **这台机器的事实**：机器名、系统版本、PowerShell 版本、检查时间。
2. **体检结果**：`doctor.ps1` 里每一项的「状态 / 版本 / 是否满足最低要求」；必需项是否全 `ok`；退出码是多少。
3. **真实执行记录**：你实际跑了哪些命令（原样贴），每条的结果（退出码 + 关键输出）。**dry-run 就写 dry-run，别写得像装过了。**
4. **系统改动清单**：装了/改了什么；**没做的也要写**（例：「未改 PATH、未改环境变量、未执行任何 -Apply」）。
5. **还差什么 + 下一步**：哪些项没解决、卡在哪、需要人决策什么（例：「要不要用公司内网镜像」「这台机器装 Docker 要不要先问 IT」）。

回报格式示例（照这个骨架，内容换成真的）：

```
机器：<机器名> | <系统> | PowerShell <版本> | 检查于 <时间>
体检：必需项 git,node,npm,powershell 全部 ok，退出码 0
      ⚠️ docker：CLI 29.x 已装，引擎没在运行 → 需要人工启动 Docker Desktop
      ❌ python：只有应用商店占位符（退出码 9009）→ 需要装真 Python
实际执行：doctor.ps1（-Json）、install.ps1（dry-run，未加 -Apply）
系统改动：无
还差：python 未装（等确认）；docker 引擎未起（需人工）
需要你决定：python 装 3.12 吗？要我执行安装命令，还是你自己装？
```
