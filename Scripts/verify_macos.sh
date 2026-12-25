#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p TestResults
exec > >(tee TestResults/run.log) 2>&1
phase="环境检查"
finish() {
    result=$?
    trap - EXIT
    if [[ "$result" -eq 0 ]]; then
        printf '自动构建和测试已通过。新 SDK 画面仍需人工核对；不代表真机或 TestFlight 已完成。\n' > TestResults/STATUS.txt
    else
        printf '未通过。退出码：%s；停止阶段：%s。不能视为 iOS 验证完成。\n' "$result" "$phase" > TestResults/STATUS.txt
    fi
    exit "$result"
}
trap finish EXIT
if ! command -v xcodebuild >/dev/null || ! command -v swift >/dev/null; then
    echo "需要安装完整 Xcode 和 Swift 的 macOS 环境。" >&2
    exit 2
fi
xcodebuild -version
swift --version
phase="工程结构与核心单元测试"
python3 Scripts/validate_structure.py
swift test
if [[ -z "${SIMULATOR_ID:-}" ]]; then
    SDK_MAJOR="$(xcrun --sdk iphonesimulator --show-sdk-version | cut -d. -f1)"
    xcodebuild -project QuietFootball.xcodeproj -scheme QuietFootball -showdestinations > TestResults/destinations.txt
    SIMULATOR_ID="$(xcrun simctl list devices available -j | python3 -c '
import json, os, re, sys
sdk_major = int(sys.argv[1])
destinations = {line.split("id:", 1)[1].split(",")[0].strip() for line in open("TestResults/destinations.txt") if "platform:iOS Simulator" in line and "id:" in line and "error:" not in line}
items = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    version = re.search(r"iOS-(\d+)", runtime)
    if version and int(version.group(1)) >= 17:
        for device in devices:
            model = os.environ.get("SIMULATOR_MODEL", "iPhone")
            matches = device["name"].startswith(model) if model in ("iPhone", "iPad") else device["name"] == model
            if device.get("isAvailable") and matches and device["udid"] in destinations:
                major = int(version.group(1))
                # On iPhone, prefer a standard simulator. The Duo test daemon
                # timed out during app relaunch; explicit model selection still works.
                standard = model != "iPhone" or "Duo" not in device["name"]
                # Exercise narrow standings columns on the smallest available phone.
                name = device["name"]
                compact = 0
                if model == "iPhone":
                    if " SE" in name or " mini" in name: compact = 3
                    elif re.search(r"\d+e$", name): compact = 2
                    elif not any(s in name for s in ("Max", "Plus", "Air", "Duo")): compact = 1
                items.append((standard, major == sdk_major, name in ("iPhone 17", "iPhone 16"), compact, major, name, device["udid"]))
if not items:
    sys.exit("请先安装 iOS 17+ 的 对应设备的模拟器运行时。")
print(sorted(items, reverse=True)[0][-1])
' "$SDK_MAJOR")"
fi
xcrun simctl list devices available | grep -F "$SIMULATOR_ID"
printf 'Simulator: %s\n' "$SIMULATOR_ID"
phase="模拟器启动"
# Let the test action build and boot its own compatible simulator.
phase="原生编译、单元测试与页面验收测试"
result_path="TestResults/Native-$(date +%Y%m%d-%H%M%S).xcresult"
test_exit=0
xcodebuild -project QuietFootball.xcodeproj -scheme QuietFootball \
    -destination "platform=iOS Simulator,id=${SIMULATOR_ID}" \
    -derivedDataPath DerivedData -resultBundlePath "$result_path" \
    -destination-timeout 90 -test-timeouts-enabled YES -default-test-execution-time-allowance 180 -maximum-test-execution-time-allowance 240 -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test || test_exit=$?
# Xcode 16+ offers an attachment export command. Preserve xcresult even if export is unavailable.
if [[ -d "$result_path" ]]; then
    if xcrun xcresulttool export attachments --help >/dev/null 2>&1; then
        xcrun xcresulttool export attachments --path "$result_path" \
            --output-path TestResults/Screenshots || echo "截图导出失败，原始 xcresult 已保留。"
    else
        echo "当前 Xcode 未提供截图导出命令，原始 xcresult 已保留。"
    fi
fi
python3 Scripts/build_review_gallery.py TestResults
if [[ "$test_exit" -ne 0 ]]; then exit "$test_exit"; fi
# Evidence is part of this validation gate: do not silently pass with no screenshot output.
phase="审核截图导出"
python3 - <<'PY'
from pathlib import Path
images=list(Path('TestResults/Screenshots').rglob('*.png'))
if len(images)<11:
    raise SystemExit(f'预期至少 11 张截图，实际 {len(images)}。请检查 UI 测试附件导出。')
print(f'原生截图已导出：{len(images)} 张。')
PY
echo "自动验证通过。本次没有签名或上传 TestFlight。"
