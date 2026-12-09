// =============================================================================
// prettier.config.mjs —— 统一格式化配置（Prettier）
// 复制到仓库根目录，文件名保持 prettier.config.mjs（它比 .prettierrc 好在能写注释）。
//
// 改哪里：
//   1. printWidth：一行最多多少字符。团队习惯 100；超过 120 会看不清 diff。
//   2. semi / singleQuote：分号与单双引号。定了就全员一致，别一半一半。
//   3. 用不到的项删掉，别留「看着专业」的空配置。
//
// 配套要做两件事：
//   - package.json 里加脚本："format": "prettier --write ." 和
//     "format:check": "prettier --check ."（CI 里跑 check，本机跑 write）
//   - 根目录加 .prettierignore，把 dist/、build/、node_modules/、*.min.js 挡掉，
//     否则格式化器会去改构建产物。
//
// 如果团队决定只用 ESLint 自带的格式规则（不装 Prettier），删掉本文件即可，
// 但要在 AGENTS.md 里写清「格式化只靠 ESLint」，不要两套同时生效。
// =============================================================================

/** @type {import("prettier").Config} */
export default {
  // 一行最多 100 字符
  printWidth: 100,
  // 缩进 2 空格（与 .editorconfig 保持一致）
  tabWidth: 2,
  useTabs: false,
  // 语句结尾加分号
  semi: true,
  // 字符串用单引号（JS/TS）；JSON 里永远是双引号，Prettier 自动处理
  singleQuote: true,
  // 对象/数组最后一项后也加逗号，加行时 diff 只多一行
  trailingComma: 'all',
  // 箭头函数只有一个参数也带括号
  arrowParens: 'always',
  // 换行符统一 lf（Windows 上用 git 的 core.autocrlf 处理，不要在这里写 crlf）
  endOfLine: 'lf',
  // Vue 单文件组件里 <script> / <style> 不额外缩进
  vueIndentScriptAndStyle: false,
};
