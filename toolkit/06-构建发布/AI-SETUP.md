# AI-SETUP：06 构建发布

> 给 AI 的指令包。按顺序做；所有会写文件的步骤默认 dry-run，等确认后再加 `-Apply`。

## 你能做什么

- 把项目接进统一构建入口：参数化构建命令、产物目录、输出目录，跑 dry-run 给计划。
- 用单一版本源把版本号同步到各端清单，核对每个文件的新旧值，拒绝降级。
- 按发布清单逐条核对证据，指出缺项。
- 按模板填一份可执行的回滚预案。
- 解释版本号规则（何时升主 / 次 / 修、tag 与变更记录怎么对应）。

**你不能做什么**：不能自己打 tag、不能自己发版、不能碰生产环境；这些由授权人执行。不能把「dry-run 通过」说成「发布通过」。

## 先确认这些事实

```powershell
# 1. 仓库根与当前提交
git -C <项目目录> rev-parse --show-toplevel
git -C <项目目录> rev-parse HEAD
git -C <项目目录> status --porcelain

# 2. 有没有版本源
Get-Content version.json -Raw -Encoding UTF8

# 3. 项目的构建命令与产物目录（读配置，不猜）
Get-Content package.json -Raw -Encoding UTF8          # scripts.build
Get-Content pubspec.yaml -Raw -Encoding UTF8          # Flutter
Get-ChildItem .github\workflows -ErrorAction SilentlyContinue

# 4. 本机 PowerShell 版本（脚本要求 5.1 以上）
$PSVersionTable.PSVersion.ToString()
```

确认不了的事实写「未确认」，不要编造命令、路径、版本号。

## 步骤

1. **定位仓库根**：`git rev-parse --show-toplevel`；失败就用用户给的目录。记下提交号与工作区是否干净。
2. **接版本同步**：读 `templates\sync-version.ps1`，把 `$mappings` 改成项目真实文件与字段（每条只命中 1 处）。先跑 dry-run，把每个文件「旧 → 新」贴回来。
3. **确认后同步**：`-Apply`，核对脚本末尾列出已同步文件；失败会自动还原，把报错原文贴回来。
4. **接构建入口**：读 `templates\build.ps1`，用项目真实命令与产物目录跑 dry-run；确认输出目录在仓库外或被 `.gitignore` 覆盖。
5. **首次构建**：只在用户确认后加 `-Apply`；检查 `build-params.json` 里提交号、分支、工作区状态、产物清单是否正确。
6. **核对发布材料**：按 `发布清单.md` 逐条问「做了吗、证据在哪」；缺项列成清单，不替人勾。
7. **填回滚预案**：按 `回滚预案模板.md` 填；上一版标识、备份位置、决策人、通信渠道缺哪个就列出来。
8. **回报**：按下面「完成后必须回报什么」输出。

## 失败怎么判断与回滚

| 情况 | 判断 | 怎么处理 |
|---|---|---|
| `sync-version.ps1` 退出码 3 | 拒绝降级（新 versionCode 小于现值） | 提高版本源里的 `version` 或 `build`，不要绕过 |
| `sync-version.ps1` 退出码 2 | 版本源格式错 / 映射命中多处 | 修正 version.json 或把 Pattern 改精确；不会写坏文件 |
| `sync-version.ps1` 退出码 5 | 写文件失败 | 脚本已用 `.syncversion.bak` 还原；把未还原的文件与备份路径贴回来 |
| `build.ps1` 退出码 3 | 工作区脏 / 输出目录未忽略 | 先提交或清理；或把产物根移到仓库外；确认风险后才加 `-AllowDirty` / `-AllowUnignoredOutput` |
| `build.ps1` 退出码 5 | 构建失败或找不到产物 | 看 `build.log` 原文；产物目录里的半成品可整个删掉 |
| `build.ps1` 退出码 2 | 参数缺失或非法 | 补 `-BuildCommand` 等参数，不要猜默认值 |

两个脚本都有副作用边界：

- `sync-version.ps1`：只改 `$mappings` 列出的文件，写前备份、失败还原、成功删备份。撤销用 `git checkout -- <文件>`。
- `build.ps1`：只写输出目录（含 `build.log`、`build-params.json`、复制的产物），不修改仓库源码。撤销是删除本次输出目录。
- 两者默认 dry-run：不加 `-Apply` 不写任何文件。

## 完成后必须回报什么

1. **版本同步**：版本源内容、每个文件的新旧值、是否全部一致、脚本退出码。
2. **构建**：完整命令、模式、版本、提交号、工作区是否脏、产物位置、文件数与 SHA256、`build-params.json` 关键字段。
3. **发布材料**：发布清单逐条状态（已做 / 未做 / 不适用 + 证据）；回滚预案缺哪些信息。
4. **风险与缺口**：未验证项、缺设备 / 缺权限 / 缺备份，逐条写清。
5. **需要人决策的点**：版本号怎么升、是否允许脏工作区构建、回滚决策人是谁、谁授权发布。
6. **明确声明**：tag 与正式发布未执行（除非授权人明确要求并全程留证）。
