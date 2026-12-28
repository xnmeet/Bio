<div align="center">

<a href="https://github.com/xnmeet/Bio">
  <img src="Resources/Brand/BioAppIcon.png" alt="Bio 应用图标" width="116" height="116" />
</a>

# Bio

**Mac 的极简生命体征看板 · Live Vitals for macOS**

纯原生 **Swift 6 + AppKit + CoreGraphics + Metal** 打造的 macOS 菜单栏系统资源监控应用，融合 **Apple 液态玻璃**、**Nothing OS 3.0 点阵工业美学** 与可交互 **3D 极地白熊吉祥物（Kuma）**。

<p>
  <a href="https://github.com/xnmeet/Bio/releases/latest"><code>最新版本</code></a>
  <a href="https://www.apple.com/macos/"><code>macOS 14+</code></a>
  <a href="https://www.apple.com/mac/"><code>Apple Silicon · arm64</code></a>
  <a href="https://swift.org/"><code>Swift 6</code></a>
  <a href="#仓库架构"><code>原生监控</code></a>
  <a href="LICENSE"><code>MIT</code></a>
</p>

<p>
  <a href="README.md">English</a> · <strong>简体中文</strong>
  &nbsp;·&nbsp;
  <a href="https://github.com/xnmeet/Bio/releases">全部版本</a> · <a href="https://github.com/xnmeet/Bio/stargazers">GitHub 星标</a>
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
  <img src="docs/assets/bio_hero_preview.png" alt="Bio 深浅色界面预览，Kuma 分别处于冲刺和降温状态" width="840" />
</p>

## 为什么做 Bio？

**Bio** 取自 *Biometrics / Vitality（生命体征）*——把 CPU 负载视作脉搏、内存占用视作呼吸、机身热量视作体温，以克制、低干扰的仪器级菜单栏浮窗呈现，**零敏感隐私权限弹窗**，同时把后台资源开销压到近乎为零。

- **原生监控**基于 **AppKit**、**CoreGraphics**、**Metal**、**GCD** 与 **Darwin / Mach / IOKit** 系统底层接口直读实现。无需「辅助功能」「输入监控」「屏幕录制」或「完全磁盘访问权限」，无 SwiftUI / SceneKit / Electron 开销。
- **Nothing OS 3.0 × Apple 液态玻璃**：
  - **5×7 真圆形 LED 点阵 CPU 主卡**：搭配 16 柱信号红点 **Peak-Hold 峰值驻留**趋势条；
  - **可交互白熊 Kuma** 随负载切换悠闲、专注、冲刺、偏热四种状态。Metal 为每种睁眼状态生成一次眨眼帧，Core Animation 负责点击回弹和拖动。鼠标掠过面板时，小熊保持静止。
  - **Hardware** 显示 GPU 负载、网速和已挂载磁盘的可用空间。每块磁盘的 40 格刻度环显示已用百分比，指针随用量变化移动，并遵循 macOS 的「减弱动态效果」设置。启动盘带有 **BOOT** 标记。超过两块盘时，点击箭头翻页，或点击页码按盘名跳转。共享同一 APFS 容器的卷只计一次。
  - **Device** 显示 USB 外设、默认音频输出与输入，以及其他可用的音频设备。Bio 仅读取设备信息，不录音。
  - **自适应深浅外观**：支持「跟随系统 / 浅色瓷白 / 深色碳黑」与 3 套信号配色（Nothing 红点 / 极光钴蓝 / 纯白极简）。
- **极致低开销工程设计**：
  - 主采样器在后台串行队列中运行。仅在显示 **Hardware** 时扫描多盘信息，仅在显示 **Device** 时读取 USB 和音频设备列表。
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

### 应用更新

使用 1.0.3 或更早版本的用户需手动安装一次新版。从 1.0.4 开始，Bio 每天向 GitHub 检查一次更新，由你决定是否下载和安装。打开 **Settings → Updates…** 或右键点按菜单栏图标，可手动检查或关闭 **Check Daily for Updates**。

正式版通过 [Sparkle](https://sparkle-project.org/) 更新。检查时不会上传监控数据或进程名称。默认使用临时签名的本地构建不包含更新器。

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

# （可选）生成 Retina 视觉定制 DMG 安装包（dist/Bio-x.y.z-arm64.dmg）
./scripts/build-dmg.sh

# 4. 在菜单栏启动 Bio
open dist/Bio.app
```

### 发布已公证的安装包

1. 在 `scripts/build-app.sh` 递增版本号和构建号。使用已有 Developer ID Application 证书、Sparkle 私钥和公证配置的发布 Mac。更新密钥保存在钥匙串的 `com.bio.monitor` 账户中，请在仓库外安全备份。派生项目需配置自己的应用标识、更新地址和[签名密钥](https://sparkle-project.org/documentation/)。
2. 设置 `CODESIGN_IDENTITY` 和 `NOTARY_PROFILE`，如有纯文本更新说明，将其绝对路径写入 `BIO_RELEASE_NOTES`，再运行 `./scripts/release.sh`。若 `dist/` 中的应用和 DMG 已公证并附加票据，运行 `./scripts/release.sh --from-notarized`。
3. 将 `dist/` 中的 DMG、ZIP、`appcast.xml` 和 `SHA256SUMS.txt` 一起上传至标签为 `v<版本号>` 的 GitHub Release 草稿。核对附件后再发布并标为 Latest。Bio 使用[最新版本的签名清单](https://github.com/xnmeet/Bio/releases/latest/download/appcast.xml)。修改 XML 或替换 ZIP 需要重新签署清单。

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
│   │   ├── Shaders/              # SpatialKuma.metal（眨眼帧生成）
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
    ├── build-dmg.sh              # Retina 定制 DMG 安装器渲染与打包脚本
    └── release.sh                # 公证、验证安装包并生成 ZIP 和 SHA-256 校验文件
```

## 参与贡献

欢迎提交 Issue 与 Pull Request！在开始贡献前，请先阅读 **[贡献指南（简体中文）](CONTRIBUTING.zh-CN.md)** 或 **[Contributing Guide (English)](CONTRIBUTING.md)**。

## 开源协议

本项目基于 **[MIT License](LICENSE)** 开源，可自由使用、修改与分发。
