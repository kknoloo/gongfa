# AI-SETUP · 04 设计素材

> 给 AI 的指令包。人看 `README.md`，AI 按这份执行。
> 所有命令都是 **Windows PowerShell 5.1** 能直接跑的；没有 `pwsh` 也能用。

# 你能做什么

- 从 `icons/`、`fonts/`、`samples/` 里挑素材，复制到用户的项目里，并补一行来源与许可。
- 按 `设计规范.md` 把用户项目的视觉口径对齐（字号阶梯、间距、圆角、图标尺寸、状态覆盖、无障碍底线）。
- 读完 `清单.md`，告诉用户「还缺什么、官方从哪拿、许可是什么」，但**不替用户下载付费素材**。
- 检查用户的界面稿是否满足 `设计规范.md` 里的 7 条硬底线，逐条给通过/不通过 + 证据。

# 先确认这些事实

先跑这几条，拿到真实状态再动手。**不要凭记忆假设路径存在。**

```powershell
# 0) 让中文正常输出，不然下面的路径会乱码
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

# 1) 本类素材在哪、有多少（应看到 55 个文件、约 101 KB）
$T = 'D:\Develope\company-dev-standard\toolkit\04-设计素材'
Get-ChildItem $T -Recurse -File | Measure-Object Length -Sum

# 2) 图标分了几组、每组几个（应为 导航 4 / 业务 14 / 业务-线描 6 / 业务-立体 7 / 插画 2）
Get-ChildItem "$T\icons" -Directory | ForEach-Object {
  '{0} = {1}' -f $_.Name, (Get-ChildItem $_.FullName -File -Filter *.svg).Count
}

# 3) 3 个样板是否齐全（应各看到 1 个 .html 或 1 个 preview.html）
Get-ChildItem "$T\samples" -Recurse -File -Filter *.html | Select-Object FullName

# 4) 用户的项目在哪（先问清楚，别猜）
Get-ChildItem 'D:\Develope' -Directory | Select-Object Name
```

确认三件事再继续：

1. `$T` 存在且文件数对得上；对不上就先报告「素材不全」，不要往下走。
2. 用户要做的端（网页 / 安卓 / iOS / 桌面）——这决定用 SVG 还是用 `fonts/` 里的图标字体。
3. 用户是「新建界面」还是「改已有界面」——新建照 `设计规范.md` 全量套，改已有的只做差异，不长篇重写。

# 步骤

1. **读规范**。读 `设计规范.md`，把 7 条硬底线和数值表记下来；读 `清单.md` 的卡片，别读外部链接内容。
2. **选素材**。按用途进 `icons/导航`、`icons/业务`、`icons/业务-线描`、`icons/业务-立体`、`icons/插画`。一次只拿这个界面真正用到的，不要整目录复制。
3. **复制并留痕**。复制时保留原文件名；在用户项目里建一份 `素材许可.md`，每拿一个写一行：`文件名 | 来源 toolkit/04-设计素材/icons/业务/house.svg | 许可 ISC（Lucide）| 日期`。
4. **改色**。把 SVG 里写死的 `stroke="#123B70"` 改成 `stroke="currentColor"`，颜色交给 CSS/主题变量。**不要**逐改一遍才发现还能用 currentColor。
5. **对齐数值**。字号、间距、圆角只用 `设计规范.md` 表里的档位（4/8/12/16/20/24/32、圆角 12/6、命中区 48），不要自创第 5 个数值。
6. **补状态**。每个列表/表单至少给出：默认、加载、空、错误、无权限（有业务状态再加待公布/失效）。缺哪个就明确说「缺，需补」。
7. **自查无障碍**。正文对比度 ≥ 4.5:1、命中区 ≥ 48×48、系统字号放大到 200% 不截断、焦点看得见、减少动态时不做位移动画、状态不只靠颜色区分。
8. **看样板对照**。用浏览器打开 `samples/01-视觉主题与字号/ui-theme.html`、`samples/02-组件与状态/ui-components.html`、`samples/03-图标尺寸阶梯/preview.html`，目视比对字号阶梯、组件状态和图标在 96/44/24 三个尺寸下的清晰度。

# 失败怎么判断与回滚

| 现象 | 判断 | 怎么办 |
| --- | --- | --- |
| 图标在深色底上看不见 | SVG 里颜色写死为深色 `#123B70` | 改成 `currentColor`，由 CSS 控色；回滚就是 `git checkout` 那个 svg |
| 图标放大到 96px 后边缘发虚 | 拿的是位图 PNG 冒充 SVG，或 viewBox 被改坏 | 回到 `icons/` 取原始 SVG 覆盖；不要自己重画 |
| `samples/` 的 HTML 打开后是白屏 | 依赖的 CSS/JS 没跟着复制 | 按 `samples/README.md` 的文件清单补齐；2 号样板的图标 404 属正常（品牌素材未收） |
| 复制后项目体积暴涨 | 整目录复制了 `samples/` 或重复拿了同名图标 | 只保留用到的文件；用 `Get-ChildItem -Recurse | Measure-Object Length -Sum` 核对 |
| 字体装不上 / 图标字体显示方块 | 字体族名写错，或字体没在 `@font-face` 里声明 | 按 `fonts/清单.md` 里的族名与用法重写声明；回滚是删掉 `@font-face` 段 |
| 找不到某素材 | 本类确实没这一项 | 在 `清单.md` 的「未收但推荐」里给用户官方链接，**不要**自己上网抓一份塞进来 |

回滚原则：**只改用户项目里你自己新建的文件与 SVG 颜色行**；动用户原有文件前先 `git status` 确认干净，出错就 `git checkout -- <文件>`。

# 完成后必须回报什么

1. 拿了哪些文件（文件名 + 来源子目录 + 许可状态），一共多少个、共多少 KB。
2. 有没有「未标明——需核实」的素材被用进了对外产品，是哪几个。
3. 界面按 `设计规范.md` 的 7 条硬底线逐条结论：通过 / 不通过 + 证据（对比度数值、命中区尺寸、字号放大截图路径）。
4. 缺的状态与缺的素材清单（这次没做、下一步要补的）。
5. 你实际改了用户项目的哪些文件（路径列表），以及怎么回滚。
