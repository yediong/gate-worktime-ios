# 闸机工时 · iOS

离线原生 SwiftUI 工时工具。记录进闸/出闸、查看今日工时、月历和周期日均；支持补录、编辑、排除日期及 JSON 备份恢复。工时数据保存在本机，不需要登录应用账号。

<img src="docs/images/home.png" width="300" alt="首页示例：今日记录独立滚动，日期时钟、圆形打卡按钮与周期日均位于下方" />

截图使用示例数据。

## 最省事：交给电脑上的 Agent 安装

需要 **Mac + 完整 Xcode + iOS 17 或更新版本的 iPhone**。Xcode 需支持你的手机系统版本；此安装流程使用 Xcode 15+ 的 `devicectl`，也需要 `python3` 3.8+。Windows 电脑不适用这套本地构建流程。

1. 用数据线连接并解锁 iPhone，信任这台 Mac；按提示启用「设置 → 隐私与安全性 → 开发者模式」。
2. 在 Xcode 的 Settings → Apple Accounts（旧版称 Accounts）登录**你自己的 Apple 账号**，使用 Personal Team 即可。
3. 将 [Agent 安装 Prompt](docs/AGENT_INSTALL_PROMPT.md) 发给电脑上的 Agent。需要登录、验证码、解锁或手机信任确认时，由你本人操作。

无需购买开发者会员来做个人真机测试。**免费 Personal Team 的签名有效期为 7 天**，到期后用原配置重新构建安装；这不是一次安装后永久有效的 App Store 发行方式。[Apple 账号说明](https://developer.apple.com/help/account/basics/about-your-developer-account)

## 手动安装 / 给 Agent 用的命令

```bash
git clone https://github.com/yediong/gate-worktime-ios.git
cd gate-worktime-ios

# 首次先填写自己的10位Team ID，以及自己选择且可注册的唯一Bundle ID。
# 下面仅为格式示例，需替换；设备参数可省略，但仅在恰好一台已连接iPhone时自动选择。
./install-on-iphone.sh --check --team YOURTEAMID --bundle-id dev.yourname.gateworktime --device YOUR_IPHONE_UDID
./install-on-iphone.sh --team YOURTEAMID --bundle-id dev.yourname.gateworktime --device YOUR_IPHONE_UDID
```

脚本会先检查工具和设备、运行测试，再自动签名构建、校验签名、安装并启动。若手机提示开发者信任校验，在「设置 → 通用 → VPN 与设备管理」完成信任，然后重新运行。

安装身份保存在本机 `.local-install.env`，生成物放在 `.build/`，均被 Git 忽略。仓库不附带签名安装包、证书或他人的签名配置。

### 续签 / 更新

```bash
# 保留原克隆目录和 .local-install.env；续签直接再次执行：
./install-on-iphone.sh

# 更新代码：先确认本地工作区，再正常拉取并用相同配置安装。
git status
git pull --ff-only
./install-on-iphone.sh
```

**保持同一 Apple Team 和 Bundle ID，不卸载 App。**更换 Bundle ID 会成为另一份独立安装，不会自动带入原存档。安装更新前建议在应用「设置」导出 JSON 备份；签名到期时先续签，不通过卸载来处理。

## 源码与测试

- `GateWorktimeIOS/`：界面、计时规则和本机持久化。
- `GateWorktimeIOS.xcodeproj`：Xcode 工程；签名 Team 已清空，默认 Bundle ID 是示例占位值，安装脚本用本机配置覆盖。
- `Tests/`：计时规则、JSON 兼容和存储恢复测试，以及安装流程的 mock 测试。
- `./run-tests.sh`、`./run-store-tests.sh`：运行实际 Swift 核心与存储测试。
- `./Tests/InstallScriptTests.sh`：不连接真机的安装脚本回归测试。

默认每月 26 日起算，周末计入；只有当日所有时段均已完成的有记录日期参与日均。历史未出闸日期会提示补录。应用不提供跨设备自动同步；导入前会校验，并保留替换前的本机存档。

Apple 官方：[真机运行与自动签名](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)、[开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)。
