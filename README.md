# Amber Eye · 龙瞳

一只会看向鼠标的琥珀色龙眼。鼠标停下 1 秒，视线缓缓回到中央。眼睛一直睁开，虹膜里的金色纤维随瞳孔轻微收缩。

![龙瞳在 macOS 上居中时的渲染画面](docs/preview.jpg)

## 下载与安装

| 系统 | 安装包 | 安装完成后 |
| --- | --- | --- |
| macOS 14+，Apple 芯片或 Intel，支持 Metal | [下载 macOS 通用版](https://github.com/ravenzrz/amber-eye/releases/latest/download/AmberEye-macOS-universal.pkg) | 安装到“应用程序”，自动启动。菜单栏的眼睛图标可控制壁纸。 |
| Windows 10 / 11 x64，支持 Direct3D 11 | [下载 Windows 安装版](https://github.com/ravenzrz/amber-eye/releases/latest/download/AmberEye-Windows-x64-Setup.exe) | 按默认选项安装，保留“立即启动并应用到主屏幕”，点击完成。控制菜单位于系统托盘。 |

[全部版本和 SHA-256 校验文件](https://github.com/ravenzrz/amber-eye/releases/latest) · [源码构建](#从源码构建)

两个版本都包含运行所需的纹理和程序。打开后自动适配当前主屏幕，按比例铺满，边缘会随屏幕比例裁切。桌面图标可照常点击。无需 Wallpaper Engine 或账号。安装后如未自动启动，请在“应用程序”或开始菜单打开 Amber Eye。

**首版状态**　macOS 版经过 Apple 芯片实机渲染测试。Windows 版为预览版，桌面集成依赖 Explorer 的窗口布局，仍需真机兼容性反馈。安装包没有 Apple Developer ID 公证或 Windows 发布者签名，系统可能提示无法验证开发者。遇到拦截时，可选择从源码构建。请保留系统安全设置。

## 使用和退出

- 移动鼠标可带动眼球转向。回正时再次移动，视线会立即跟随。关闭“瞳孔跟随鼠标”可切换到自然游移。
- 选择“暂停动画”可停在当前画面。“登录时自动启动”默认关闭。
- 如果 Windows 更换显示器后画面位置异常，可在托盘选择“重新适配桌面”。如果 Explorer 更新后无法显示，请退出并重新打开应用。
- 选择“退出并恢复原壁纸”可关闭动态层。程序不覆盖原壁纸文件。
- 卸载前先关闭登录启动并退出。Mac 将“应用程序”里的 AmberEye 移到废纸篓。Windows 在“设置 → 应用”中卸载 Amber Eye。

程序只在本机读取指针位置用于渲染，不保存鼠标轨迹，不含联网或遥测代码。

## 从源码构建

### macOS

在装有 Xcode 命令行工具的 Mac 上，从仓库根目录执行以下命令。

```sh
./macos/build.sh
open build/root/AmberEye.app
```

生成的通用安装包在 `dist/`。渲染测试使用真实 Metal 设备，会检查九个注视方向、回正、打断和唤醒。

```sh
swiftc -swift-version 5 -O macos/Gaze.swift tests/main.swift -o build/check
build/check
```

### Windows

准备 Visual Studio 2022 的 C++ 桌面工具、Windows SDK、Python 3 和 NSIS 3。在 x64 开发者命令提示符中执行以下命令。

```bat
windows\build.cmd
build\AmberEye.exe --self-test
```

安装包位于 `dist\`。自测在隐藏窗口使用 WARP 渲染三帧并检查瞳孔位置。GitHub Actions 的临时 Windows 环境还会执行静默安装、安装后自测和卸载。桌面图标、缩放、托盘操作和锁屏恢复需在交互式桌面验证。

也可以在 macOS 或 Linux 上用 Zig 0.14.1、Python 3 和 NSIS 3 运行 `./windows/build.sh` 交叉构建。该步骤不会启动 Windows。

## 实现

两个版本共享四张纹理和球面渲染算法。主图保留了原始高光，渲染器以虹膜坐标将左上角反光区域替换为修复纹理。眼球转动时，修复区域跟随虹膜。眼睑和鳞片保持在眼眶位置。

- `macos/` 包含 Swift、Metal、安装脚本和菜单栏控制。
- `windows/` 包含 Win32 桌面窗口、Direct3D 11 渲染器、托盘控制和 NSIS 安装脚本。
- `tools/shader.py` 从 Metal 源文件生成 HLSL。修改着色器后请重新构建两端。
- `assets/` 为 AI 辅助生成的龙瞳、局部修复、眼睑和环境光纹理。预览图来自实际渲染。

## License

[MIT](LICENSE) · Amber Eye contributors
