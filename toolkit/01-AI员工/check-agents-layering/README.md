# check-agents-layering（规则分层检查器）

> 公司标准是唯一真源，项目规则和本机全局配置只能“引用 + 特化”。本工具只读检查这四层配置的**形式**，不能替代人做语义裁决。

## 1. 解决什么问题

运行时不会自动检测两份规则是否冲突；Codex、Orca 等工具通常只是按顺序拼接上下文。因此下面四类事故需要机械检查兜住：

| 编号 | 检查项 | 级别 | 典型事故 |
|---|---|---|---|
| A | 窄侧（项目）段落与宽侧（公司）段落重复 | 错误 | 公司改了门禁，项目副本还是旧说法，AI 按后读到的旧说法执行 |
| B | 窄侧规则性措辞缺少理由 | 警告 | 只写“本项目必须……”，后来没人知道为什么特殊 |
| C | 个人层出现项目专属内容 | 错误 | 个人全局配置写了项目目录、端口、接口，换项目后仍在生效 |
| D | 公司真源出现项目/本机专属内容 | 错误 | 主文档写死某个项目名或某人本机路径，变成只对一台机器成立 |
| E | 逃生标记 | 提示/警告 | 用标记临时放行；缺理由则视为滥用，标记不生效 |

A–D 是四类形式检查，E 是配套的留痕机制：放行必须带理由，且会作为 info 暴露给审阅者。

分层是作用范围，不是等级：底线（公司）> 通用（公司）> 项目特例（项目 AGENTS.md）> 个人偏好（本机全局）。读入顺序是先宽后窄，但后读不等于覆盖；发现相反规定应停下问人。

## 2. 文件

```text
check-agents-layering/
├─ check-agents-layering.ps1   主检查脚本（Windows PowerShell 5.1）
├─ selftest.ps1                自测脚本，14 个用例，断言退出码和命中标记
├─ README.md                   本文件
├─ REAL-RUN.md                 前后两版真实运行对比
└─ fixtures/
   ├─ wide.md                  示例公司真源
   ├─ narrow-bad.md            应报 A + B 的项目规则
   ├─ narrow-good.md           应通过的项目规则
   ├─ narrow-warn.md           只有 B 警告的项目规则
   ├─ narrow-conditional.md    B 条件句降为 info
   ├─ narrow-escape.md         合法逃生标记
   ├─ narrow-escape-abuse.md   缺少理由的逃生标记
   ├─ personal-bad.md          应报 C 的个人配置
   ├─ personal-good.md         应通过的个人配置
   ├─ personal-machine-good.md 本机/工作区标题下路径放行
   ├─ personal-machine-bad.md  本机标题下仍报 app/
   ├─ broad-bad.md             应报 D 的公司真源
   ├─ broad-example.md         项目名在例子上下文放行
   ├─ broad-example-context.md 例子标记在上一行也放行
   └─ broad-example-private.md 例子上下文仍报私有路径
```

脚本只对传入路径执行 `Get-Content` / `Get-ChildItem` 读取，不写回被检查的文件。

## 3. 用法

在 Windows PowerShell 5.1（`powershell.exe`）中运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File `
  "D:\Develope\company-dev-standard\toolkit\01-AI员工\check-agents-layering\check-agents-layering.ps1" `
  -Broad "D:\Develope\company-dev-standard\主文档.md" `
  -Narrow "D:\Develope\春考生\AGENTS.md" `
  -Personal "C:\Users\BY\.dsh\AGENTS.md" `
  -FailOn error
```

### 参数

| 参数 | 必填 | 说明 |
|---|---|---|
| `-Broad <path>` | 是 | 公司真源。可以是单个文件，也可以是目录；目录会递归读取 `.md`、`.mdc`、`.markdown`、`.txt`。 |
| `-Narrow <path>` | 是 | 项目规则。通常是项目根 `AGENTS.md`；也可以是只放项目规则的目录。 |
| `-Personal <path>` | 否 | 本机全局配置，例如 `C:\Users\BY\.dsh\AGENTS.md`。不传则跳过 C；支持文件或目录。 |
| `-FailOn warn\|error` | 否 | 默认 `error`。`error`：有错误才失败；`warn`：有警告也失败。 |

> 实跑时 `-Broad` 建议直接指向 `主文档.md`。如果把整个公司仓库根目录当宽侧，工具会把本目录的 README、fixtures、报告也当作标准文件扫描，可能产生与检查器自身有关的噪声。需要扫目录时，指向只放标准正文的目录。

