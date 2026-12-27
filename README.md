<div align="center">

<a href="https://github.com/xnmeet/Bio">
  <img src="Resources/Brand/BioAppIcon.png" alt="Bio App Icon" width="116" height="116" />
</a>

# Bio

**Live Vitals for macOS**

Native **Swift 6 + AppKit + CoreGraphics + Metal** macOS menu bar system monitor pairing **Liquid Glass** surfaces, **Nothing OS 3.0** dot-matrix telemetry, and an interactive 3D polar bear mascot (**Kuma**).

<p>
  <a href="https://github.com/xnmeet/Bio/releases/latest"><code>Latest release</code></a>
  <a href="https://www.apple.com/macos/"><code>macOS 14+</code></a>
  <a href="https://www.apple.com/mac/"><code>Apple Silicon · arm64</code></a>
  <a href="https://swift.org/"><code>Swift 6</code></a>
  <a href="#architecture"><code>Zero dependencies</code></a>
  <a href="LICENSE"><code>MIT</code></a>
</p>

<p>
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/xnmeet/Bio/releases">All downloads</a> · <a href="https://github.com/xnmeet/Bio/stargazers">GitHub Stars</a>
</p>

<p>
  <a href="https://github.com/xnmeet/Bio/releases/latest"><strong>⬇️ Download DMG</strong></a>
  &nbsp;·&nbsp;
  <a href="#why-bio">✨ Features</a>
  &nbsp;·&nbsp;
  <a href="#quick-start">⚡ Quick Start</a>
  &nbsp;·&nbsp;
  <a href="#architecture">🏗 Architecture</a>
  &nbsp;·&nbsp;
  <a href="CONTRIBUTING.md">🤝 Contributing</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/xnmeet/Bio/issues/new?template=bug_report.md">🐛 Report Bug</a>
</p>

</div>

---

<p align="center">
  <img src="docs/assets/bio_hero_preview.png" alt="Bio in dark and light mode with Kuma running and cooling off" width="840" />
</p>

## Why Bio?

**Bio** (from *Biometrics / Vitality*) treats your Mac's telemetry like living vitals — CPU load as pulse, memory as breathing room, thermals as temperature — delivered inside a restrained, instrument-grade macOS menu bar popover with near-zero background footprint and **zero invasive privacy permissions**.

- **Pure Native, Zero Dependencies, Zero Privacy Prompts**: Built strictly with **AppKit**, **CoreGraphics**, **Metal**, **GCD**, and direct **Darwin / Mach / IOKit** collectors. No Accessibility, Input Monitoring, Screen Recording, or Full Disk Access permissions required.
- **Nothing OS 3.0 × Apple Liquid Glass**:
  - **5×7 LED Dot-Matrix CPU Hero** with 16-column red-dot **Peak-Hold** trend spectrum;
  - **Interactive 3D Kuma Mascot**: Precompiled Metal spatial shader (`SpatialKuma.metallib`) with 4 live workload states (*Idle / Active / Boost / Thermal*), cursor-reactive 3D look-at parallax, spring tap feedback, and a 3-arc Glyph LED telemetry halo;
  - **Four Non-Redundant Visualizations**: 28-dot progressive Memory Ring, 12-core Hi-Fi peak equalizer, segmented GPU/SSD hardware LED bars + dual-color network activity LEDs, and a scrubbable 60-second dot-matrix waveform;
  - **Adaptive Appearance**: Follow System, Light Chalk, and Dark Carbon modes with three signal palettes (*Nothing Red / Cobalt Blue / Pure White*).
- **Low-overhead monitoring**:
  - Single `.utility` serial GCD queue and single `DispatchSourceTimer`;
  - Custom `CPURenderedView` 2× rasterization directly into `layer.contents`, eliminating hundreds of MB of offscreen compositor backing bloat;
  - Locked **`316 × 388 pt`** concentric panel geometry across Home and Settings (`0.00 pt` height drift) with instant first-click controls (`acceptsFirstMouse -> true`).

## Menu Bar & Settings

<p align="center">
  <img src="docs/assets/bio_statusbar_preview.png" alt="Bio Menu Bar Styles" width="540" />
</p>

Four monochrome macOS template menu bar styles — featuring a homologous negative-space **Bio bear silhouette** whose eyes react live to system mood, plus Hairline Sparkline, Minimal Digits, and Compact Two-Line Stack.

<details>
<summary>View Settings Panel Screenshot</summary>
<br />
<p align="center">
  <img src="docs/assets/bio_settings_preview.png" alt="Bio Settings Panel" width="340" />
</p>
</details>

## Requirements

The app and installer use English on all systems. [Chinese documentation](README.zh-CN.md) is also available.

