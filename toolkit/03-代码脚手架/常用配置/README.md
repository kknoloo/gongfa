# 常用配置（可直接拷的配置样例）

> 这 4 份是「每个新项目都要有、但每次都要重新想一遍」的配置。**复制到新仓库根目录就能用**，每份顶部都写了「改哪里」。
> 它们不解决业务问题，只解决「同一份代码在两个人机器上产生不同 diff」这类纯浪费时间的麻烦。

## 四份文件各干什么

| 文件 | 解决什么问题 | 复制到 | 谁需要看 |
| --- | --- | --- | --- |
| `.editorconfig` | 缩进、编码、换行不一致 → 每次 PR 混进整文件改动 | 仓库根目录 | 所有用编辑器的人 |
| `prettier.config.mjs` | 代码风格靠人记 → 评审吵格式不吵逻辑 | 仓库根目录 | 写前端/TS 的人 |
| `.gitattributes` | 换行符被自动转换 → 脚本跑不起来、图片损坏 | 仓库根目录 | 所有人（尤其跨 Windows/macOS） |
| `.env.example` | 环境变量靠口头传 → 新人第一天就跑不起来 | 仓库根目录 | 所有人 |

## 顺序（别搞反）

1. 先复制 **`.gitattributes`**：它管的是 git 怎么存文件，必须在第一次提交前就位，否则历史里已经混了两种换行，之后再改要重写历史。
2. 再复制 **`.editorconfig`**：让编辑器从下一行代码起就对齐。
3. 然后复制 **`prettier.config.mjs`**，同时做三件事：根目录加 `.prettierignore`、`package.json` 加 `format` / `format:check` 两个脚本、CI 里跑 `format:check`。
4. 最后复制 **`.env.example`**：删掉用不到的段、加上你项目的变量，并在 `README.md` 写一句「首次运行：复制 `.env.example` 为 `.env`，填 `DATABASE_URL` 与 `AUTH_ACCESS_KEY`」。

## 复制后自查

```powershell
# 在仓库根目录执行
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# 1) 四份文件都在
'.editorconfig','prettier.config.mjs','.gitattributes','.env.example' |
  ForEach-Object { '{0}: {1}' -f $_, (Test-Path $_) }

# 2) 没有任何真实密钥被提交（应只看到 .env.example 一行）
git ls-files | Select-String -Pattern '(^|/)\.env'

# 3) 换行符规则生效（应看到 text=auto 等规则来自你这份文件）
git check-attr text eol -- src/index.js

# 4) 格式化能跑通（装了 Prettier 才有这一步）
npx prettier --check .
```

## 这些配置不包含什么

- **不含 ESLint / Lint 规则**：那套完全取决于技术栈（Vue、React、Node、Flutter 各不一样），硬塞一份通用的只会互相打架。技术栈定了照官方推荐配置加，并把 lint 设成 CI 硬门禁。
- **不含 CI 完整流程**：CI 在 `../starter/.github/workflows/ci.yml`。
- **不含 Docker / 部署配置**：见别类（构建发布）。

## 一个常见的坑

`.env.example` 里**不要写示例密钥**，哪怕是假值。原因有两个：扫描工具会误报，后来的人会直接复制去用。空字符串 + 「去哪里拿」的注释最安全。

## 换项目要改哪几行

- `.editorconfig`：`indent_size`（Java/Kotlin/Python 改 4）。
- `prettier.config.mjs`：`printWidth`、`semi`、`singleQuote` 三项即可，其余默认。
- `.gitattributes`：删掉不用的技术栈段；新二进制格式加到二进制清单。
- `.env.example`：删整段、加变量，命名用 `类型_用途` 前缀。
