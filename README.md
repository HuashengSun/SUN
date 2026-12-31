# 途迹 · GNSS / IMU 记录仪（iOS / iPadOS）

这是 Android 版「途迹」的 **iPhone / iPad 原生移植工程**，使用 Swift、SwiftUI、CoreLocation、CoreMotion 与 WKWebView 编写。功能范围与 Android 版对齐：在高德地图上显示实时位置和轨迹，用手机 GNSS 与 IMU 解算并显示/记录位置与姿态，按可选间隔写入 UTF-8 TXT，并支持重新加载旧 TXT 按时间轴回看。

<img src="TuJi/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="132" alt="途迹 iOS 应用图标" />

> **当前交付状态（请先读）**
>
> 本机是 Windows，没有 macOS/Xcode。iOS 工程、业务代码、界面、测试和配置已全部写好，并完成了以下检查与云端构建：
>
> - 31 个 Swift 文件通过 tree-sitter Swift 语法解析；
> - `Info.plist`、`PrivacyInfo.xcprivacy`、图片资源目录 JSON、Scheme XML 均可解析；
> - `project.pbxproj` 通过 `pbxproj` 解析器读取，识别到 `TuJi` 与 `TuJiTests` 两个 target；
> - 工程内 26 个 App 源文件和 5 个测试文件、3 个资源引用齐全。
> - 把不依赖 UIKit/SwiftUI/CoreLocation/CoreMotion 的 10 个逻辑源文件在 WSL 的 **Swift 6.1（Linux）** 下实际编译，并运行 32 项 XCTest：**32 项全部通过，0 警告**。
> - 2026-12-31 通过 **Codemagic 云端 Mac mini M2（Xcode 27.2）** 完成 iOS Release arm64 归档编译，生成 `TuJi-iOS-unsigned.ipa`（约 380 KB），并用 Sideloadly v0.80 配合免费 Apple ID 安装到 iPad。免费签名有效期约 7 天。随后根据实机截图改进了 iPad 竖屏/横屏看板布局（提交 `494c5bb`、`6ae917b`），新版 IPA 已再次签名并覆盖安装到同一台 iPad。之后又完成地图恢复修复（提交 `8070c5e`、`e2ff6de`、`3309342`、`ec2d7da`）与卫星数说明（`8b0f302`），并于 11:51 覆盖安装。针对“仍然有点卡”的反馈，进一步完成 CoreMotion 界面发布降频、实时轨迹点上限（现为最新 10 点）、地图指令合帧与最多 60 条待执行队列等优化（提交 `7748c17`、`2fa1fa9`、`3cc317d`，文档 `d9dcacc`），于 13:33 覆盖安装。随后修复保存间隔滚轮跳动与横竖屏切换后地图定位点消失、假死问题：改用独立的原生 `UIPickerView`，并用同一个 `AnyLayout` 视图树复用地图 WebView、防止旧页面拆卸回调清空新桥接（提交 `5115ca4`、`8a5204d`、`6208def`、`20f28f6`），于 23:55 覆盖安装。之后将地图实时轨迹线进一步缩减为只保留最新 10 个定位点（提交 `6817b67`），于 2027-01-01 00:01 覆盖安装。最新一轮优化修复了 GNSS 旧/乱序点、按传感器判断原始 IMU 有效期、保存调度与实际写入时间、长轨迹两遍流式读取、每行强制 fsync、历史加载并发覆盖和退出历史后不跟随等问题（提交 `49d1815` 至 `51be630`），版本升至 `1.0.1`（build 2）；该版本已通过云端编译，于 2027-01-01 07:07 覆盖安装到 iPad（iPadOS 17.7.12）。
>
> **仍需注意**：尚未运行 Xcode 模拟器 XCTest；虽然已安装到 iPad，但还没在真机上完成地图加载、GNSS/IMU 采集、锁屏后台记录、文件分享/导入和权限弹窗的完整功能回归。GitHub-hosted macOS 运行器在当前时段因容量不足无法分配，改用 Codemagic 后构建成功。首次编译暴露并修复了 `RecordingsSheetView` 中 `Date` 传给 `listTime(Int64)` 的类型错误（提交 `97c15d9`）。

## 与 Android 版的关系

新的 iOS 工程独立放在本文件夹中，不修改 Android 工程。Android 版的 36 列 TXT 写入规则、数据有效期、保存间隔、历史轨迹解析、时间轴和坐标转换均已移植到 Swift；TXT 列名与列顺序保持一致，Android 版生成的旧 35 列/新 36 列 TXT 都可以在本 App 中加载，本 App 生成的 TXT 也可被 Android 版按列名读取。

需要说明的跨平台差异：