- **macOS 14.0 (Sonoma)** or later (Apple Silicon `arm64`; Liquid Glass backdrop automatically leverages native macOS glass APIs when available)
- **Xcode 16+ / Swift 6.0** toolchain if building from source

## Quick Start

### Option 1 — Download Prebuilt Release (Recommended)

1. Download the latest **`Bio-x.y.z-arm64.dmg`** from **[GitHub Releases](https://github.com/xnmeet/Bio/releases/latest)**.
2. Open the DMG and drag **`Bio.app`** into **`Applications`**.
3. Launch **Bio** from Applications — the icon appears cleanly in your menu bar.

### Option 2 — Build from Source

```bash
# 1. Clone the repository
git clone https://github.com/xnmeet/Bio.git
cd Bio

# 2. Run unit & live hardware collector tests
swift test

# 3. Build Release binary, generate multi-resolution S3-B AppIcon.icns,
#    precompile SpatialKuma.metallib, and sign dist/Bio.app
./scripts/build-app.sh

# (Optional) Build the Retina DMG installer (dist/Bio-x.y.z-arm64.dmg)
./scripts/build-dmg.sh

# 4. Launch Bio in the macOS menu bar
open dist/Bio.app
```

### Preparing a notarized release

Starting with v1.0.1, both the DMG and the enclosed `Bio.app` on GitHub Releases have Apple notarization tickets stapled to them. The ZIP contains the same app.

Install a Developer ID Application certificate and save your notarization credentials in Keychain with `xcrun notarytool store-credentials`. Set `CODESIGN_IDENTITY` to the certificate name or fingerprint and `NOTARY_PROFILE` to the Keychain profile name. Run `./scripts/release.sh` to sign, notarize, staple, and verify the app and DMG. The DMG, ZIP, and `SHA256SUMS.txt` are written to `dist/`.

If the app and DMG in `dist/` already have stapled tickets, run `./scripts/release.sh --from-notarized` to verify both and generate the ZIP and checksums.

### Diagnostic & QA CLI Flags

```bash
# Print a single live hardware telemetry snapshot to stdout
./dist/Bio.app/Contents/MacOS/Bio --snapshot

# Run the automated pure-AppKit CPU, memory, and 0pt-drift stress test
./dist/Bio.app/Contents/MacOS/Bio --stress-test

# Render high-DPI Dark/Light UI & menu bar preview PNGs to a folder
./dist/Bio.app/Contents/MacOS/Bio --render-preview ./preview_out
```

## Architecture

```text
Bio/
├── Package.swift                 # Swift 6 manifest (BioCore library + Bio app + BioCoreTests)
├── Sources/
│   ├── Bio/                      # Pure AppKit + CoreGraphics + Metal frontend
│   │   ├── App/                  # App delegate, glass HUD panel, install guard, status bar renderer
│   │   ├── Shaders/              # SpatialKuma.metal (depth-parallax + micro-lighting shader)
│   │   ├── Theme/                # Dark Carbon / Light Chalk & 3 signal palettes
│   │   └── Views/                # Dot-matrix charts, Kuma Metal view, Settings, C1 vector icons
│   └── BioCore/                  # Zero-dependency macOS hardware telemetry engine
│       ├── Collectors/           # Mach/Darwin/IOKit collectors (CPU, Memory, GPU, Disk, Net, Power, Processes)
│       ├── Engine/               # Single-queue TelemetryEngine + UserDefaults AppSettings
│       └── Models/               # SystemMetrics, RingBuffer, BearMoodState, TelemetryFormatter
├── Tests/
│   └── BioCoreTests/             # Swift Testing unit & live hardware smoke tests
├── Resources/
│   ├── Brand/                    # S3-B Bio App Icon PNG & mathematical vector SVG
│   └── Mascot/                   # Kuma 4-mood studio color + depth/normal maps
├── Assets/
│   └── Blender/                  # Open-source 3D Kuma Blender scene, generator scripts & GLB exports
├── docs/assets/                  # README visual showcase screenshots
└── scripts/
    ├── build-app.sh              # End-to-end Release bundler, S3-B .icns generator & codesigner
    ├── build-dmg.sh              # Retina DMG installer artboard generator & bundler
    └── release.sh                # Notarization, package verification, ZIP and SHA-256 checksums
```

## Contributing

Contributions are warmly welcome! Please read our **[Contributing Guide (English)](CONTRIBUTING.md)** or **[贡献指南（简体中文）](CONTRIBUTING.zh-CN.md)** before opening an issue or pull request.

## License

Bio is open-source software licensed under the **[MIT License](LICENSE)**.
