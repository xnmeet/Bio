<div align="center">

<a href="https://github.com/xnmeet/Bio">
  <img src="Resources/Brand/BioAppIcon.png" alt="Bio 应用图标" width="116" height="116" />
</a>

# Bio

**Mac 的极简生命体征看板 · Live Vitals for macOS**

纯原生 **Swift 6 + AppKit + CoreGraphics + Metal** 打造的 macOS 菜单栏系统资源监控应用，融合 **Apple 液态玻璃**、**Nothing OS 3.0 点阵工业美学** 与可交互 **3D 极地白熊吉祥物（Kuma）**。

<p>
  <a href="https://github.com/xnmeet/Bio/releases/latest">
    <img src="https://img.shields.io/github/v/release/xnmeet/Bio?style=flat-square&color=D71921&label=Release" alt="最新版本" />
  </a>
  <a href="https://github.com/xnmeet/Bio/releases">
    <img src="https://img.shields.io/github/downloads/xnmeet/Bio/total?style=flat-square&color=111318&label=Downloads" alt="下载量" />
  </a>
  <a href="https://github.com/xnmeet/Bio/stargazers">
    <img src="https://img.shields.io/github/stars/xnmeet/Bio?style=flat-square&color=111318" alt="GitHub Stars" />
  </a>
  <a href="https://www.apple.com/macos/">
    <img src="https://img.shields.io/badge/macOS-14.0%2B-111318?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  </a>
  <a href="https://www.apple.com/mac/">
    <img src="https://img.shields.io/badge/Apple_Silicon-arm64-111318?style=flat-square&logo=apple&logoColor=white" alt="Apple Silicon" />
  </a>
  <a href="https://swift.org/">
    <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
  </a>
  <a href="#仓库架构">
    <img src="https://img.shields.io/badge/Dependencies-Zero-111318?style=flat-square" alt="零第三方依赖" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-D71921?style=flat-square" alt="MIT 开源协议" />
  </a>
</p>

<p>
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

<p>
  <a href="https://github.com/xnmeet/Bio/releases/latest"><strong>⬇️ 下载 DMG 安装包</strong></a>
  &nbsp;·&nbsp;
  <a href="#为什么做-bio">✨ 核心特性</a>
  &nbsp;·&nbsp;
  <a href="#快速开始">⚡ 快速开始</a>
  &nbsp;·&nbsp;
  <a href="#仓库架构">🏗 仓库架构</a>
  &nbsp;·&nbsp;
  <a href="CONTRIBUTING.zh-CN.md">🤝 参与贡献</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/xnmeet/Bio/issues/new?template=bug_report.md">🐛 反馈问题</a>
</p>

</div>

---

<p align="center">
  <img src="docs/assets/bio_hero_preview.png" alt="Bio 深邃碳黑与瓷白浅色预览" width="840" />
</p>

## 为什么做 Bio？

**Bio** 取自 *Biometrics / Vitality（生命体征）*——把 CPU 负载视作脉搏、内存占用视作呼吸、机身热量视作体温，以克制、低干扰的仪器级菜单栏浮窗呈现，**零敏感隐私权限弹窗**，同时把后台资源开销压到近乎为零。

- **纯原生、零第三方依赖、零敏感权限**：完全基于 **AppKit**、**CoreGraphics**、**Metal**、**GCD** 与 **Darwin / Mach / IOKit** 系统底层接口直读实现。无需「辅助功能」「输入监控」「屏幕录制」或「完全磁盘访问权限」，无 SwiftUI / SceneKit / Electron 开销。
- **Nothing OS 3.0 × Apple 液态玻璃**：
  - **5×7 真圆形 LED 点阵 CPU 主卡**：搭配 16 柱信号红点 **Peak-Hold 峰值驻留**趋势条；
  - **可交互 3D 白熊 Kuma**：基于预编译 Metal 空间着色器（`SpatialKuma.metallib`），随负载实时切换 4 种状态（悠闲 / 专注 / 冲刺 / 偏热），支持鼠标跟随 3D 视差转向、点击 Q 弹反馈，外圈 3 段弧形 Glyph LED 实时映照 CPU / GPU / 内存；
  - **四类异构图表零重复**：28 点递进式内存圆环、12 核 Hi-Fi 红顶均衡器、GPU/SSD 分段硬件 LED 灯带 + 双色收发网速指示灯、支持鼠标悬停回溯的 60 秒点阵波形；
  - **自适应深浅外观**：支持「跟随系统 / 浅色瓷白 / 深色碳黑」与 3 套信号配色（Nothing 红点 / 极光钴蓝 / 纯白极简）。
- **极致低开销工程设计**：
  - 单 `.utility` 串行 GCD 队列 + 单 `DispatchSourceTimer` 统一调度采集；
  - 自研 `CPURenderedView` 2× 光栅化直写 `layer.contents`，规避系统离屏合成器的高额显存/内存膨胀；
  - 首页与设置页统一锁定 **`316 × 388 pt`** 同心几何布局（切换 `0.00 pt` 高度漂移），全量控件支持首击直通（`acceptsFirstMouse -> true`）。

