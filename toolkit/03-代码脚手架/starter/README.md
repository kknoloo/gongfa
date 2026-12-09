# 项目骨架（starter）

> **这是什么**：一个「复制过去、逐个替换占位、就能提第一个 PR」的最小项目骨架。纯文本，不含任何依赖、不含 `node_modules`。
> **这不是什么**：不是能跑起来的应用。它只解决「仓库刚建好，规矩没落地」这一段——目录、忽略规则、CI、PR 模板、AI 约定、ADR 模板。
> **想立刻看到界面**：别等骨架，双击 `../hello/index.html`——10 行以内的网页，不装任何东西就能看见、能点。想要能跑的应用骨架，用 `../常用配置/` + 本目录，或等后续 starter 升级。

## 三步用起来

1. **复制**：把 `starter/` 里的**全部内容**（含 `.github/`、`docs/`、以 `.` 开头的文件）复制到新仓库根目录。
   ```powershell
   # 在 PowerShell 里执行；把 <新仓库路径> 换成你的真实路径
   $src = 'D:\Develope\company-dev-standard\toolkit\03-代码脚手架\starter'
   $dst = '<新仓库路径>'
   Copy-Item "$src\*" $dst -Recurse -Force
   # 隐藏文件（.gitignore）要用下面这条单独补，* 通配不到它
   Copy-Item "$src\.gitignore" $dst -Force
   ```
2. **逐个替换占位，不要全文替换**：只改下表「必须替换的位置」，一处一处改。

   | 占位 | 换成什么 | 必须替换的位置 | 不要替换的位置 |
   | --- | --- | --- | --- |
   | `__PROJECT__` | 你的项目名（中文或英文都行） | `AGENTS.md` 第 1 行标题、第 8 行仓库地址 | `README.md` 里这张说明表 |
   | `__OWNER__` | GitHub 组织名或用户名 | `AGENTS.md` 第 8 行 `__OWNER__/__PROJECT__` | 同上 |
   | `__NODE_VERSION__` | Node 主版本号，例如 `24`（不用 Node 就删掉 CI 里那一段） | `.github/workflows/ci.yml` 的 `node-version:` 一行 | `ci.yml` 顶部以 `#` 开头的 TODO 说明 |

   改完用下面这条**只检查、不修改**的命令，列出还有哪些占位没换（有输出就按「文件:行号」一处一处改，没有输出就是换干净了）：

   ```powershell
   # 跳过 README.md（说明表与这条命令本身要保留占位）和 .yml 里以 # 开头的说明行
   Get-ChildItem $dst -Recurse -File |
     Where-Object { $_.FullName -notmatch '\\\.git\\|\\node_modules\\' } |
     Select-String -Pattern '__[P]ROJECT__|__[O]WNER__|__[N]ODE_VERSION__' |
     Where-Object { $_.Filename -ne 'README.md' -and -not ($_.Path -like '*.yml' -and $_.Line -match '^\s*#') }
   ```

   为什么不能全文替换：说明表和这条自查命令**必须原样保留占位**，否则下一个人看不到「该换成什么」，命令也会失效。为什么命令不能跟占位同名：如果它直接用 `__PROJECT__` 做搜索词，一次全文替换会把它改成「搜索你的项目名」，之后满仓库的项目名都被当成残留；写成 `__[P]ROJECT__`（中间加方括号）就不会被替换改坏，它仍然能匹配 `__PROJECT__`。
3. **提第一个 PR**：
   ```powershell
   cd $dst
   git init -b main   # 只建本地仓库；远程要下面一条命令
   git add .
   git commit -m "chore: 初始化项目骨架"
   # 有建仓权限、且 gh 已登录：一条命令建私有仓库并推上去
   # 把 <组织名>/<项目名> 换成真实值
   gh repo create <组织名>/<项目名> --private --source=. --push
   # 没有建仓权限：先在代码平台网页上建空私有仓库，再回来接上远程
   # git remote add origin <仓库地址>
   # git push -u origin main
   git switch -c chore/first-commit
   # 随便改一行 README，然后：
   git commit -am "docs: 确认骨架可用"
   git push -u origin HEAD
   gh pr create --fill
   ```
   打开 PR 页面，**CI 绿、PR 模板自动出现**，就算做对了。

   > 骨架里**没有**能跑的应用（没有 `package.json`，所以 `npm run dev` 会失败，这是正常的）。想先看到「界面」长什么样，双击同级的 `../hello/index.html`。

## 里面有什么

| 文件 | 作用 | 什么时候要动 |
| --- | --- | --- |
| `README.md` | 项目门面：这是什么、怎么跑、怎么提 PR | 每次功能上线更新「现在能做什么」 |
| `AGENTS.md` | 给 AI 的项目约定（能改什么、不能改什么、怎么验证、怎么汇报） | 换技术栈或分工时 |
| `.gitignore` | 挡住密钥、构建产物、编辑器垃圾，每条都写了「为什么挡」 | 加新工具链时追加，不要删通用段 |
| `.github/workflows/ci.yml` | CI 占位：先做结构检查，有 `package.json` 才跑依赖/构建/测试 | 技术栈定了就填命令，然后去 Settings → Branches 设成 required check |
| `.github/pull_request_template.md` | PR 模板：做什么/为什么/验证/风险/回滚 | 团队评审习惯变了再改 |
| `docs/decisions/ADR-0000-template.md` | 架构决策记录模板：为什么这样选、排除过什么 | 每个不可逆的技术选择复制一份写 |

## 怎么算做对了

- [ ] 占位全部按「必须替换的位置」换完，自查命令没有输出。
- [ ] `git status` 里**没有** `.env`、`node_modules`、构建产物。
- [ ] PR 页面自动出现模板内容。
- [ ] CI 在 PR 上跑起来了（哪怕只有一个结构检查），并且是绿的。
- [ ] 把 CI 的 job 名设成了 required status check（否则红了也能合）。
- [ ] `AGENTS.md` 里的验证命令是真的能跑的命令，不是抄来的。

## 骨架之后马上要做的事

骨架只是开工前的 20 分钟。真正开工前还要过一遍 `../检查清单.md`（15 件事，含分支保护、CODEOWNERS、密钥边界、第一条 Issue）。

## 换项目要改哪几行

- 只改上面表格里「必须替换的位置」，再加 `ci.yml` 里 `package.json` 那一段命令。
- **不要改**：`README.md` 里那张说明表与自查命令（占位要留着）；`.gitignore` 的「密钥」与「构建产物」两段（那是底线）；PR 模板的「怎么验证」与「回滚方式」（那是评审能生效的前提）。
