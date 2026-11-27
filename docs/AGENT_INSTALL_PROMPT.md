# 可直接发给电脑上 Agent 的安装 Prompt

复制下面整段。此流程面向 Mac + Xcode，用你自己的 Apple 账号给自己的 iPhone 构建安装；Apple 账号登录与手机确认操作由你本人完成。

```text
请将 https://github.com/yediong/gate-worktime-ios 安装到我通过数据线连接的 iPhone 上。

请直接完成环境检查、源码获取、测试、使用我的本机 Apple 账号签名、构建、安装和启动验证，保留软件现有功能和界面。先读仓库 README.md、AGENTS.md 和 install-on-iphone.sh --help，再操作。

1. 检查这台电脑是 Mac，已安装完整 Xcode（15+，且支持手机系统）、iOS 17+ SDK、python3 和可用的 xcrun devicectl。只有 Command Line Tools 时引导我准备完整 Xcode；不要转用他人的签名或所谓现成安装包。
2. 克隆该仓库到合适目录。已有克隆时先检查 git status，保留本地修改及 .local-install.env；更新使用正常合并/快进，不执行强制重置。
3. 列出真实连接的 iPhone，确认目标设备和 iOS 17+。多台设备时让我选，排除模拟器、手表及未连接设备。必要时引导我解锁手机、信任电脑和启用开发者模式。
4. 检查 Xcode 中我自己的 Apple 账号与 Team。缺少登录时请让我在 Xcode Settings → Apple Accounts/Accounts 手动登录。密码、验证码、手机密码由我本人输入，不要求我贴到聊天或写进文件。
5. 优先复用 .local-install.env 中的 Team ID、Bundle ID 和设备。首次安装使用我自己的 Team 与一个唯一可注册的 Bundle ID，保存稳定配置；不要复用仓库作者的签名，不把示例 YOURTEAMID 当成实际值。已有安装时保留相同 Team/Bundle ID，不自动换 ID 或卸载 App。若涉及更换身份，先说明对现有数据的影响，等我确认。
6. 先运行 ./install-on-iphone.sh --check（首次带 --team、--bundle-id、必要的 --device），修复具体检查项后执行同参数的安装命令。脚本会运行核心/存储测试、自动签名构建、验证 profile、安装并启动。Apple 服务/签名/构建错误时诊断实际日志，不通过关闭代码签名来绕过真机要求，不把仅构建成功当成已安装。
7. 若安装后手机仍提示开发者信任或联网验证，引导我在 设置 → 通用 → VPN 与设备管理 完成，然后继续启动验证。不要卸载旧 App、清空容器、修改工时记录或替我点进闸/出闸打卡。更新前在现有 App 可打开时引导我导出 JSON 备份。
8. 结束时报告源码 commit、实际设备、Bundle ID、测试及构建/安装/启动结果、实际签名到期时间，以及之后在同一克隆目录执行 ./install-on-iphone.sh 的续签方法。请让我确认手机首页已正常显示。免费个人签名通常7天到期，保留原Team/Bundle配置覆盖安装；不要承诺永久有效或每台设备无需重新签名。

只在确实需要我完成登录、选择设备、手机确认或身份变更时提问；其他步骤请继续执行直到完成或明确指出实际待解决的环境项。
```
