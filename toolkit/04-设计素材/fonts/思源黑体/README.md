# 思源黑体（Noto Sans SC）—— 默认中文字体

### 名称
思源黑体 / Noto Sans SC（可变字体版）

- **一句话**：中文界面的默认字体。免费商用、字重齐全、不缺字。
- **什么时候用**：做网页、后台、PPT、海报需要显示中文时；不确定用哪个字体时的默认选择。
- **来源与许可**：
  - 上游：`google/fonts` 仓库 `ofl/notosanssc`；同一字体家族由 Adobe 以 **Source Han Sans** 名义发布，Google 以 **Noto Sans SC** 名义发布，两者是同一个字体。
  - 许可：**SIL Open Font License 1.1（OFL）**，可免费商用、可嵌入、可修改；许可原文就在本目录 `OFL.txt`。
  - 核实日期：2026-12-10。
- **本地位置**：`toolkit/04-设计素材/fonts/思源黑体/`
- **怎么用**：见下面三步。
- **怎么让 AI 用**：见文末。

## 文件

| 文件 | 大小 | 说明 |
|---|---|---|
| `NotoSansSC-VF.ttf` | 16.9 MB | 可变字体，一个文件覆盖全部字重（100–900） |
| `OFL.txt` | 4.3 KB | 许可证原文，**分发时必须一起带上** |

为什么只放一个可变字体：拆成 Regular + Bold 两份要 30 多 MB，可变字体一个文件全包，省一半。

## 怎么用

1. **Windows 安装**：双击 `NotoSansSC-VF.ttf` → 左上角「安装」→ 重启正在用的设计软件。
2. **网页**：
   ```css
   @font-face {
     font-family: 'Noto Sans SC';
     src: url('./fonts/NotoSansSC-VF.ttf') format('truetype-variations');
     font-weight: 100 900;   /* 可变字体必须写范围 */
   }
   body { font-family: 'Noto Sans SC', system-ui, sans-serif; }
   ```
3. **设计软件**（Figma / PS / AI）：装到系统后重启软件，字体列表里找 `Noto Sans SC`，字重从 100 到 900 都能选。

## OFL 的三条硬约束（别踩）

1. **可以**免费商用、嵌入产品、修改字型。
2. **必须**随分发附带 `OFL.txt`，且不能改名后继续使用 "Source" 这个保留字体名。
3. **不能**把字体本身单独售卖（卖产品可以，卖字体不行）。

## 怎么让 AI 用

把这段贴给 AI：

```
本项目的中文字体统一用 Noto Sans SC（思源黑体），文件在 toolkit/04-设计素材/fonts/思源黑体/NotoSansSC-VF.ttf，
许可证 OFL 1.1（同目录 OFL.txt，分发时必须一起带上）。
写 CSS 时用可变字体写法：font-weight 声明为 100 900 范围。
不要用系统默认中文字体，也不要引入任何需要付费的字体。
如果需要字重，直接在 100–900 之间选，不需要额外文件。
```
