# 迹尺 (TrackRuler) — iOS 原生锁屏轨迹记录与两点区间测距 App

**迹尺 (TrackRuler)** 是一款专为 **iPhone（iOS 17+）** 打造的原生 GPS 轨迹记录与路线分析应用。无需账号、数据纯本地存储，支持**锁屏与后台持续高精度记录**，核心亮点是在地图上任意点击路线的两个点（A / B），实时计算并高亮显示该段路线的精确距离、直线距离、耗时、配速/速度与海拔升降。

---

## 核心功能一览

1. **锁屏后台高精度记录（CoreLocation 原生后台模式）**
   - 配置 `UIBackgroundModes: location`、`allowsBackgroundLocationUpdates = true`、`pausesLocationUpdatesAutomatically = false` 与蓝色后台定位指示条，锁屏放口袋或切换其他应用也能稳定持续记录。
   - **抗漂移滤波 + 自动暂停**：丢弃弱信号点（可切换 ±15m / ±25m / ±40m）、动态过滤原地抖动、剔除异常跳点；静止自动暂停，移动自动恢复。
   - **防崩溃实时落盘**：每新增一个定位点即刻写入本地断点日志（`ActiveTripJournal`），即使极端情况闪退或没电重启也能一键恢复。
   - **内置「模拟出行测试」**：坐在室内也能一键回放模拟移动，测试实时记录与打点。

2. **两点区间测距尺（核心交互）**
   - 在轨迹详情页（以及记录中暂停时）开启「两点测距」：
     - **智能吸附**：点击路线附近自动吸附到折线最近投影点，依次生成 **A 点（蓝）** 和 **B 点（橙）**；后续点击自动微调更近的一端。
     - **多种微调方式**：支持地图上长按拖动 A/B 锚点，或使用下方 **A/B 双滑块**丝滑调节区间。
     - **高亮对比**：A→B 段高亮加粗，其余路段半透明淡化，同时用橙色虚线绘出两点直线连线。
     - **实时数据卡**：同步展示**沿线实际路程（精确到米）**、**两点直线距离**、**区间耗时**、**平均配速/时速**、**累计爬升/下降**。

3. **详细路线地图与分析**
   - 原生 MapKit（中国大陆底层直接对接高德路网，无需额外 API Key，路线无偏移），支持切换 **标准 / 卫星 / 混合** 底图。
   - 支持 **速度热力渐变（绿→黄→红）** 与 **纯色路线** 切换，自动标注起终点与 **500m / 1km / 5km** 里程碑。
   - **途中打点标记**：随时记录位置备注与相册照片。
   - **速度 / 海拔交互曲线（Swift Charts）**：手指滑动曲线时地图同步显示游标点。
   - **一生足迹总览**：将所有历史轨迹叠加在一张地图上展示，点击任意路线直达详情。
   - **GPX 1.1 导入导出 & 高清路线海报**：一键导出/导入标准 `.gpx` 文件，或生成 1080×1440 高清路线海报保存相册。
   - 首次打开自动预置 2 条示例轨迹（西湖环湖晨跑、浦东滨江骑行），零等待直接体验全部功能。

---

## 没有 Mac？在 Windows 上免费打包并安装到 iPhone

本项目已内置 **XcodeGen（`project.yml`）** 与 **GitHub Actions 云端自动编译脚本（`.github/workflows/build-ipa.yml`）**，全程无需 Mac 电脑：

### 第一步：推送代码到 GitHub 自动生成 `.ipa`

1. 在 [GitHub](https://github.com) 新建一个仓库（公开或私有均可，例如 `TrackRuler`）。
2. 在 Windows PowerShell 中进入项目目录并推送代码：
   ```powershell
   cd C:\Users\t\.gemini\antigravity\scratch\TrackRuler
   git init
   git add .
   git commit -m "Initial TrackRuler iOS app"
   git branch -M main
   git remote add origin https://github.com/你的用户名/TrackRuler.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库顶部的 **Actions** 标签页，会看到 **Build iOS IPA** 正在云端 Mac 上自动编译（约 2～4 分钟）。
4. 编译出现绿色对勾后，点进去在页面底部 **Artifacts** 下载 **`TrackRuler-iOS-IPA`**，解压得到 **`TrackRuler-unsigned.ipa`**。

### 第二步：在 Windows 上安装 `.ipa` 到 iPhone（免费自签）

推荐使用 **Sideloadly**（操作最简单）或 **SideStore**（支持手机连 Wi-Fi 一键续签）：

1. 在 Windows 下载并安装 **iTunes**（需从苹果官网下载传统桌面版，非微软商店版）和 **iCloud**，以及 **[Sideloadly](https://sideloadly.io/)**。
2. 用数据线将 iPhone 连接 Windows 电脑，在手机上点「信任此电脑」。
3. 打开 Sideloadly：
   - 将下载的 `TrackRuler-unsigned.ipa` 拖进 IPA 框中；
   - 输入你的普通 Apple ID；
   - 点击 **Start**，按提示输入密码和双重验证码，等待约 30 秒即可安装完成。
4. 在 iPhone 上信任开发者证书：
   - 打开 **设置 → 通用 → VPN 与设备管理** → 点你的 Apple ID → 点「信任」。
   - 如果是 iOS 16+ 首次自签，需在 **设置 → 隐私与安全性 → 开发者模式** 中开启开发者模式并重启一次手机。

> **说明**：使用免费 Apple ID 自签名的应用，苹果限制每 **7 天**需重新签名续期（重装覆盖不会丢失本地轨迹数据；若改用 **SideStore** 可直接在手机上连 Wi-Fi 一键续签，无需再连电脑）。如果你有苹果开发者账号（\$99/年），可直接用 Xcode / TestFlight 签名，永久不过期。

### 第三步：开启锁屏定位权限（重要）

首次打开 **迹尺** 后，建议在 iPhone 上前往：
**设置 → 隐私与安全性 → 定位服务 → 迹尺**
- 选择 **「始终」**
- 开启 **「精确位置」**

之后点击「开始记录轨迹」，状态栏出现蓝色定位标识，即可放心锁屏放入口袋。

---

## 目录结构

```text
TrackRuler/
├── .github/workflows/build-ipa.yml   # GitHub Actions 云端 Mac 自动编译 .ipa
├── project.yml                       # XcodeGen 工程描述文件
├── Config/Info.plist                 # 后台定位权限、相册权限、GPX 类型声明
├── Resources/Assets.xcassets/        # 1024x1024 应用图标与主题色
└── Sources/
    ├── App/                          # 入口与三 Tab 主框架
    ├── Models/                       # 出行模式、轨迹/标记/锚点模型、SwiftData 存储
    ├── Services/                     # 锁屏后台定位、GPS 抗漂移滤波、测距算法、GPX 编解码、海报生成、断点恢复、示例数据
    ├── Map/                          # 自定义 MapKit 路线渲染器、A/B 吸附与拖动、一生足迹多轨迹地图
    └── Views/                        # 记录页、详情与两点测距页、历史列表、足迹总览、双滑块、Swift Charts 曲线
```
