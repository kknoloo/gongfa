---
name: bingdou-packaging
description: "PyInstaller 打包冰豆计时器（及同类 pywebview/Python 桌面程序）前的检查清单与打包后自检，避免漏资源、漏图标、数据路径和项目目录出错。"
---

# BingDou Packaging

打包「冰豆计时器」及同类 Python 桌面程序（pywebview + PyInstaller）前按此清单过一遍，全绿再打包。

## 打包前检查
- 项目目录：先查桌面快捷方式/启动器真实 target，确认改的是 `D:\Develope\冰豆计时器`（pywebview 版），不是旧/实验副本。
- 资源：`index.html` 引用的所有资源（logo、icon、字体）都写进 `--add-data`。
- 图标：用 `logo.png` 生成 `icon.ico`，打包传 `--icon icon.ico`。
- 数据路径：运行时数据写 exe 同级 `数据\` 目录（`sys.executable` 同级），不是源码目录。
- 隐藏导入：确认 `pywebview` 等依赖的隐藏导入已收集。

## 打包后自检
- 双击 `release\BingDouTimer.exe` 能开窗口，首页 logo 正常。
- exe 与快捷方式图标都是 logo。
- 开台/结账/统计正常，数据写进 exe 同级 `数据\` 目录。

## 已踩过的坑（来自教训库）
- 漏 `--add-data` → 首页 logo 不显示。
- 没传 `--icon` → exe/快捷方式图标不对。
- 数据写错目录 → 改了源码目录 JSON，exe 仍显示旧数据。
- 改错项目目录 → 快捷方式指向另一版本。
- 更新时发生并发构建 → 先确认没有 build/update 进程，再固定暂存包并校验哈希；更新期间禁止其他构建改写同一暂存目录。