## 4. 检查规则

### A. 重复正文（错误）

- 把宽侧和窄侧的 Markdown 段落切开；连续列表块按每个列表项拆成独立段落。
- 归一化：Unicode NFKC（统一全半角）→ 转小写 → 去所有空白 → 去 Unicode 标点。
- 对归一化文本取 SHA-256；窄侧任一段命中宽侧任一段，即报错。
- 报告窄侧首行、文件行号，并给出命中的宽侧文件、行号和原文。
- 建议改成一句指向公司真源的指针；确需特化时写清“公司标准要求 X；本项目因为 Y，改成 Z”。
- 代码围栏（``` / ~~~）内的示例不作为正文段落参与比对。

### B. 特例格式（警告 / 降噪提示）

- 只对**祈使式强制**要求理由：规则词（`必须`、`禁止`、`一律`、`不允许`、`不得`、`严禁`、`只能`、`应当`、`务必`）是句子的主要谓语，或直接出现在句首/主句开头。
- 同一段必须出现理由词：`因为`、`原因`、`考虑到`、`由于`、`理由`；或完整写成“公司标准要求 X；本项目因为 Y，改成 Z”。
- 缺理由的祈使式强制 → 警告 `B-REASON`。
- 条件句（含 `如果`/`若`/`当…时`/`一旦`）→ 提示 `B-CONDITIONAL`，不计警告。
- 规则词修饰“的”后名词（如“必须由本人处理的事项”“必须立即动作的接口变更”）→ 提示 `B-NONIMPERATIVE`，不计警告。
- 已经在 A 中判为重复的段落不再报 B，避免同一段双重计数。

### C. 个人越界（错误）

个人配置文件出现以下任一内容即报错：

- 从窄侧推断出的项目名（H1 标题或项目路径）；
- 具体的 `D:\Develope\<项目>` 路径（不含 `<项目名>` 这类占位符）；
- `app/`、`server/`、`admin/` 目录写法；
- 具体端口（`localhost:8080`、`端口 8080`、`8080 端口` 等）；
- 具体账号写法（`账号：demo_user`、`user: by` 等）；
- 接口路径（`/api/...`、`/v1/...`、`/auth/...` 等）。

例外：在 `本机`、`本地`、`环境`、`工作区` 这类标题之下（含其子标题），盘符、目录结构、工具路径和项目名按本机环境事实放行，输出 `C-MACHINE-ALLOW` 提示；但 `app/`、`server/`、`admin/`、具体端口、账号、接口路径仍然报错。标题层级结束后恢复普通规则。

### D. 真源污染（错误）

宽侧（公司真源）出现以下内容即报错：

- 从窄侧推断出的具体项目名（例如项目标题里的名称）；
- 本机私有路径（`C:\Users\<name>`、`D:\Develope\<project>` 等；占位符不算）。

例外：项目名所在行，或该行最近的上一非空行，含 `例：` / `例:` / `案例` / `快照` / `详见 附录` 之一时，判为明确标注的例子，输出 `D-EXAMPLE` 提示，不计错误。本机私有路径不适用此例外，仍报错。

### E. 逃生标记（提示 / 滥用警告）

允许作者在行内写：

```html
<!-- layering: allow=example; reason=这是明确标注的案例 -->
<!-- layering: allow=machine; reason=这是本机环境事实 -->
```

- 合法标记让该行免检；若标记位于一个 Markdown 段落/列表项内，该段落免检。输出 `E-ALLOW` 提示，便于审阅时发现滥用。
- 标记必须配一句理由：写在 `reason=` 后，或在同一行写 `因为/原因/考虑到/由于/理由`。缺少理由时输出 `E-ABUSE` 警告，**标记不生效**，该行照常检查。
- 标记只应作为已裁决特例的留痕，不能当作日常绕过检查的手段。

## 5. 输出与退出码

输出依次包含：

1. 宽侧、窄侧、个人层的文件数和参与比对的段数；
2. 推断到的项目名；
3. 按 A/B/C/D/E 分组的错误/警告详细清单（类别、级别、位置、首行、命中宽侧原文、建议）；
4. “放行/降噪提示”清单（`C-MACHINE-ALLOW`、`D-EXAMPLE`、`B-CONDITIONAL`、`B-NONIMPERATIVE`、`E-ALLOW`），不计错误/警告；
5. 每类计数、提示数、合计；
6. 结论和退出码。

| 退出码 | 含义 |
|---|---|
| `0` | 通过。`-FailOn error` 时允许存在警告；`-FailOn warn` 时无警告才通过；只有 info 提示始终通过。 |
| `1` | 不通过。存在错误；或 `-FailOn warn` 且存在警告（含 `E-ABUSE`）。 |
| `2` | 输入无效，例如路径不存在、目录里没有可检查的文本文件。 |

## 6. 在项目里挂进 CI（一条命令）

CI 能访问公司标准仓库时，在 Windows runner 上用下面这一条即可阻断错误：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:COMPANY_STANDARD\toolkit\01-AI员工\check-agents-layering\check-agents-layering.ps1" -Broad "$env:COMPANY_STANDARD\主文档.md" -Narrow ".\AGENTS.md" -FailOn error
```

