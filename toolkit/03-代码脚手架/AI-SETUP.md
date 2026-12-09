# AI-SETUP · 03 代码脚手架

> 给 AI 的指令包。人看 `README.md`，AI 按这份执行。
> 所有命令都是 **Windows PowerShell 5.1** 能直接跑的；本机没有 `pwsh` 也能用。

# 你能做什么

- 给一个新项目搭骨架：复制 `starter/`、替换 3 个变量、复制 4 份常用配置。
- 给一个已有项目补齐骨架：只补缺的那几样（CI / PR 模板 / `.gitignore` / `.gitattributes` / `.env.example`），**不覆盖人家已有的文件**。
- 按 `检查清单.md` 给仓库做体检，输出「已做 / 未做 / 需人工确认」三列。
- 帮用户把 CI 里的占位命令换成真实命令，并验证它在本地能跑。

# 先确认这些事实

先跑这几条，拿到真实状态再动手。**不要假设路径存在、也不要假设仓库是空的。**

```powershell
# 0) 中文正常输出
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

# 1) 骨架与常用配置在哪、有几份（starter 应为 6 个文件，常用配置 5 个）
$S = 'D:\Develope\company-dev-standard\toolkit\03-代码脚手架'
Get-ChildItem "$S\starter" -Recurse -File -Force | Select-Object FullName
Get-ChildItem "$S\常用配置" -File -Force | Select-Object Name

# 2) 目标仓库是否已有同名文件（有就不能覆盖）
$dst = '<新仓库路径>'
'README.md','AGENTS.md','.gitignore','.editorconfig','prettier.config.mjs','.gitattributes','.env.example',
'.github\workflows\ci.yml','.github\pull_request_template.md','docs\decisions\ADR-0000-template.md' |
  ForEach-Object { '{0,-42} {1}' -f $_, (Test-Path (Join-Path $dst $_)) }

# 3) 目标仓库状态（必须是干净的，否则先停下问用户）
git -C $dst status --short
git -C $dst branch --show-current

# 4) 用户的技术栈（决定 CI 里填什么命令）
Get-ChildItem $dst -File | Select-Object Name
```

确认三件事再继续：

1. 目标仓库是**新的或干净的**。有未提交改动就停下报告，不要 `stash` 别人的东西。
2. 上面第 2 条里凡是 `True` 的文件，**先给用户看**，让他决定「跳过 / 保留他的 / 用骨架覆盖」。
3. 技术栈是什么（Node/Vue/React/Python/Flutter/纯静态），这决定第 4 步填什么命令。

# 步骤

1. **报告现状**。把「目标仓库已有什么 / 缺什么」列成一张表给用户，等他确认再动。
2. **复制骨架**（`.gitignore` 要单独复制，`*` 通配不到隐藏文件）：
   ```powershell
   $src = 'D:\Develope\company-dev-standard\toolkit\03-代码脚手架\starter'
   Copy-Item "$src\*" $dst -Recurse -Force
   Copy-Item "$src\.gitignore" $dst -Force
   ```
3. **复制常用配置**：
   ```powershell
   $cfg = 'D:\Develope\company-dev-standard\toolkit\03-代码脚手架\常用配置'
   Copy-Item "$cfg\.editorconfig","$cfg\prettier.config.mjs","$cfg\.gitattributes","$cfg\.env.example" $dst -Force
   ```
4. **替换 3 个变量**（用真实值，不要留占位符）：
   ```powershell
   $proj  = '<项目名>'
   $owner = '<GitHub 组织或用户名>'
   $node  = '<Node 主版本，例如 24>'
   Get-ChildItem $dst -Recurse -File -Include *.md,*.yml,*.mjs -Force | ForEach-Object {
     $t = Get-Content $_.FullName -Encoding UTF8 -Raw
     $t = $t.Replace('__PROJECT__',$proj).Replace('__OWNER__',$owner).Replace('__NODE_VERSION__',$node)
     [System.IO.File]::WriteAllText($_.FullName,$t,(New-Object System.Text.UTF8Encoding($false)))
   }
   # 自查：应当没有任何输出
   Select-String -Path (Get-ChildItem $dst -Recurse -File -Force) -Pattern '__PROJECT__|__OWNER__|__NODE_VERSION__'
   ```
5. **填真命令**。把 `starter/AGENTS.md` 的「怎么跑」和 `ci.yml` 的 lint/build/test 换成用户项目真实命令，**并逐条在本地跑一遍**。跑不通的命令不许留在文件里。
6. **跑检查清单**。读 `检查清单.md`，逐条核对：能自动验的跑命令（`git ls-files`、`Test-Path`、`git check-attr`），验不了的标「需人工确认」。输出三列：已做 / 未做 / 需人工确认。
7. **提第一个 PR**。按 `starter/README.md` 第 3 步执行；**只在你被授权推送时才推**，否则把命令交给用户自己跑。
8. **收尾**。删掉过程中产生的临时文件；确认 `git status` 里只有骨架文件，没有 `.env`、没有日志。

# 失败怎么判断与回滚

| 现象 | 判断 | 怎么办 |
| --- | --- | --- |
| 复制后 `git status` 里没有 `.gitignore` | `Copy-Item $src\*` 通配不到隐藏文件 | 单独执行 `Copy-Item "$src\.gitignore" $dst -Force` |
| CI 一上来就红 | 填了跑不通的命令，或 `__NODE_VERSION__` 没替换 | 先让结构检查单独通过，再把构建测试命令逐个打开 |
| `npm ci` 报没有锁文件 | 项目还没提交 `package-lock.json` | 先 `npm install` 生成锁文件并提交；不要改成 `npm install` 混过去 |
| 替换变量后文件中文乱码 | 用 `Out-File` 默认编码写了 UTF-16 或 GBK | 用 `[System.IO.File]::WriteAllText(..., UTF8Encoding($false))` 重写 |
| 覆盖掉了用户原有文件 | 没做第 2 步的「已有什么」检查 | `git -C $dst checkout -- <文件>` 恢复；不确定就 `git -C $dst status` 看清单再逐个恢复 |
| 密钥检查把 `.env.example` 也拦了 | 判断规则写得太宽 | 规则里必须显式放行 `.env.example` / `secrets.example.*` |

回滚原则：**只回滚你自己新建/改动的文件**。任何涉及 `git reset --hard`、`git clean`、`push --force` 的操作一律不做，交回给用户决定。

# 完成后必须回报什么

1. 目标仓库路径、当前分支、复制了哪些文件（清单 + 总体积）。
2. 3 个变量替换的**真实值**，以及自查搜索的输出（应为空）。
3. 填进 CI 与 `AGENTS.md` 的真实命令，以及**每条命令在本地跑的结果**（成功/失败 + 关键输出）。没跑成的明确写「未验证 + 原因」。
4. `检查清单.md` 的核对结果：已做几项、未做几项（逐条列编号）、需人工确认几项。
5. 覆盖或跳过了用户哪些已有文件、为什么。
6. 提醒用户必须自己做的两件事：**把 CI job 名设成 required status check**、**开 `main` 分支保护**（这两件 AI 改不了仓库设置）。