| 项目 | Android 版 | iOS 版 |
| --- | --- | --- |
| 定位来源 | `LocationManager.GPS_PROVIDER`，只接受 GPS | CoreLocation 最佳精度定位；系统可能融合 Wi‑Fi/蜂窝辅助定位，无法强制“纯 GNSS” |
| TXT `provider` | `gps` | `corelocation` |
| 卫星计数 | `GnssStatus` 提供已用/可见卫星数 | 公开 API 不提供，`satellites_used` / `satellites_visible` 留空 |
| 高度 | `Location.altitude`（椭球高） | 优先 `CLLocation.ellipsoidalAltitude`（WGS84 椭球高），垂直精度无效时留空 |
| IMU 姿态 | Android 旋转矢量等传感器 | CoreMotion `deviceMotion`（磁北参考系），转换成设备系→ENU；不可用时回退加速度计+磁力计 |
| TXT `imu_source` | `rotation_vector` 等 | `core_motion` / `accel_magnetometer` |
| 磁偏角/真北航向 | Android `GeomagneticField` | `CLHeading.trueHeading - magneticHeading`（东偏为正）；没有可用真北航向时 `yaw_true_deg` 留空，界面显示磁北航向 |
| 原始加速度计符号 | 屏幕朝上静置 z≈+9.81 | 已对 CoreMotion 原始值取反，TXT 同样采用屏幕朝上 z≈+9.81 的 Android 约定 |
| 后台记录 | 前台服务 + 通知栏“停止并保存” | `UIBackgroundModes=location` + `allowsBackgroundLocationUpdates`；无通知栏按钮，状态栏显示蓝色定位指示 |
| 文件位置 | `Android/data/.../Documents/TujiRecords/` | App 沙盒 `Documents/TujiRecords/`，同时通过“文件”App 的“我的 iPhone/iPad → 途迹”可见 |

### 已知平台限制

- **不是纯 GNSS 原始观测**：CoreLocation 是系统定位接口，可能使用 Wi‑Fi、蜂窝网络或缓存辅助，尤其 Wi‑Fi 版 iPad 没有蜂窝/GNSS 硬件时只能得到网络定位。App 会拒绝 0,0、越界坐标、精度无效以及时间戳明显陈旧的缓存点，但不能把系统融合定位伪装成 GNSS 原始数据。
- **没有卫星数**：iOS 没有公开 `GnssStatus` 等价接口，GNSS 卡片和信息行不显示卫星数量，TXT 对应两列留空。
- **后台不是绝对保证**：系统可能在低电量、被用户强制结束、权限被撤销或系统回收时停止 App。强行划掉 App 后记录无法继续，文件可能缺少末尾 `#` 结束信息，但已写入的数据行仍可加载。录制中关闭定位服务或撤销精确位置时，App 会尽量完成收尾并保存，结束原因写为“定位权限不可用”。
- **磁偏角依赖 CoreLocation 真北航向**：室内、磁干扰大或无法获取真北时，界面显示磁北，TXT 的 `yaw_true_deg`/`mag_declination_deg` 留空。
- **高德页面仍依赖网络与第三方服务**：沿用 Android 版内置的 `map.html`（高德 JS API 1.4.15，默认不带个人 Key）。本机只验证过 Android/Edge 场景，未在 WKWebView 真机验证。若地图加载失败，可在 `TuJi/Resources/map.html` 底部脚本 URL 后追加 `&key=你的Web端Key`；离线时数据采集与 TXT 记录不受影响。
- **姿态换算需要真机复核**：从 CoreMotion 四元数（磁北、Z 垂直参考系，右手机系下为北-西-上）到本 App 的东-北-上（ENU）约定已写成纯函数并附单元测试数据，但尚未在实体 iPhone/iPad 上核对姿态方向与航向。

## 功能

