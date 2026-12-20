# 工作规则

- 改动做完先打本地包给用户验收：`ALLOW_ADHOC=1 ARCHS=arm64 bash scripts/make-app.sh`，再用 `dist/arm64/Claude Notch.app` 重启 app。用户验收并明确说提交、推送或发版之后，才提交、推送，才升版本号、打 tag、运行 `scripts/release.sh`。发版流程见 [docs/releasing.md](docs/releasing.md)。
