<p align="center">
  <img src="docs/images/app-icon.png" width="104" alt="IconSwitch 应用图标">
</p>
<h1 align="center">换个图标 · IconSwitch</h1>
<p align="center">把应用和图片拖进菜单栏，换上喜欢的图标。想换回来，点一下「还原」。</p>
<p align="center">
  <a href="https://github.com/liumin1128/IconSwitch/releases/download/v1.4.2/IconSwitch-1.4.2-macOS-arm64.dmg"><strong>下载 DMG</strong></a>
  &nbsp; · &nbsp;
  <a href="https://github.com/liumin1128/IconSwitch/releases/download/v1.4.2/IconSwitch-1.4.2-macOS-arm64.zip">下载 ZIP</a>
  &nbsp; · &nbsp;
  <a href="https://github.com/liumin1128/IconSwitch/releases/latest">版本说明与校验文件</a>
  &nbsp; · &nbsp;
  <a href="使用说明.md">使用指南</a>
</p>

<p align="center">
  <img src="docs/images/choose.png" width="280" alt="浅色模式下选择应用和图片">
  &nbsp;&nbsp;
  <img src="docs/images/preview.png" width="280" alt="深色模式下预览所选应用与图标">
</p>

IconSwitch 是一款用 SwiftUI 和 AppKit 编写的 macOS 菜单栏工具。它通过访达的自定义图标机制，为可写的第三方应用换图标。所有图片和备份都留在本机，无需账号或网络，运行时不占用程序坞位置。

## 安装

预编译版适用于 **Apple 芯片的 Mac，macOS 13 或更新版本**。DMG 和 ZIP 包含同一份应用，任选其一即可。

1. 打开 DMG，或解压 ZIP，将 `IconSwitch.app` 拖入「应用程序」。
2. 打开应用，点击菜单栏中两支箭头围绕四角星的图标。 <img src="docs/images/menu-bar.png" alt="浅色和深色菜单栏图标" width="96">
3. 拖入一个 `.app` 和一张图片，或分别点击两张卡片选择文件。核对预览后点「替换图标」。

> v1.4.2 使用本地临时签名，未经 Apple 公证。macOS 可能阻止首次打开。从源码构建的方法见下文。

## 换好之后

- **一键还原**　替换前会备份已有的自定义图标。如果之前没有设置过，点「还原」即可恢复应用自带的图标。
- **应用更新后自动重设**　工具运行时监听文件变化。更新后若自定义图标丢失，且应用路径、标识及签名团队信息匹配，就会重新应用保存的图片。手动换上的其他图标会保留。
- **按需启动**　右上角「…」菜单里可以切换两项设置。自动重设默认开启，登录时启动默认关闭。退出工具后，已替换的图标仍会保留。

## 兼容性

支持 PNG、JPG、ICNS 等图片。长方形图片会等比居中，留白保持透明。

受系统保护的应用和当前用户不可写的应用暂不支持。macOS 可能请求「App 管理」权限。部分应用会自行绘制程序坞图标，或因自定义图标元数据而无法通过严格签名校验。若遇到异常，请先在替换记录中还原。更多细节见[使用指南](使用说明.md)。

## 构建

使用带有 macOS 26 或更新 SDK 的 Xcode 或 Command Line Tools，在项目根目录运行下列命令。最低部署目标为 macOS 13，默认编译当前主机架构。

```bash
./build.sh
open build/IconSwitch.app
```

脚本调用 swiftc、iconutil 和 codesign，以本地临时签名生成应用。编译缓存、测试文件和成品都在 build 目录。可以通过 BUILD_DIR 指定独立的绝对路径。如需 Developer ID 签名与公证，请另行配置。

## 测试

先运行构建脚本。所有测试均使用测试目录中的新应用和独立的记录目录。图形测试请在已登录的桌面会话中运行。

```bash
./Tests/run.sh
./Tests/panel.sh
./Tests/menu.sh
./Tests/glass.sh
```

- run.sh 创建本地签名的示例应用，检查 PNG、ICNS、原图备份、连续替换、还原、更新事件和应用身份变化。
- panel.sh 对临时应用跑一遍选择、替换与还原，输出浅色和深色窗口快照到 build/Panel。
- menu.sh 为测试副本注入临时数据目录，在可访问窗口服务器时显示独立菜单栏图标和窗口，检查命中区域、打开、收起、Esc、尺寸调整和退出。

- glass.sh 需要 macOS 14.4 或以上和桌面会话。仅截取测试进程自己的面板，检查系统合成后两侧卡片文字的清晰度。

## 代码结构

- Sources/Application.swift 负责菜单栏按钮、文件拖放、面板定位和应用生命周期。
- Sources/PanelView.swift 定义 SwiftUI 界面。
- Sources/SwitchModel.swift 处理选择、预览、权限提示、记录管理和自动重设。
- Sources/IconEngine.swift 处理图片解码、身份校验、读写和备份。读取现有 Finder 自定义图标时会提取其 ICNS 数据。遇到不支持的格式会停止修改。写入仅通过 NSWorkspace.setIcon 完成。
- Sources/UpdateMonitor.swift 使用 DispatchSource 监听目录与文件的更新，等待写入稳定后核对应用。没有定时轮询。
- Tools/MakeIcon.swift 生成多尺寸应用图标。
- 使用与兼容性限制见《使用说明.md》。
