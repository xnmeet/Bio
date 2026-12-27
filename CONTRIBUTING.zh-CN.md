# Bio 贡献指南

[English](CONTRIBUTING.md) · **简体中文**

感谢你关注并愿意参与 **Bio** 的开源共建！无论是修复硬件采集边界问题、打磨 CoreGraphics 视觉微细节、改进 3D 白熊 Kuma 资产，还是完善中英文文档，我们都非常欢迎。

---

## 参与方式

- **反馈问题**：请使用 [Bug Report 模板](.github/ISSUE_TEMPLATE/bug_report.md)，尽可能附上 `--snapshot` 诊断输出或界面截图。
- **功能建议**：在着手大型改动前，建议先提交 [Feature Request](.github/ISSUE_TEMPLATE/feature_request.md)，一起对齐极简视觉语言与性能开销。
- **代码与采集器**：完善不同 Apple Silicon / Intel 机型上的 Darwin/Mach/IOKit 指标精度、补充单元测试，或优化 AppKit / CoreGraphics / Metal 渲染表现。
- **3D 与品牌资产**：改进 `Assets/Blender/` 下的开源 3D 白熊工程，或打磨深浅双色视觉细节。
- **双语文档**：保持 `README.md` / `README.zh-CN.md` 以及 `CONTRIBUTING.md` / `CONTRIBUTING.zh-CN.md` 同步清晰。

---

## 本地开发环境

### 环境要求

- **macOS 14.0** 及以上
- **Xcode 16+ / Swift 6.0** 命令行工具（可通过 `swift --version` 检查）
- *（可选）* 如需修改 `Assets/Blender/kuma_mascot.blend` 或重新导出 3D 资产，需安装 **Blender 5.x**

### 常用开发命令

```bash
# 运行全部 Swift Testing 单元测试与实机硬件冒烟测试
swift test

# 快速 Debug 编译
swift build

# Release 编译、原生生成 S3-B AppIcon.icns、预编译 Metal 着色器并签名打包 dist/Bio.app
./scripts/build-app.sh

# 运行自动化压测（验证 CPU/内存占用与 0pt 高度零漂移）
./dist/Bio.app/Contents/MacOS/Bio --stress-test

# 离线导出深/浅色看板与状态栏预览图以便视觉核验
./dist/Bio.app/Contents/MacOS/Bio --render-preview ./scratch/previews
```

---

## 核心工程与设计红线

Bio 的核心竞争力在于 **极致克制的视觉审美** 与 **近乎为零的系统开销**。提交 PR 时请务必遵守以下原则：

1. **零第三方运行时依赖**：`Package.swift` 保持纯净，仅链接 macOS 原生系统框架（`AppKit`、`CoreGraphics`、`QuartzCore`、`Metal`、`IOKit`、`ServiceManagement`）。
2. **纯 AppKit + CoreGraphics + Metal**：请勿在常驻面板中引入 SwiftUI 托管视图或 SceneKit；项目刻意采用 `CPURenderedView` 2× 光栅化直写 `layer.contents`，以避免系统离屏渲染导致的高额显存/内存膨胀。
3. **严格性能预算**：
   - 所有采集统一调度在单个 `.utility` 串行 GCD 队列与单个 `DispatchSourceTimer` 上；
   - 避免在高频 tick 中反复拉起外部子进程（`ProcessCollector` 保持按需节流且绝不阻塞主线程）；
   - 改动引擎或视图后请用 `--stress-test` 验证：后台待机 CPU 接近 `0.0%–0.2%`、展开态 `< 1%`，首页与设置页切换锁定 **`316 × 388 pt`**（`0.00 pt` 高度漂移）。
4. **视觉工艺与交互细节**：
   - 非激活悬浮面板内的所有可交互控件必须支持首击直通（`acceptsFirstMouse -> true`）；
   - 所有 UI 改动均需通过 `--render-preview` 同时核验 **深邃碳黑（Dark）** 与 **瓷白浅色（Light）** 对比度。
5. **仓库整洁规范**：
   - 切勿在 Swift 或 Python 脚本中硬编码个人本机路径（如 `/Users/...`），开发态路径统一基于 `#filePath` 或 `__file__` 相对解析；
   - 切勿提交 `.build/`、`dist/`、`.DS_Store` 或 Blender 自动备份文件（`*.blend1`）。

---

## 提交规范与 PR 流程

- **分支命名**：从 `main` 拉出职责单一的功能/修复分支（如 `fix/gpu-collector-m4`、`feat/network-peak-indicator`）。
- **Commit 规范**：遵循 [Conventional Commits](https://www.conventionalcommits.org/)：
  - `feat:` 新增功能或图表能力
  - `fix:` 缺陷修复或边界兼容
  - `perf:` CPU、内存或渲染性能优化
  - `refactor:` 不改变行为的代码重构
  - `test:` 单元测试或采集器测试
  - `docs:` 文档更新（涉及对外说明时请尽量同步更新中英文版本）
- **提交 PR 前自检**：
  1. 运行 `swift test` 且全部通过；
  2. 运行 `./scripts/build-app.sh` 确保 `dist/Bio.app` 打包与签名无误；
  3. 涉及界面或引擎改动时运行 `./dist/Bio.app/Contents/MacOS/Bio --stress-test` 验证无回归；
  4. 涉及界面改动请在 PR 中附上前后对比截图。

---

## 开源许可说明

向 **Bio** 提交贡献即表示你同意将所提交的代码与资产按照本项目的 **[MIT License](LICENSE)** 开源发布。
