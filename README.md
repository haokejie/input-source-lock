# 输入法锁定

在 macOS 上固定首选输入法，或在输完密码后恢复原来的输入法。

[下载 macOS 安装包](https://github.com/haokejie/input-source-lock/releases/latest/download/input-source-lock-macos-arm64.zip) · [发布记录](https://github.com/haokejie/input-source-lock/releases)

<p align="center">
  <a href="docs/screenshots/settings.png" title="查看原始截图">
    <img src="docs/screenshots/settings-preview.png" alt="输完密码，切回常用输入法。右侧是输入法锁定的设置面板。" width="760">
  </a>
</p>

## 两种用法

- 想固定使用一个输入法，就选好「首选输入法」并开启「锁定输入法」。macOS 进入安全输入时会暂停切换，结束后再尝试恢复首选输入法。
- 只想在输完密码后切回，可以单独开启「离开密码框后切回」。如果 macOS 在密码框里切到 ABC 等英文键盘布局，离开后会在同一个 App 内尝试恢复原输入法。

首选输入法可以从 macOS 已启用的输入法中选择。像微信输入法这样在同一个输入源内提供中英文切换的输入法，仍可照常切换中英文。

## 后台使用

用菜单栏或设置里的「启用」开关，可以随时暂停或恢复自动切换。登录时启动、登录时隐藏窗口和隐藏菜单栏图标可以分别设置。

图标隐藏后，从「应用程序」重新打开「输入法锁定」即可进入设置。面板左下角可以直接退出应用。

## 系统要求和权限

当前安装包适用于搭载 Apple 芯片、运行 macOS 12 或更新版本的 Mac。登录时启动需要 macOS 13 或更新版本。

下载后解压，把「输入法锁定.app」拖到「应用程序」即可。

辅助功能授权可选。授权后，应用会检查当前控件的类型和焦点状态，帮助判断何时离开密码框。可以在设置面板底部查看授权状态。输入监控无需开启。

## 已知限制

- 部分网页和 App 在点击密码框外的空白处后，仍可能停在 ABC。回切时机取决于 macOS 报告的安全输入状态和焦点信息。
- 全局锁定目前只设一个首选输入法。
- 更新到签名不同的版本后，macOS 可能要求重新授予辅助功能权限。

## 许可证

本项目采用 [MIT 许可证](LICENSE)。