- **实时地图**：高德标准地图/卫星影像切换，地图内双指缩放、双击缩放、左侧 `+ / −` 按钮；拖动地图后停止自动跟随，右下角变为“回到位置”；回到位置只居中，不重置缩放级别。
- **地图卡顿恢复**：App 回到前台时主动重发最新定位、实时轨迹和历史回放进度，并重启连续定位订阅以触发新的初始定位；有效定位超过 20 秒未更新时，最多每 30 秒恢复一次订阅（首次定位搜索期间不反复重启）。WKWebView 内容进程被系统回收时自动重载本地地图页，待页面就绪后重放当前状态。拖动过地图后右下角显示“回到位置”，此时地图不再自动平移，这是暂停跟随而不是卡死。
- **地图手势不被页面抢占**：iPhone 上地图固定在上方，下方数据区独立滚动；iPad 竖屏使用通栏地图 + 下方可滚动的卡片看板，iPad 横屏使用左侧通高地图 + 右侧可滚动卡片。地图卡片不嵌在页面 ScrollView 中，因此拖动地图不会带动页面。
- **GNSS 数据卡片**：左侧经度 `LON`、右侧纬度 `LAT`，经纬度 7 位小数，高度 1 位、速度 2 位、方向 1 位；显示水平精度和“X 秒前更新”，超过 5 秒显示过期提示。卡片底部明确标注“卫星数：iOS 系统不提供”，不伪造 0 或估算值。TXT 列顺序仍为先纬度后经度。
- **IMU 姿态卡片**：姿态仪 + `PITCH / ROLL / YAW` 三行；约定为“顶部抬起为正、左侧抬起为正、顺时针为正”。固定三行说明 + 104pt 固定宽度更新时间，避免数字变化导致布局抖动。
- **保存间隔滚轮**：`0.2 / 0.5 / 1 / 2 / 5 / 10` 秒；使用原生 `UIPickerView` 独立管理滚动与减速，不受引擎状态刷新干扰；滚到哪一项立即生效，无需“确定”；记录中修改会从该时刻重新计时，已写入行保持原 `save_interval_ms`。
- **TXT 记录**：开始时立即写入 `elapsed_ms=0` 首行，之后按保存间隔写入最新同步快照；每行直接写入文件描述符，结束/关闭文件时统一 `synchronize()`，避免每 0.2 秒强刷磁盘阻塞主线程。数据有效性为 GNSS 最近 5000 ms、IMU 最近 1500 ms；无效分组的数据字段留空而不是填旧值。
- **后台/锁屏记录**：记录期间开启位置后台模式和蓝色定位指示，关闭自动暂停。停止后弹出“记录已保存”，可分享或导出。
- **记录文件管理**：记录目录内 TXT 列表，按修改时间倒序；点击文件加载轨迹，右侧按钮分享、导出到“文件”、删除并二次确认。
- **加载历史轨迹**：支持 App 内记录、系统文件选择器选择的 TXT；要求表头至少有 `gnss_valid`、`latitude_deg`、`longitude_deg`，按列名而不是固定位置解析。无效行、注释和末尾结束信息自动跳过；只画 `gnss_valid=1` 且坐标合法的点。主界面使用两遍流式读取（先统计有效点数，再只收集抽稀后的显示点），取消 30 MB 硬上限，内存只与最多 5000 个显示点相关；同时保留原始有效点总数，距离仍按全部原始有效点累计。旧的 `parseText`/`parse(data:)` 便利接口仍保留 30M 字符保护，仅用于小文件/测试。
- **轨迹时间轴**：滑块上方悬浮时间气泡（`HH:mm:ss`，无时间文件显示“第 x / y 个定位点”）；按 GNSS 时间比例映射点位置，旧文件无时间时按点序回放；显示当前时间/点序号、起止时间、“从起点已移动 X 米”。拖动时地图只画历史轨迹前缀并用蓝点标记当前点；实时定位标记仍继续更新。
- **权限流程**：只申请“使用 App 期间”定位；如果用户选“大致位置”，弹出“请重新选择精确位置”提示并阻止开始记录，可调用系统临时精确位置授权或去系统设置。定位服务关闭时弹提示并跳转设置；精确位置未获得前不开始记录。姿态传感器不要求单独权限。
- **自适应布局**：iPhone 竖屏固定地图在顶部；iPad 支持竖屏、横屏和上下颠倒。iPad 竖屏为“通栏地图 + 记录卡片 + GNSS/IMU 双列 + 底部说明”的看板，地图高度会随剩余屏幕高度调整；iPad 横屏为左侧地图撑满可用高度、右侧滚动卡片；内容宽度最大约 1180pt。iPad 使用“放大显示”导致有效宽度变窄时也能完整排版。
- **旋转与分屏不断图**：iPhone/iPad、竖屏/横屏以及 iPad 分屏的 compact/regular 切换都在同一个稳定视图树中完成；地图 `WKWebView` 实例不随布局切换销毁重建，定位标记、轨迹、缩放与加载状态保持连续。

## 界面结构

```text
Header（深绿）：途迹 GNSS/IMU 记录仪 · 状态胶囊（未授权/定位关闭/等待定位/正在定位/正在记录）· 记录文件按钮
MapCard（圆角 24）
  ├─ 高德 WKWebView（标准/卫星、轨迹、定位标记、精度圈）
  ├─ 左上：状态胶囊 + 竖排 + / −
  ├─ 右上：卫星影像 / 标准地图
  ├─ 右下：跟随中 / 回到位置
  └─ 无权限/定位关闭：居中授权 CTA
TimelineCard（仅加载历史轨迹后）
RecordCard：记录状态/时长、样本数、保存间隔、开始记录/停止并保存、加载轨迹/退出轨迹
GnssCard：经度 LON | 纬度 LAT、海拔/速度/方向、精度与更新时间
ImuCard：姿态仪、PITCH/ROLL/YAW、来源标签、更新时间
Footer：TXT · UTF-8 · 记录原始 WGS84 · 空字段表示暂无有效数据
```

字体使用系统字体，坐标/数值/时间等宽显示；颜色沿用 Android 版的设计令牌：主深绿 `#0A3A33`、品牌青 `#0C7C70`、浅青 `#DCEFEA`、青柠 `#DDF56B`、强调橙红 `#F25C3D`、背景 `#F2F5F1`、轨迹蓝 `#2563EB`。

## TXT 格式

文件保存在 App 的 `Documents/TujiRecords/`，命名 `GNSS_IMU_yyyyMMdd_HHmmss.txt`（同一秒再次开始时追加 `_02`、`_03`…），UTF-8 编码。结构与 Android 版一致：

1. `#` 开头的元数据：应用版本、设备、系统、开始本地时间、初始保存间隔、坐标/姿态约定、有效性窗口、来源说明等；
2. 表头（36 列，列名和顺序与 Android 版完全一致）；
3. 每个保存时刻一行 CSV 数据；
4. 结束时追加 `# 记录结束本地时间`、`# 记录结束原因`、`# 记录时长(ms)`、`# 采样行数`。

```text
record_index,local_time,utc_time,elapsed_ms,save_interval_ms,gnss_valid,gnss_age_ms,provider,
latitude_deg,longitude_deg,altitude_m,speed_mps,bearing_deg,accuracy_m,satellites_used,
satellites_visible,gnss_time_utc,imu_valid,imu_age_ms,pitch_deg,roll_deg,yaw_mag_deg,
yaw_true_deg,mag_declination_deg,quat_w,quat_x,quat_y,quat_z,gyro_x,gyro_y,gyro_z,
accel_x,accel_y,accel_z,imu_source,imu_accuracy
```

