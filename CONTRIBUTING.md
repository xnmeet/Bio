# Contributing to Bio

**English** · [简体中文](CONTRIBUTING.zh-CN.md)

Thank you for your interest in contributing to **Bio**! Whether you are fixing a subtle hardware collector edge case, refining CoreGraphics micro-craft, improving the 3D Kuma mascot, or polishing documentation, your help is genuinely appreciated.

---

## Ways to Contribute

- **Bug Reports**: Use the [Bug Report template](.github/ISSUE_TEMPLATE/bug_report.md) and include `--snapshot` output or screenshots when relevant.
- **Feature Proposals**: Open a [Feature Request](.github/ISSUE_TEMPLATE/feature_request.md) before writing large changes so we can align on visual restraint and performance impact.
- **Code & Telemetry**: Improve Darwin/Mach/IOKit hardware accuracy across different Apple Silicon & Intel Macs, add unit tests, or refine AppKit/CoreGraphics/Metal rendering.
- **3D & Brand Assets**: Enhance the open-source Blender source scene under `Assets/Blender/` or help keep dark/light visual craft razor-sharp.
- **Documentation**: Keep `README.md` / `README.zh-CN.md` and `CONTRIBUTING.md` / `CONTRIBUTING.zh-CN.md` accurate and in sync.

---

## Local Development Setup

### Prerequisites

- **macOS 14.0+**
- **Xcode 16+ / Swift 6.0** command-line tools (`swift --version`)
- *(Optional)* **Blender 5.x** if you plan to edit `Assets/Blender/kuma_mascot.blend` or regenerate 3D exports

### Common Commands

```bash
# Run all Swift Testing unit & hardware smoke tests
swift test

# Fast debug build
swift build

# Build production Release bundle (dist/Bio.app) with S3-B AppIcon.icns & precompiled Metal library
./scripts/build-app.sh

# Run headless stress test (verifies CPU, memory footprint, and 0pt panel geometry drift)
./dist/Bio.app/Contents/MacOS/Bio --stress-test

# Render Dark/Light HUD and Status Bar preview snapshots locally
./dist/Bio.app/Contents/MacOS/Bio --render-preview ./scratch/previews
```

---

## Core Engineering & Design Invariants

Bio's identity rests on **extreme visual restraint** and **near-zero system overhead**. Please preserve these principles in every PR:

1. **Zero Runtime Dependencies**: Keep `Package.swift` free of external runtime packages. Rely strictly on macOS system frameworks (`AppKit`, `CoreGraphics`, `QuartzCore`, `Metal`, `IOKit`, `ServiceManagement`).
2. **Pure AppKit + CoreGraphics + Metal**: Do not introduce SwiftUI hosting views or SceneKit inside the live HUD — `CPURenderedView` intentionally rasterizes 2× canvases directly into `layer.contents` to avoid compositor memory bloat.
3. **Strict Resource Budgets**:
   - Keep telemetry collection on the single `.utility` serial GCD queue and single `DispatchSourceTimer`.
   - Avoid spawning background shell subprocesses on every tick (`ProcessCollector` should remain throttled and off the main thread).
   - Verify with `--stress-test` that idle background CPU stays near `0.0%–0.2%`, open panel CPU stays `< 1%`, and Home ↔ Settings maintains `0.00 pt` geometry drift at `316 × 388 pt`.
4. **Visual Craft & Accessibility**:
   - Every interactive control inside the non-activating floating panel must support first-click activation (`acceptsFirstMouse -> true`).
   - Verify every UI change in both **Dark Carbon** and **Light Chalk** modes (`--render-preview`).
5. **Clean Repository Hygiene**:
   - Never hardcode local machine paths (e.g., `/Users/...`) in Swift or Python scripts; resolve development paths relative to `#filePath` or `__file__`.
   - Never commit `.build/`, `dist/`, `.DS_Store`, or Blender autosave backups (`*.blend1`).

---

## Commit & Pull Request Guidelines

- **Branching**: Create focused branches from `main` (e.g., `fix/gpu-collector-m4`, `feat/network-peak-indicator`).
- **Commit Messages**: Follow [Conventional Commits](https://www.conventionalcommits.org/):
  - `feat:` new feature or chart capability
  - `fix:` bug fix or edge-case handling
  - `perf:` CPU, memory, or rendering optimization
  - `refactor:` code structure cleanup without behavior change
  - `test:` unit or hardware collector tests
  - `docs:` documentation updates (please update both EN and ZH-CN docs when applicable)
- **Before Opening a PR**:
  1. Run `swift test` and ensure all tests pass.
  2. Run `./scripts/build-app.sh` and verify `dist/Bio.app` builds and passes codesign verification.
  3. Run `./dist/Bio.app/Contents/MacOS/Bio --stress-test` for UI/engine changes.
  4. Attach before/after screenshots for visual changes.

---

## Licensing

By contributing to **Bio**, you agree that your contributions will be licensed under the project's **[MIT License](LICENSE)**.
