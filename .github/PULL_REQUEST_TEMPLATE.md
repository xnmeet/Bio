## Summary / 变更说明
<!-- Briefly explain what this PR changes and why. / 简述本次 PR 改动内容及原因。 -->

## Related Issue / 关联 Issue
Closes #

## Verification Checklist / 自查清单
- [ ] `swift test` passes with zero failures / 所有单元测试通过
- [ ] `./scripts/build-app.sh` builds and codesigns `dist/Bio.app` cleanly / Release 构建与签名通过
- [ ] `./dist/Bio.app/Contents/MacOS/Bio --stress-test` passes (zero frame drift, low CPU/RAM) / 压测通过（零高度漂移、低 CPU/内存占用）
- [ ] Verified in both **Light** and **Dark** appearances (if UI changed) / 已核验浅色与深色模式（如涉及 UI 改动）
- [ ] No hardcoded local paths or personal identifiers / 无本地硬编码路径或个人信息

## Screenshots / 截图（如涉及 UI 改动）
<!-- Attach before/after screenshots for visual changes. -->