（上面为便于阅读换了行，实际表头是一行，无空格。）

约定：

- 坐标、高度始终是原始 WGS84；只在地图绘制时转换为 GCJ-02。
- 时间：`local_time` 为带本地 UTC 偏移的 ISO 8601，`utc_time` 为 UTC（`...Z`），均精确到毫秒；`elapsed_ms` 为记录开始以来的单调时长；`gnss_time_utc` 是该定位自身的时间。
- `latitude_deg`/`longitude_deg` 8 位小数；高度 3 位、速度 3 位、方向 2 位、精度 2 位；姿态角 3 位、四元数 6 位、陀螺仪/加速度计 4 位。
- `quat_w/x/y/z` 为设备系到 ENU 的四元数；`yaw_true_deg = yaw_mag_deg + mag_declination_deg` 归一化到 `[0,360)`。
- `imu_valid=1` 时陀螺仪/加速度计写最近一次原始读数，但对应传感器超过 1.5 秒未更新时该组原始字段单独留空；`imu_valid=0` 时整组 IMU 字段留空，`gnss_valid=0` 时整组 GNSS 字段留空。
- iOS 的 `provider` 为 `corelocation`；`satellites_used`/`satellites_visible` 对 iOS 记录为空。

## 在 Mac 上构建与运行

### 环境

- macOS（建议 Sonoma 14 或更新）
- Xcode 15 或更新版本（包含 iOS 16+ SDK；也可用 Xcode 16）
- 运行设备：iPhone 或 iPad，iOS 16.0 及以上；或 Xcode 自带的 iOS 模拟器

### 步骤

1. 将整个 `APPLE_GNSS_IMU` 文件夹复制到 Mac（保留 `TuJi.xcodeproj`、`TuJi/`、`TuJiTests/` 的相对位置）。
2. 双击打开 `TuJi.xcodeproj`。
3. 在左侧选择项目 `TuJi` → TARGET `TuJi` → **Signing & Capabilities**：
   - 选择自己的 Team（个人 Apple ID 的 Personal Team 也可用于真机调试）；
   - 如 Bundle Identifier `com.lanting.tuji` 已被占用，改成自己的唯一标识（同时相应修改测试 target 的 `com.lanting.tuji.tests`）。
   - 确认已包含 **Background Modes → Location updates**（工程已在 `Info.plist` 写入 `UIBackgroundModes=location`，Capabilities 页面一般会自动显示）。
4. 选择模拟器或已连接并信任的 iPhone/iPad，点击 Run（⌘R）。
5. 首次打开后按界面提示操作：点击地图上的“授权定位”或“开始记录”，在系统弹窗中选择允许定位并开启**精确位置**。如果选择“大致位置”，按提示重新选择精确位置，或到系统设置中为本 App 打开“精确位置”。
6. 真机调试时请保持手机解锁，必要时在“设置 → 隐私与安全性 → 开发者模式”开启开发者模式。

命令行构建示例（把模拟器名称换成自己 Xcode 中已有的型号）：

```bash
xcodebuild -project TuJi.xcodeproj -scheme TuJi \
  -destination 'platform=iOS Simulator,name=iPhone 15' build
```

在 Xcode/模拟器上运行已写好的 30 项单元测试：

```bash
xcodebuild -project TuJi.xcodeproj -scheme TuJi \
  -destination 'platform=iOS Simulator,name=iPhone 15' test
```

单元测试覆盖坐标转换、四元数/姿态角约定（含 CoreMotion 参考系转换和加速度计+磁力计回退）、36 列 TXT 行/空字段/页脚、文件读写、旧/新表头解析、抽稀与时间戳对齐、时间轴按时间和按点序回放、累计距离和保存间隔配置。其中纯逻辑测试已用 Linux Swift 6.1 跑通；在 Xcode 中运行的是同一批测试源文件。

## 生成 IPA 安装包（不是 pkg）

