# Aurora Location

[English](README.en.md)

Aurora Location 用于在个人 iPhone 上模拟系统位置. 可以直接在地图上选点, 也可以沿规划好的路线模拟步行. App 通过 Apple Remote Pairing 和 DVT `LocationSimulation` 发送定位指令.

## Wi-Fi 快速开始

1. 在启用 **Developer Mode** 的 iPhone 上安装 Aurora Location, 连接 Wi-Fi, 并完成下方的[首次配对](#首次配对).
2. 点地图左上角的连接入口, 选择一种定位方式. 点选后会直接回到地图. 新安装默认使用 **仅定位**, 覆盖更新沿用已选方式.
3. 在地图上点选地点、搜索地点, 或点搜索框右侧的 `#` 输入坐标. 点 **开始模拟定位**. 首次启用内置隧道时, 按 iOS 提示允许添加 VPN 配置.
4. 换点时先选新地点, 再点 **应用选中位置**. 地图会区分 **已应用** 和 **待应用**. 结束时在选点卡右侧点 **恢复真实定位**. 重新打开 App 后也可以从右上角 **设置** 发送恢复指令.

| 你想做什么 | 选择 | 开始前 |
| --- | --- | --- |
| 只修改定位 | **仅定位** | Aurora Location 自动启动本机隧道. 仅开发者地址 `10.7.0.1/32` 经过隧道, 普通网络保持直连. |
| 保持小火箭负责日常代理 | **小火箭共存** | 保持 Shadowrocket 连接, 使用[本机分流](#小火箭共存)把开发者流量交给 `AuroraLocal`. |
| 用 Aurora Location 同时定位和代理 | **定位 + 代理** | 需要含内置代理的安装包及 HTTPS Clash YAML 订阅或已有兼容配置. 点开始定位时会一并连接内置代理. |

日常从地图点 **开始模拟定位** 即可. 订阅管理、开发者服务检测和单独连接代理都位于 **左上角 → 连接设置与排查**. 模拟期间要切换方式, 先恢复真实定位.

### 首次配对

1. 用 Xcode 准备 iPhone, 确认 **Developer Mode** 已开启. 当前 App 内的首次 Remote Pairing 流程要求 iOS 27 和 Wi-Fi.
2. 打开 **Aurora Location → 设置 → 开始配对**, 按提示允许本地网络和通知权限.
3. 在 iPhone 打开 **设置 → 隐私与安全性 → 开发者模式 → 其他设备** (英文系统为 **Pair with Host**), 选择 **Aurora Location**. 按顺序输入设备锁屏密码和 App 显示或通知提供的 6 位 PIN.
4. 返回 App, 确认显示 **已保存本机配对凭据**. 如需验证连接, 到 **连接设置与排查** 点 **检测开发者服务**, 看到 **握手通过** 后即可继续.

配对最多等待约 3 分钟. 系统列表没有显示 Aurora Location 时, 先确认 Wi-Fi、本地网络权限和配对等待状态.

### 小火箭共存

已有启用的本机模块和 `AuroraLocal` 节点时, 可直接保持 Shadowrocket 连接, 选择 **小火箭共存**. 首次配置只做一次:

1. 在 Aurora Location 点 **左上角 → 连接设置与排查 → 高级与备用 → 复制小火箭连接配置**.
2. 在 Shadowrocket 从剪贴板导入 WireGuard 节点, 将实际名称或备注设为 **`AuroraLocal`**.
3. 回到 **高级与备用**, 点 **复制本机分流模块**. 在 Shadowrocket 导入并启用模块, 保持日常节点和 **配置** 分流模式, 重新连接 Shadowrocket.

```ini
[Rule]
IP-CIDR,10.7.0.1/32,AuroraLocal,no-resolve
```

此规则只匹配开发者地址, 其余流量走小火箭现有策略. 导出的配置含本机 WireGuard 私钥, 剪贴板副本 2 分钟后过期, 请只导入当前设备上的 Shadowrocket. [配置与验证记录](docs/SHADOWROCKET.md)

### 内置代理

没有现成配置时, 选择 **定位 + 代理**, 填入完整的 HTTPS Clash YAML 订阅链接, 点 **同步并使用**. 如果独立 Aurora VPN 已提供兼容配置, 内置代理首次启动时可读取一份副本. 更新链接或手动同步可到 **连接设置与排查 → 管理订阅**, 更新会在下次连接时应用.

iOS 同一时间只允许启用一个这类 Packet Tunnel VPN. 当 Aurora Location 启动本机隧道或内置代理时, 系统会切换到该 VPN. 如果希望 Wi-Fi 期间继续使用 Shadowrocket, 选择 **小火箭共存**. [Apple Network Extension 文档](https://developer.apple.com/documentation/networkextension/netunnelprovidermanager)

**恢复真实定位**会结束定位会话. 内置代理可以继续运行, 需要关闭时到 **连接设置与排查 → 断开内置代理**. 如果内置代理连不上, 可从提示里点 **换一种定位方式**, 改用 **仅定位**.

## 蜂窝定位

已有配对时, 在蜂窝网络下选择 **仅定位**、**定位 + 代理**, 或从 **连接设置与排查 → 高级与备用** 选择 **外部 Aurora VPN**. 选好位置再点 **开始模拟定位**. 首次使用时点 **安装配套快捷指令**, 导入 **Aurora 蜂窝助手 2**并保留名称, 再点 **已安装, 开始自动修改**.

蜂窝助手先在可用网络下准备隧道, 再短暂关闭蜂窝数据完成定位, 最后重新开启蜂窝数据. 取消或失败后也会尝试恢复. 若界面显示 **恢复蜂窝**, 点该按钮后再继续. 如果 App 已被退出且蜂窝仍关闭, 可以从 iOS 控制中心重新开启.

小火箭共存在纯蜂窝上的首次定位仍待验证. 已有外部 Aurora VPN 在蜂窝下定位、以及从 Wi-Fi 切到蜂窝后保留会话的成功记录. [蜂窝实测与限制](docs/TEST_PLAN.md)

## 模拟步行与快捷指令

打开 **步行** 标签, 选择起点和终点, 点 **规划步行路线**. 路线优先由 MapKit 提供, 失败时会用 FOSSGIS / OSRM 规划. 选好速度后点 **开始模拟步行**. 暂停会保持当前位置, 到达后保持终点, 点 **结束模拟步行**发送恢复指令.

Apple Shortcuts 可使用 **URL → 打开 URL**:

```text
auroralocation://set?lat=40.7580&lon=-73.9855
auroralocation://clear
```

`set` 接受有限的经纬度数字, 纬度范围 -90 至 90, 经度范围 -180 至 180. URL 指令共用 App 的配对与连接检查.

## 故障排查

| 现象 | 怎么处理 |
| --- | --- |
| 开发者连接未完成 | 先确认所选模式和 Wi-Fi, 再到 **连接设置与排查** 检测开发者服务. 使用小火箭时检查节点名、分流模块和系统 VPN 连接. |
| 本机端口可达但握手失败 | 检查 Developer Mode、配对和 Xcode 设备准备状态. 连接页的 **握手通过** 来自实际的开发者服务检测. |
| 订阅已同步但代理无法上网 | 到 **连接设置与排查** 检测代理出口. 配置已同步只说明下载完成, 外网仍取决于节点和分流. |
| 发送定位指令后位置不符 | 用 Apple Maps 或已有授权的 App 内位置监测核对系统实际位置. 长时间锁屏、后台挂起或强制退出后, 需要重新确认. |
| 恢复指令未完成或状态待确认 | 连回可用的定位方式, 从 **设置 → 恢复真实定位** 重试. |

**真机记录** 2026-11-23, iPhone 17 Pro Max 使用 0.1.0 (4) 在 Wi-Fi 下用 **仅定位** 和 **小火箭共存** 完成握手、应用示例点及发送恢复指令. 两次应用后 iOS 均回报模拟来源、距目标 0 米. 这些结果基于已配对设备. 内置代理端到端、首次系统授权和长期后台保持仍需分别验收. [测试记录](docs/TEST_PLAN.md)

## 从源码构建

需要 macOS、Xcode、可用的 Apple Developer 签名和 arm64 iPhone. 项目 deployment target 为 iOS 18.0, 本机配对流程在 iOS 27 验证. 仓库的 native 静态库面向真机.

```sh
git clone https://github.com/AuroraNest/Aurora-Location.git
cd Aurora-Location
sh scripts/check.sh
```

1. 在 Xcode 打开 `AuroraLocation.xcodeproj`, 选择 `AuroraLocation` scheme.
2. 为主 App 和 `LocalTunnel` 选择自己的 Developer Team 和唯一 Bundle ID, 保持扩展 ID 为主 App ID 加 `.LocalTunnel`. 配置 Network Extensions 的 Packet Tunnel 能力, 并为主 App 启用项目声明的 Personal VPN 能力.
3. 接上并解锁真机, 选择设备后 Run. 普通 Xcode 构建提供 **仅定位**、**小火箭共存**和可选的**外部 Aurora VPN**连接.

[合并构建脚本](scripts/build-integrated-release.sh)用于当前项目签名环境下的私用内置代理包. 它需要同级 `Aurora-VPN` checkout `59ab33c`、匹配的 `Hako.xcframework` 及有权限的 App Group:

```sh
sh scripts/build-integrated-release.sh /absolute/path/to/new-output-directory
```

`scripts/check.sh` 检查坐标、存储、定位状态机、连接回调及本机隧道. 重建 native 库及核对来源, 见 [idevice 构建说明](Vendor/idevice/SOURCE.md)和 [本机 WireGuard 中继](Vendor/emproxy/README.md).

## 数据与许可

配对凭据、WireGuard 密钥、收藏和历史保存在本机. 地图与搜索使用 Apple 服务, 备用步行规划会把起终点发送给 FOSSGIS. 可在设置中导出脱敏诊断. 请妥善保管配对文件和代理订阅链接.

[架构](docs/ARCHITECTURE.md) · [开发记录](docs/JOURNEY.md) · [测试计划](docs/TEST_PLAN.md) · [MIT License](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)
