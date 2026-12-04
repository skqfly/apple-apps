#!/bin/bash
set -euo pipefail
app_dir="$1"
output_dir="$2"
mkdir -p "$output_dir"
simulator_id=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
all_devices=json.load(sys.stdin)["devices"]
for runtime in sorted(all_devices,reverse=True):
    if "iOS" not in runtime: continue
    phones=[d for d in all_devices[runtime] if d.get("isAvailable") and d["name"].startswith("iPhone")]
    if phones:
        preferred=next((d for d in phones if d["name"]=="iPhone 17 Pro"),phones[0])
        print(preferred["udid"]); break
')
test -n "$simulator_id"
xcrun simctl boot "$simulator_id" || true
xcrun simctl bootstatus "$simulator_id" -b
xcrun simctl status_bar "$simulator_id" override --time '9:41' --batteryState charged --batteryLevel 100
xcrun simctl install "$simulator_id" "$app_dir"
for mode in light dark; do
    xcrun simctl ui "$simulator_id" appearance "$mode"
    for count in six nine; do
        xcrun simctl terminate "$simulator_id" top.mmddskq.qiye || true
        if [ "$count" = nine ]; then
            xcrun simctl launch "$simulator_id" top.mmddskq.qiye --tab talks --uitest-content --nine-first -appearance "$mode"
        else
            xcrun simctl launch "$simulator_id" top.mmddskq.qiye --tab talks --uitest-content -appearance "$mode"
        fi
        sleep 3
        xcrun simctl io "$simulator_id" screenshot "$output_dir/talks-$count-$mode.png"
    done
done
for mode in light dark; do
    xcrun simctl ui "$simulator_id" appearance "$mode"
    for tab in home blog talks photos; do
        xcrun simctl terminate "$simulator_id" top.mmddskq.qiye || true
        xcrun simctl launch "$simulator_id" top.mmddskq.qiye --tab "$tab" --uitest-signed-in -appearance "$mode"
        sleep 8
        xcrun simctl io "$simulator_id" screenshot "$output_dir/$tab-$mode.png"
    done
done
xcrun simctl ui "$simulator_id" appearance dark
xcrun simctl terminate "$simulator_id" top.mmddskq.qiye || true
xcrun simctl launch "$simulator_id" top.mmddskq.qiye --tab home -appearance dark
sleep 4
xcrun simctl io "$simulator_id" screenshot "$output_dir/logged-out-dark.png"
xcrun simctl terminate "$simulator_id" top.mmddskq.qiye || true
xcrun simctl launch "$simulator_id" top.mmddskq.qiye --tab blog --article --uitest-signed-in
sleep 6
xcrun simctl io "$simulator_id" screenshot "$output_dir/article-dark.png"
xcrun simctl terminate "$simulator_id" top.mmddskq.qiye || true
xcrun simctl launch "$simulator_id" top.mmddskq.qiye --account
sleep 5
xcrun simctl io "$simulator_id" screenshot "$output_dir/account-dark.png"
xcrun simctl terminate "$simulator_id" top.mmddskq.qiye || true
xcrun simctl launch "$simulator_id" top.mmddskq.qiye --account --login
sleep 4
xcrun simctl io "$simulator_id" screenshot "$output_dir/login-dark.png"
xcrun simctl terminate "$simulator_id" top.mmddskq.qiye || true

# Native project and friend directories use the same bundled data as the website.
for section in projects friends; do
    xcrun simctl terminate "$simulator_id" top.mmddskq.qiye || true
    xcrun simctl launch "$simulator_id" top.mmddskq.qiye --tab home --"$section" --uitest-signed-in
    sleep 5
    xcrun simctl io "$simulator_id" screenshot "$output_dir/$section-dark.png"
done