**iPhone/iPad 不识别 `.pkg`**：`.pkg` 是 macOS 安装包或源码包，不能安装到 iOS 设备；iOS 的安装包是 `.ipa`。当前交付环境是 Windows，没有 Xcode，也没有 Apple 签名证书，所以本文件夹里**没有现成的 IPA**。有 Mac 时用 [tools/build_ipa.sh](tools/build_ipa.sh) 生成；没有 Mac 时可按[没有 Mac：用 GitHub Actions 生成未签名 IPA](#没有-mac用-github-actions-生成未签名-ipa)在云端 macOS 上编译。

### 前提

- macOS + Xcode（已安装 iOS SDK 和至少一个模拟器运行时，首次打开 Xcode 需同意协议）；
- Xcode → Settings → Accounts 已登录 Apple ID；真机安装的设备需已注册到该账号；
- 一个唯一的 Bundle Identifier（例如 `com.yourname.tuji`，用自己的前缀替换 `com.lanting.tuji`）；
- 签名版 IPA 需要 Apple Development 证书/描述文件；`ad-hoc`、`app-store-connect` 等分发方式通常需要付费 Apple Developer Program 会员。免费 Personal Team 最省事的方式是直接在 Xcode 里连接真机后按 ⌘R 运行。

### 一键生成签名 IPA

```bash
cd /path/to/APPLE_GNSS_IMU
DEVELOPMENT_TEAM=你的10位TeamID \
BUNDLE_ID=com.yourname.tuji \
bash tools/build_ipa.sh
```

脚本会先尝试运行模拟器单元测试（无模拟器运行时自动跳过），然后归档 `Release` 版本并导出：

```text
build/ipa/TuJi-iOS-development.ipa
```

`development` 方式只能安装到描述文件中登记的测试设备；把 IPA 用 Apple Configurator、Xcode Devices and Simulators 或你团队使用的分发工具安装到设备。分发方式可通过环境变量修改：

```bash
# 上传到 App Store Connect（之后用 Transporter / Xcode Organizer 提交审核）
DEVELOPMENT_TEAM=你的TeamID BUNDLE_ID=com.yourname.tuji \
EXPORT_METHOD=app-store-connect bash tools/build_ipa.sh

# Ad Hoc（登记设备）或 Enterprise；要求对应付费账号/企业证书
DEVELOPMENT_TEAM=你的TeamID BUNDLE_ID=com.yourname.tuji \
EXPORT_METHOD=ad-hoc bash tools/build_ipa.sh

# 跳过测试
SKIP_TESTS=1 DEVELOPMENT_TEAM=你的TeamID BUNDLE_ID=com.yourname.tuji \
bash tools/build_ipa.sh
```

成功后会输出 IPA 路径、大小和 SHA-256。Xcode 的 Team ID 可在“Signing & Capabilities”或 Apple Developer 网站的 Membership details 中查看。

### 未签名 IPA（仅用于再签名）

没有 Apple 开发者证书时，可以生成未签名 IPA：

```bash
SIGN=0 bash tools/build_ipa.sh
# 输出：build/ipa/TuJi-iOS-unsigned.ipa
```

未签名 IPA **不能**直接安装到普通 iPhone/iPad，需要交给具备 Apple ID 的再签名工具（如 AltStore、Sideloadly）或自己的 Xcode/Apple Configurator 重新签名。`build_ipa.sh` 只用到了 Xcode 命令行工具和系统自带的 `zip`、`shasum`；它在 Linux 上直接运行会明确提示必须使用 macOS。

### 没有 Mac：用 GitHub Actions 生成未签名 IPA

工程附带 [.github/workflows/build-ipa.yml](.github/workflows/build-ipa.yml)。它不需要 Mac、Apple 证书或任何 Secret：在 GitHub 提供的 macOS 运行器上执行 `SIGN=0 bash tools/build_ipa.sh`，把生成的未签名 IPA 作为 Actions artifact 上传，保留 14 天。**该工作流只生成未签名 IPA，不负责签名和安装。**

1. 注册/登录 GitHub，新建一个仓库（只给自己用可以选 Private）。
2. 把整个 `APPLE_GNSS_IMU` 文件夹作为仓库根目录上传（`TuJi.xcodeproj`、`TuJi/`、`tools/`、`.github/` 要位于同一层）。可用 GitHub Desktop，或在本机执行：

   ```bash
   cd /path/to/APPLE_GNSS_IMU
   git init
   git add .
   git commit -m "TuJi iOS initial import"
   git branch -M main
   git remote add origin https://github.com/你的用户名/你的仓库.git
   git push -u origin main
   ```

3. 打开仓库的 **Actions → Build unsigned iPad IPA → Run workflow**，等待 macOS job 完成。私有仓库会消耗 GitHub 账号的 Actions 分钟数。
4. 在完成的运行页面下载 artifact **`TuJi-iOS-unsigned-ipa`**，解压得到 `TuJi-iOS-unsigned.ipa`。
5. 在 Windows 电脑上准备 **Apple Devices**（Microsoft Store，或 iTunes 带来的 Apple Mobile Device 驱动），用数据线连接 iPad 并在 iPad 上“信任此电脑”。
6. 使用 Windows 侧的再签名工具（例如 Sideloadly 或 AltStore，按其当前版本的官方说明操作），把未签名 IPA 载入工具，填写你自己的 Apple ID，完成签名并安装到已连接的 iPad。首次安装后，iPad 上通常需要开启“设置 → 隐私与安全性 → 开发者模式”并重启，再在“设置 → 通用 → VPN 与设备管理”里信任对应开发者证书。
7. 免费 Apple ID 的签名通常 7 天失效，到期后需要重新签名安装（AltStore/Sideloadly 的刷新机制以工具当前版本为准）。Apple ID 凭据只应输入到你自己电脑上的工具中，不要发给别人或粘贴到代码仓库。

这条路线使用第三方工具并依赖 GitHub、Apple 当前的签名策略；Apple 可能调整规则，且未签名 IPA/免费签名不适合长期或对外分发。工作流 YAML 已在本地做过解析检查，但本机无法运行 macOS runner，因此没有在 GitHub 上实际执行过；如果首次运行报错，Actions 日志会显示具体 Xcode 编译问题。

### 备选：用 Codemagic 云端构建（GitHub macOS 排队时）

如果 GitHub Actions 的 macOS 运行器长时间处于 `queued` 并最终被取消（GitHub 容量不足时会发生），仓库根目录的 [codemagic.yaml](codemagic.yaml) 可以直接在 Codemagic 的 macOS 机器上构建同一个未签名 IPA。该配置只使用免费档常见的 `mac_mini_m2` 实例、`SIGN=0` 和 `SKIP_TESTS=1`，不会使用 Apple 证书或 Secret。

1. 用浏览器打开 [codemagic.io](https://codemagic.io/)，用 GitHub 账号登录并授权访问你的仓库。
2. 在 Codemagic 中添加应用：选择 GitHub → `HuashengSun/SUN`，项目类型选择使用仓库中的 `codemagic.yaml`。
3. 进入应用后点击 **Start new build**，分支选择 `main`，工作流选择 **TuJi iOS Unsigned IPA**，开始构建。
4. 构建完成后，在构建页面的 **Artifacts** 中下载 `TuJi-iOS-unsigned.ipa`。
5. 把它交给 Sideloadly，并用你自己的 Apple ID 签名后安装到 iPad。

账号登录、免费分钟数和具体页面由 Codemagic 控制，需要在浏览器中由你本人完成。本工程已实际通过这条路线构建：SUN 应用是用 **HTTPS/SSH 公共仓库地址**添加的（因此不需要 GitHub OAuth），Codemagic 识别 `main` 分支上的 `codemagic.yaml`，使用 `TuJi iOS Unsigned IPA` 工作流生成了可下载的 `TuJi-iOS-unsigned.ipa`。如果之后构建失败，构建日志会显示是 Xcode 编译错误还是环境问题。

## 目录结构

```text
APPLE_GNSS_IMU/
  README.md
  .github/workflows/build-ipa.yml       GitHub Actions：云端 macOS 构建未签名 IPA
  codemagic.yaml                        Codemagic macOS 备选构建配置
  TuJi.xcodeproj/
    project.pbxproj
    project.xcworkspace/contents.xcworkspacedata
    xcshareddata/xcschemes/TuJi.xcscheme
  TuJi/
    App/
      TuJiApp.swift                     @main、StateObject 注入
      AppTheme.swift                    颜色令牌、数值/文件大小格式化
      Info.plist                        定位/运动权限、后台定位、文件共享、ATS Web 例外
    Geo/
      CoordinateConverter.swift         WGS84→GCJ-02、haversine 距离、GeoPoint
    Tracking/
      TrackingModels.swift              GNSS/姿态/日志模型
      RecordInterval.swift              保存间隔选项、标签、UserDefaults
      TimeFormat.swift                  ISO 8601、时长、文件名时间格式与解析
      AttitudeCalculator.swift          旋转向量/四元数/加速度+磁力计姿态纯数学
      LogFormatter.swift                元数据头、36 列数据行、页脚、数字格式化
      GnssLogWriter.swift               UTF-8 文件写入、逐行同步、收尾
      RecordingsRepository.swift        TujiRecords 目录、文件名、列表、删除
      TrajectoryFileParser.swift        历史 TXT 解析、抽稀、时间提取
      TrackTimeline.swift               时间→点映射、累计距离
      TrackingEngine.swift              CoreLocation/CoreMotion、权限、记录调度、文件、历史回放
    UI/
      ContentView.swift                 主界面、响应式布局、弹窗协调
      MapCardView.swift                 地图卡片与悬浮控件
      MapWebView.swift                  WKWebView 宿主与 TujiNative 注入
      MapBridge.swift                   原生↔高德 JS 命令队列与状态
      RecordCardView.swift              记录控制卡片
      GnssCardView.swift                GNSS 数据卡片
      ImuCardView.swift / AttitudeDialView.swift  IMU 卡片与姿态仪
      TimelineCardView.swift            历史轨迹时间轴与悬浮气泡滑块
      IntervalPickerSheet.swift         保存间隔滚轮
      SavedSheetView.swift              保存成功、分享、导出
      RecordingsSheetView.swift         记录文件列表、分享、导出、删除
      SupportViews.swift                卡片/按钮/文件文档/分享等复用组件
    Resources/
      map.html                          高德 JS 页面（复用 Android 版，无个人 Key）
      Assets.xcassets/                  AppIcon、AccentColor、LaunchBackground
      PrivacyInfo.xcprivacy             隐私清单：UserDefaults/FileTimestamp/SystemBootTime
  TuJiTests/
    CoordinateConverterTests.swift
    AttitudeCalculatorTests.swift
    LogFormatterTests.swift
    TrackParsingTests.swift
    RecordIntervalTests.swift
  tools/
    generate_xcodeproj.py               可重复生成工程文件（无需第三方依赖）
    generate_app_icon.py                生成 1024px 无透明通道图标
    build_ipa.sh                        macOS 上归档、测试、导出签名/未签名 IPA
```

## 实现说明

### 采集与显示

- 引擎在 `ProcessInfo.processInfo.systemUptime` 单调时钟上计算 GNSS/IMU 年龄和记录时长，避免系统时间调整影响“多久前更新”和 `elapsed_ms`。
- CoreLocation 使用最佳精度、无距离过滤、`pausesLocationUpdatesAutomatically=false`；批量回调中选取时间最新且不超过 5 秒、水平精度有效、坐标可绘制的定位，并拒绝时间不晚于当前定位的重复/乱序点。收到后再更新引擎状态并按需写入 TXT。地图桥接对位置和轨迹更新另行合帧，避免高频重绘阻塞主线程。
- CoreMotion `deviceMotion` 以 50 Hz 更新，姿态计算和 TXT 快照保持该采样率，但 SwiftUI 发布由 10 Hz 的 `onTick()` 统一完成，避免 50 Hz 回调反复刷新整页界面；`xMagneticNorthZVertical` 参考系下四元数按 `q_ENU = q_z(+90°) ⊗ q_CoreMotion` 转换，再得到俯仰/横滚/航向。若设备不支持该参考系，则回退为加速度计+磁力计并记录 `imu_source=accel_magnetometer`；回退时两个源都必须不超过 500 ms 未更新，否则不使用过期源重新生成姿态。原始 accel/gyro 也各自按最近 1.5 秒更新判断是否写入。
- TXT 每行直接 `write` 到文件描述符，但只在 `finish`/`close` 时调用 `synchronize()`；定时器只负责决定何时取最新快照，因此显示频率（随传感器）与保存频率（0.2–10 秒）相互独立。保存完成后才重新读取单调时钟计算下一次到期，慢 I/O 不会触发连续补写。
- 记录中修改间隔时以修改时刻重新计算下一次写入时间；`nextLogUptime = 当前单调时间 + 新间隔`。

### 地图与界面流畅度

- 实时轨迹线只保留最新 10 个定位点，超过后丢弃最旧点；完整数据仍按保存间隔写入 TXT，历史轨迹回放不受此显示上限影响。
- 原生到 JavaScript 的位置更新最多 10 Hz，轨迹 `setPath` 最多 4 Hz；同一时间段内只发送最新快照。地图页未就绪时待执行队列最多保留 60 条，超出丢弃最旧指令；实时位置和轨迹按类型覆盖，不会在页面就绪时集中回放旧更新。
- 定位标记改为静态半透明光晕，移除了无限循环 CSS 动画；相同位置不重复居中，航向未变化不重设角度，精度变化小于 0.05 m 不重设精度圆半径。退出历史轨迹时若已有实时 marker，会恢复 `follow=true`、居中当前定位并通知原生端，而不是停留在历史视野。
- `@Published` 的 GNSS/IMU 状态仅在值变化时发布；IMU 仍以 50 Hz 采样，但界面上的角度、年龄和卡片文字以 10 Hz 刷新。

### 权限与记录可靠性

- `locationPermission` 表示系统已授权且不是“大致位置”；另用 `locationServicesEnabled` 表示系统定位总开关。界面文案据此区分“未授权定位”和“定位已关闭”。
- 用户点“开始记录”时会记住这个意图；如果此时弹出授权/精确位置提示，成功获得精确位置后会自动继续开始记录。点“取消”后清除意图。
- CoreLocation 可能批量/缓存投递旧定位，引擎只接受时间距当前不超过 5 秒（允许未来 1 秒以内）、水平精度有效、坐标可绘制且时间晚于上一条已接受定位的点；年龄和有效窗口从收到新定位的单调时刻起算。
- 记录中定位权限失效时会先结束并保存 TXT，避免留下无定位却持续增长的无效文件；这一点与 Android 版在权限仍可用时继续写空 GNSS 行略有不同。

### 界面细节

- 地图卡片不放进 ScrollView，iPhone 上固定地图高度 300pt，下方内容独立滚动；iPad 根据横竖屏切换：竖屏地图通栏且高度根据可用高度计算，记录卡片在下，GNSS 与 IMU 并排；横屏地图在左栏并撑满可用高度，记录/GNSS/IMU 卡片在右栏滚动。这样不会再出现旧版 iPad 竖屏底部大面积空白。
- 地图状态胶囊只在“未授权/定位关闭/尚无有效定位”时显示；有有效 GNSS 后隐藏，`+ / −` 上移到左上角。
- 记录中记录卡片边框变为强调橙红，状态文字使用强调深橙红，按钮变为“停止并保存”。
- 历史模式下，记录卡片的“加载轨迹”变为“退出轨迹”；点击文件、开始新记录、点击“退出轨迹”或点击地图“回到位置”都会结束历史模式、恢复实时轨迹线并重新自动跟随当前定位。
- 时间轴滑块是一个自定义拖拽视图，时间气泡固定在滑块上方并做左右边界夹取，避免在轨迹首尾时超出卡片。
- 保存间隔弹窗把选择值保存在局部 `@State`，不再观察 `TrackingEngine`；引擎只接收选择结果，不再反向触发滚轮重建。原生 `UIPickerView` 仅在选中行与当前值不同时才调用 `selectRow`，因此跨多行滚动时不会被 SwiftUI 刷新拉回。
- 主布局使用 `AnyLayout` 在竖屏 `VStackLayout` 与横屏 `HStackLayout` 之间切换，`MapCardView` 始终是 `mapColumn` 的第一个子视图；`MapBridge.detach(_:)` 会校验被拆卸的 `WKWebView` 是否仍是当前实例，旧页面的延迟回调不会清空新地图的桥接引用。

## 权限与隐私

`Info.plist` 中声明的用途：

- `NSLocationWhenInUseUsageDescription` / `NSLocationAlwaysAndWhenInUseUsageDescription`：地图显示、WGS84 位置与轨迹记录，以及记录期间后台继续接收定位。
- `NSLocationTemporaryUsageDescriptionDictionary["Tracking"]`：用户只授予“大致位置”时，请求临时切换为精确位置。
- `NSMotionUsageDescription`：加速度计、陀螺仪和磁力计用于姿态记录。
- `UIBackgroundModes = location`：记录期间后台位置更新。
- `UIFileSharingEnabled` / `LSSupportsOpeningDocumentsInPlace`：让用户在“文件”App 中查看/拷贝 App 的 `Documents/TujiRecords`。
- `NSAppTransportSecurity → NSAllowsArbitraryLoadsInWebContent = YES`：只允许地图 WKWebView 内加载第三方地图资源；原生网络请求不使用该例外。

App 不集成统计、广告或登录；记录的 TXT 保存在本机 App 沙盒，只有用户主动分享/导出时才离开设备。地图页面会向高德请求脚本和瓦片，这会暴露常规网络请求信息（如 IP）；高德 JS SDK 自身可能产生的遥测/上报以其隐私政策为准。上架前请根据自己的发布地区准备隐私政策，并在 App Store Connect 的隐私问卷中如实填写定位（精确位置）和网络使用情况。

`TuJi/Resources/PrivacyInfo.xcprivacy` 已声明本 App 使用的必要原因 API：

- UserDefaults：`CA92.1`（读写本 App 自己的保存间隔设置）；
- FileTimestamp：`C617.1`（读取本 App 容器内 TXT 的修改时间和大小）；
- SystemBootTime：`35F9.1`（用单调时钟计算记录时长和数据年龄）。

## 上架/分发前建议

1. 在 Xcode 中用真机完成一次回归：权限弹窗、大致位置拦截、地图加载、标准/卫星切换、拖动暂停跟随、回到位置不改缩放、时间轴拖动与距离、保存间隔滚轮、0.2 秒高频记录、锁屏 1–2 分钟后台记录、分享/导出/删除、从“文件”导入 Android 版生成的 TXT、从本 App 导出的 TXT 导回 Android 版加载。
2. 用不同设备方向核对 `pitch / roll / yaw` 符号与 Android 版说明一致：顶部抬起 pitch 正、左侧抬起 roll 正、顶部朝东 yaw≈90°、真北条件下界面显示“真北”。
3. 确认高德页面在 WKWebView 中加载稳定，必要时换成自己的 Web 端 Key 并遵守高德服务条款。
4. 在真机低电量、锁屏、切换飞行模式、关闭定位、改成大致位置、收回通知权限等场景确认保存结果与结束原因。
5. 如要发布到 App Store，设置正式 Team、Bundle ID、版本号、隐私政策 URL，并补充 App Store Connect 的隐私问卷和截屏；当前工程没有附带 IPA 或上架材料。

## 已做的静态验证

| 检查 | 结果 |
| --- | --- |
| Swift 语法解析（tree-sitter Swift） | 31/31 个 Swift 文件无语法错误节点 |
| `project.pbxproj` | `pbxproj` 解析成功，target：`TuJi`、`TuJiTests` |
| App Scheme | `TuJi.xcscheme` XML 可解析，含 Build / Test / Launch / Profile / Analyze / Archive |
| `Info.plist` / `PrivacyInfo.xcprivacy` | plistlib 解析成功；后台模式为 `location`，权限/ATS/文件共享键齐全 |
| 资源 | `Assets.xcassets` 的 JSON 均有效；AppIcon 为 1024×1024 RGB PNG（无 alpha） |
| 纯逻辑编译 + 测试 | 10 个纯逻辑源文件在 Swift 6.1（Linux）下编译通过；32 项 XCTest 全部通过（0 失败，0 警告） |
| IPA 打包脚本 | `bash -n` 语法检查通过；Linux 下会按设计提示“必须在 macOS 上运行” |
| GitHub Actions 工作流 | YAML 可解析；Linux 检查作业成功；macOS 运行器在 2026-12-31 因 GitHub 容量不足持续排队并被取消，未产出 IPA |
| iOS Release 归档编译（Codemagic / Xcode 27.2） | **成功**：arm64 Release archive；最新提交 `51be630`（版本 `1.0.1`、build 2）编译成功并生成 IPA |
| IPA 文件 | **已生成**：最新版 Codemagic 产物 `TuJi-iOS-unsigned.ipa`（379.57 KB）；本机下载于 `C:\Users\ianzh\Downloads\TuJi-iOS-unsigned.ipa`（388,680 字节，SHA-256 `FA94B85E0E8C91B6865F13499024D3A834977235F1C445417FA469C40B3537E0`，MD5 `7596c5cd90562d83efcce25b9913d138`），未提交进仓库 |
| iOS 模拟器 XCTest | 未执行（Codemagic 工作流为构建 IPA 设置了 `SKIP_TESTS=1`） |
| iPad 真机安装 | **成功**：Sideloadly v0.80 用免费 Apple ID 将 `1.0.1` build 2 写入 iPad（iPadOS 17.7.12）；记录时间为 2027-01-01 07:07:51，bundle `com.lanting.tuji.<TeamID>`，无错误；免费签名重新计算 7 天有效期 |
| iPad 功能运行回归 | 尚未完成：地图、GNSS/IMU、后台记录、权限和文件功能仍需在 iPad 上逐项确认 |

因此，这个文件夹现在包含“已通过云端 Xcode 编译、已生成 IPA 并安装到一台 iPad 的工程”。Xcode 模拟器测试和真机功能回归仍建议补做；它们不影响已经确认的 TXT 格式、逻辑测试和构建结果。