- `COMPANY_STANDARD` 指向公司标准仓库根目录；CI 里需要先把它检出或挂载到该路径。
- CI 不传 `-Personal`，因为个人配置因机器而异，不应进入共享门禁。
- 想连警告一起卡住，把 `-FailOn error` 改成 `-FailOn warn`。

## 7. 自测

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File `
  "D:\Develope\company-dev-standard\toolkit\01-AI员工\check-agents-layering\selftest.ps1"
```

`selftest.ps1` 会启动子进程运行主脚本，保留原有 6 个用例外，新增 8 个允许/报错用例，断言：

- 坏窄文件同时命中 `A-DUP`、`B-REASON`，退出码 `1`；
- 好窄文件无错误，退出码 `0`；
- 只有 B 警告时，`-FailOn error` 退出 `0`，`-FailOn warn` 退出 `1`；
- 个人越界命中 `C-PERSONAL`，退出码 `1`；
- 真源污染命中 `D-SOURCE`，退出码 `1`；
- 项目名处于同行或上一行例子上下文时命中 `D-EXAMPLE`，退出码 `0`；
- 例子上下文中的本机私有路径仍命中 `D-SOURCE`，退出码 `1`；
- 本机/工作区标题下的路径命中 `C-MACHINE-ALLOW` 且退出码 `0`，同一标题下的 `app/` 仍命中 `C-PERSONAL`、退出码 `1`；
- 条件句命中 `B-CONDITIONAL` 且不计警告；
- 带理由的逃生标记命中 `E-ALLOW` 且免检；无理由标记命中 `E-ABUSE`、标记不生效并保留原警告。

## 8. 已知局限

1. **只查形式，不查语义。** 两段话字面不同但实际相反（例如“必须两人评审”对“允许一人自审”），本工具抓不到。发现相反规定仍要停下问人，裁决只写进公司标准或项目约定其中一处。
2. **重复判定要求归一化后完全一致。** 改写、调序、同义替换、只抄半段都抓不到；A 只能挡住“整段搬正文”这一类高代价事故。
3. **B 是关键词启发式。** 规则措辞和理由词表有限；“祈使式”和“条件句”靠句式规则判断，复杂从句、反问、引用条款仍可能误判，需要人看原文。
4. **C/D 的项目名靠推断。** 主要来自窄侧 H1 和项目路径；项目名没有出现在标题/路径里，或用了缩写、别名时，可能漏报。端口、账号、接口路径也是模式匹配，不是完整语法分析。
5. **格式范围有限。** 只读取 UTF-8 的 `.md`、`.mdc`、`.markdown`、`.txt`；代码围栏内不检查；非 Markdown 规则文件不解析。
6. **不能证明“没有冲突”。** 通过只表示已覆盖的四类形式问题未命中，不表示两份配置语义一致。
7. **C 的“本机/工作区”标题例外按标题层级判断。** 只在 `本机/本地/环境/工作区` 标题及其子标题内放行路径；标题命名不匹配、路径写在普通标题下，仍可能误报。
8. **D 的“例子/案例”例外只认同行或最近上一非空行。** 如果例子标记隔了多行、放在更远的章节标题里，可能仍报错；本机私有路径始终不放行。
9. **逃生标记的理由是启发式校验。** `reason=` 或同行理由词满足条件即可，无法判断理由是否真实充分；审阅时仍要看 `E-ALLOW` 提示是否被滥用。

## 9. 只读边界

- 主脚本只读 `-Broad`、`-Narrow`、`-Personal` 指向的文件/目录。
- 自测只读 fixtures，并运行主脚本；不修改 fixtures，也不修改项目或公司标准。
- 检查结果通过标准输出返回，不生成缓存、不改配置。