## 菜单栏与偏好设置

<p align="center">
  <img src="docs/assets/bio_statusbar_preview.png" alt="Bio 菜单栏样式预览" width="540" />
</p>

内置 4 款原生单色 Template 菜单栏样式：与 App 图标同源的 **S3-B 负空间白熊轮廓**（眼神随系统负载实时变化）、极细单色波形、极简数字、紧凑双行堆叠，深浅色菜单栏自动清晰反色。

<details>
<summary>展开查看偏好设置界面截图</summary>
<br />
<p align="center">
  <img src="docs/assets/bio_settings_preview.png" alt="Bio 偏好设置界面" width="340" />
</p>
</details>

## 系统要求

- **macOS 14.0 (Sonoma)** 及以上（Apple Silicon `arm64`；在新版 macOS 上自动启用原生液态玻璃材质）
- 从源码构建需 **Xcode 16+ / Swift 6.0** 工具链

## 快速开始

### 方式一：直接下载 Release 安装包（推荐）

1. 前往 **[GitHub Releases](https://github.com/xnmeet/Bio/releases/latest)** 下载最新 **`Bio-x.y.z-arm64.dmg`**。
2. 双击打开 DMG，将 **`Bio.app`** 拖入 **`Applications`** 文件夹。
3. 从「应用程序」启动 **Bio**，图标即会出现在顶部菜单栏中。

### 方式二：从源码编译

```bash
# 1. 克隆仓库
git clone https://github.com/xnmeet/Bio.git
cd Bio

# 2. 运行单元测试与本机硬件采集冒烟测试
swift test

# 3. Release 编译、原生生成多分辨率 S3-B AppIcon.icns、
#    预编译 SpatialKuma.metallib 并签名打包 dist/Bio.app
./scripts/build-app.sh

# （可选）生成 Retina 视觉定制 DMG 安装包（dist/Bio-1.0.0-arm64.dmg）
./scripts/build-dmg.sh

# 4. 在菜单栏启动 Bio
open dist/Bio.app
```

> **Developer ID 正式签名**：执行 `./scripts/build-app.sh` 或 `./scripts/build-dmg.sh` 时传入 `CODESIGN_IDENTITY="Developer ID Application: ..."` 即可启用 Hardened Runtime 与安全时间戳正式签名。

### 内置诊断与无头验证命令

```bash
# 在终端输出一次本机实时硬件快照
./dist/Bio.app/Contents/MacOS/Bio --snapshot

# 运行纯 AppKit 自动化压测（核验 CPU/内存占用与零高度漂移）
./dist/Bio.app/Contents/MacOS/Bio --stress-test

# 离线导出深/浅色看板与菜单栏高清预览 PNG
./dist/Bio.app/Contents/MacOS/Bio --render-preview ./preview_out
```

## 仓库架构

```text
Bio/
├── Package.swift                 # Swift 6 清单（BioCore 核心库 + Bio 应用 + BioCoreTests 测试）
├── Sources/
│   ├── Bio/                      # 纯 AppKit + CoreGraphics + Metal 表现层
│   │   ├── App/                  # 应用入口、液态玻璃面板、安装路径引导、状态栏控制器与渲染器
│   │   ├── Shaders/              # SpatialKuma.metal（深度视差 + 微光影着色器）
│   │   ├── Theme/                # 深邃碳黑 / 瓷白浅色主题与 3 套信号配色
│   │   └── Views/                # 点阵图表、Metal 白熊视图、偏好设置、C1 矢量图标
│   └── BioCore/                  # 零依赖 macOS 硬件采集核心库
│       ├── Collectors/           # Mach/Darwin/IOKit 采集器（CPU/内存/GPU/磁盘/网络/温控/进程）
│       ├── Engine/               # 单队列 TelemetryEngine 与 UserDefaults 偏好管理
│       └── Models/               # SystemMetrics、RingBuffer、BearMoodState、格式化工具
├── Tests/
│   └── BioCoreTests/             # Swift Testing 单元测试与实机硬件冒烟测试
├── Resources/
│   ├── Brand/                    # S3-B 品牌图标 1024px PNG 与纯数学矢量 SVG
│   └── Mascot/                   # Kuma 四态影棚彩色图与深度/法线贴图
├── Assets/
│   └── Blender/                  # 开源 3D 白熊 Blender 源文件、构建脚本与 GLB 导出资产
├── docs/assets/                  # README 文档实景预览图
└── scripts/
    ├── build-app.sh              # 一键 Release 打包、S3-B .icns 矢量生成与签名脚本
    └── build-dmg.sh              # Retina 定制 DMG 安装器渲染与打包脚本
```

## 参与贡献

欢迎提交 Issue 与 Pull Request！在开始贡献前，请先阅读 **[贡献指南（简体中文）](CONTRIBUTING.zh-CN.md)** 或 **[Contributing Guide (English)](CONTRIBUTING.md)**。

## 开源协议

本项目基于 **[MIT License](LICENSE)** 开源，可自由使用、修改与分发。
