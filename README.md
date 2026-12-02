# 豆包翻译

一个原生 macOS 菜单栏翻译工具，保留豆包插件中的划词翻译和输入翻译，不包含提问、对话历史或建议追问。

## 功能

- 跨应用划词：选中文字后显示“翻译”按钮，点击后复用豆包账号翻译。
- 输入翻译：在菜单栏窗口输入或粘贴文字，使用 `⌘↩` 翻译。
- 中文默认译英文，其他文字默认译中文，之后记住上次目标语言；目标语言与源语言相同时自动切换方向。
- 支持豆包、火山、微软三家翻译服务。
- 复制、朗读、重新翻译。
- 应用内豆包登录，不读取 Chrome Cookie；原文和译文不保存历史。

## 本地构建

要求 macOS 14+、Xcode 16+。

```bash
swift test
chmod +x Packaging/build.sh Packaging/create-dmg.sh
./Packaging/build.sh release
open "dist/豆包翻译.app"
```

生成 DMG：

```bash
./Packaging/create-dmg.sh
```

首次启动需要授予“辅助功能”权限并登录豆包账号。应用使用豆包网页端未公开接口，接口变更时需要更新 `Sources/DoubaoTranslate/TranslationAPI.swift` 中的适配层。

辅助功能授权后如果界面仍显示未授权，请退出并重新打开应用。若系统设置中保留的是旧构建生成的同名条目，先移除旧条目，再重新添加当前 `豆包翻译.app`。应用现在使用稳定的 bundle identifier 签名要求，后续重新构建不会再次改变辅助功能授权身份。

## 开发

```bash
swift run DoubaoTranslate
```

调试构建仍是普通 SwiftPM 可执行文件；需要稳定的菜单栏、登录和辅助功能行为时，请运行打包后的 `.app`。

## 技术文档

- [豆包浏览器插件逆向记录](docs/reverse-engineering.md)

