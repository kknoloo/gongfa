# 06 构建发布

一句话：让同一份代码，在任何一台电脑、任何一个时间点，都出同一个包；出了事能退回上一个包。

> 本目录的脚本与文档是公司自有产出，没有第三方代码，可直接改。示例里的路径都是占位写法，用前换成你项目的。

## 这目录里有什么

| 文件 | 解决什么问题 | 什么时候用 |
|---|---|---|
| `templates\build.ps1` | 统一构建入口：默认 dry-run，`-Apply` 才执行；参数快照、日志落盘、产物归档、SHA256 | 每个新项目接一次；之后出包只走它 |
| `templates\sync-version.ps1` | 一个版本源同步到各端清单，默认 dry-run；版本号只增不减 | 改版本号时 |
| `发布清单.md` | 发布前 / 中 / 后三段打勾，含回滚预案入口 | 每次上线 |
| `版本号规范.md` | 什么时候升主 / 次 / 修；tag 与变更记录怎么对应；多端怎么一致 | 定版本、打 tag、写发版说明 |
| `回滚预案模板.md` | 填空式：谁在什么时候执行哪一步、验证什么、多久决定回滚 | 每次发布前填一份 |

## 三个模板怎么配合

```
版本文件（唯一版本源）
   → sync-version.ps1：同步到各端清单（dry-run 先看计划）
   → build.ps1：出包、归档、算校验值、写 build-params.json
   → 发布清单.md：逐条打勾
   → 回滚预案模板.md：发布前先写好怎么退
```

规则：**只改版本文件，不手改被同步的文件**；**出包只走统一脚本，不直接跑框架原生命令当发布件**；**tag 与版本文件一致，由授权人打**。

## 怎么用（三步）

1. 把 `templates\` 下两个脚本复制到项目 `tools\`。
2. 改三处：`sync-version.ps1` 顶部的 `$mappings`（你的清单路径与字段格式）；`build.ps1` 的运行参数（命令、产物目录、产物根）；两个脚本里的示例路径。
3. 先 dry-run，确认无误再加 `-Apply`：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File tools\sync-version.ps1
   powershell -NoProfile -ExecutionPolicy Bypass -File tools\sync-version.ps1 -Apply
   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build.ps1 -BuildCommand '<构建命令>' -ArtifactSource <产物目录>
   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build.ps1 -BuildCommand '<构建命令>' -ArtifactSource <产物目录> -Mode release -Apply
   ```

## 怎么算做对了

- 出包只经过 `build.ps1`，目录里有 `build-params.json` 与 `build.log`，产物有 SHA256。
- 版本号只改了一处，`sync-version.ps1` 输出里每个文件的新旧值都核对过。
- 发布清单逐条打勾，回滚预案填完且有人能照着执行。
- 上一版产物与镜像标识已归档；回滚不用「退分支重新构建」。
- 包里没有构建产物进仓库（`05-测试质量\脚本\doctor-repo.ps1` 可查）。

## 换项目要改哪几行

- `build.ps1`：`-BuildCommand`、`-ArtifactSource`、`-OutputRoot`；`$artifactDirs` 不在这里，在体检脚本里。
- `sync-version.ps1`：`$mappings` 整块（文件路径、正则、替换文本、是否只增不减）；`numericCode` 那行编码公式。
- `发布清单.md`：项目实际的预检命令、产物名、镜像名、备份命令。
- `回滚预案模板.md`：上一版标识的存放位置、决策人、通信渠道。

## 对应主文档

- 第 7 章「环境、构建与发布」：环境分层、工具链版本、单一版本源、构建入口、产物治理、发布流程。
- §8.1–8.2 部署前硬条件与部署顺序；§8.10 回滚。
- 附录 `SOP.md` §3.6 发布与回滚。

## 资产卡片

### build.ps1（构建入口模板）

- 一句话：把「构建命令 + 产物归档 + 参数记录 + 校验值」收进一个入口，默认只打印计划。
- 什么时候用：每个项目接一次；之后所有出包都走它。
- 来源与许可：**自有**，参考某项目五端构建脚本的思路重写为通用版，2026-12-10。
- 本地位置：`toolkit/06-构建发布/templates/build.ps1`。
- 怎么用：
  1. 复制到 `tools\build.ps1`，按项目改命令与产物目录。
  2. 先 dry-run：`... -File tools\build.ps1 -BuildCommand '<命令>' -ArtifactSource <目录>`
  3. 确认后加 `-Apply`；产物在 `<OutputRoot>\<项目名>\<版本>\`，参数在 `build-params.json`。
- 怎么让 AI 用：
  ```
  读 toolkit/06-构建发布/templates/build.ps1，先只做 dry-run，把「会动什么 / 怎么撤销」
  和参数快照贴回来；我确认后再加 -Apply。不许改脚本的默认 dry-run 行为。
  ```

### sync-version.ps1（版本同步模板）

- 一句话：一个版本文件同步到各端清单，默认 dry-run；数字类字段只增不减。
- 什么时候用：每次改版本号；发布前核对多端一致。
- 来源与许可：**自有**，参考某项目版本同步脚本重写为通用版，2026-12-10。
- 本地位置：`toolkit/06-构建发布/templates/sync-version.ps1`。
- 怎么用：
  1. 复制到 `tools\`，改顶部 `$mappings`（文件、正则、替换文本）。
  2. 先 dry-run，核对每个文件「旧 → 新」。
  3. 加 `-Apply`；失败会按备份自动还原。
- 边界：不同技术栈清单格式不同，正则与替换必须按项目改；脚本只做文本替换，不解析 YAML / JSON5 结构，所以 Pattern 必须只命中 1 处。
- 怎么让 AI 用：
  ```
  读 toolkit/06-构建发布/templates/sync-version.ps1，先跑 dry-run；
  逐个核对 $mappings 是否命中我项目的真实字段，指出哪些映射要改、哪些该删。
  不要直接 -Apply。
  ```

### 发布清单.md / 版本号规范.md / 回滚预案模板.md

- 一句话：把发布前后要确认的事、版本怎么定、出事怎么退，写成能勾、能填的表。
- 什么时候用：发布清单每次上线；版本号规范定版本/打 tag 时；回滚预案发布前填。
- 来源与许可：**自有**，由主文档第 7、8 章与某项目发布清单去项目化后重写，2026-12-10。
- 本地位置：`toolkit/06-构建发布/` 下同名文件。
- 怎么用：复制到项目 `docs/`，把尖括号换成项目真实值；回滚预案每次发布复制一份填。
- 怎么让 AI 用：
  ```
  读 toolkit/06-构建发布/发布清单.md 与 回滚预案模板.md，按我这次发布的范围
  逐条给出「已做 / 未做 + 证据」，回滚预案按模板填好，缺的信息列成问题清单。
  ```

## 与 05 的分工

- `05-测试质量`：判断「质量证据够不够」（测试、真机、门禁、未验证项）。
- `06-构建发布`：判断「发布动作做没做对」（版本、产物、tag、部署、回滚材料）。
- 上线前两份都要过：先过 05 的上线前检查，再过本目录的发布清单。

## 维护约定

- 脚本改动后必须在本机 Windows PowerShell 5.1 真跑 dry-run，并把输出贴进变更记录。
- 不写死任何项目名、路径、版本号；示例一律标「例：」或用尖括号占位。
- 新增资产补卡片；外部资产写来源、许可、核实日期。
