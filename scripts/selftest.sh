#!/bin/bash
# 启动应用的自检模式，等待结束，检查导出文件。输出在 build/selftest/
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/build/selftest"
LIB="$(mktemp -d)/书库"
rm -rf "$OUT"; mkdir -p "$OUT"
ICLOUD="$(dirname "$LIB")/iCloud"
mkdir -p "$ICLOUD"
export NOVELWRITER_LIBRARY="$LIB" NOVELWRITER_SELFTEST_OUT="$OUT" NOVELWRITER_ICLOUD_ROOT="$ICLOUD"
"build/小说写作.app/Contents/MacOS/NovelWriter" --selftest > "$OUT/app.log" 2>&1 &
PID=$!
for i in $(seq 1 300); do
  kill -0 $PID 2>/dev/null || break
  sleep 1
done
if kill -0 $PID 2>/dev/null; then
  echo "自检超时"; screencapture -x "$OUT/timeout-screen.png" || true; kill -9 $PID; STATUS=124
else
  wait $PID; STATUS=$?
fi
echo "应用退出码 $STATUS"
cat "$OUT/report.md" 2>/dev/null || { echo "没有生成报告"; tail -50 "$OUT/app.log"; }

# 冷启动实测：自检最后打开的是 50 万字测试书，重新启动应用三次，量“进程创建 → 正文画出来”和启动后打字延迟
if [ -d "$LIB/五十万字测试书" ]; then
  rm -f "$OUT/launch.md"
  for i in 1 2 3; do
    "build/小说写作.app/Contents/MacOS/NovelWriter" --launch-probe >> "$OUT/app.log" 2>&1 &
    P=$!
    for s in $(seq 1 40); do kill -0 $P 2>/dev/null || break; sleep 1; done
    if kill -0 $P 2>/dev/null; then kill -9 $P; echo "| 第 $i 次超时 | | | | |" >> "$OUT/launch.md"; STATUS=1; else wait $P || STATUS=1; fi
    sleep 1
  done
  {
    echo
    echo "## 冷启动与打字（50 万字测试书，$(sw_vers -productName) $(sw_vers -productVersion)，$(xcodebuild -version 2>/dev/null | head -1)）"
    echo
    echo "每次都是重新启动应用：从进程创建到当前章正文画进窗口；之后在章末连打 40 字，每字含插入、排版和绘制。"
    echo
    echo "| 冷启动 | 全书字数 | 打字平均 | 打字 P95 | 打字最慢 |"
    echo "|---|---|---|---|---|"
    cat "$OUT/launch.md" 2>/dev/null
  } >> "$OUT/report.md"
  echo "冷启动实测："; cat "$OUT/launch.md" 2>/dev/null
fi

# 校验 DOCX / EPUB 压缩包结构
for f in "$OUT"/export/*.docx "$OUT"/export/*.epub; do
  [ -f "$f" ] || continue
  if unzip -tq "$f" >/dev/null; then echo "zip ok: $(basename "$f")"; else echo "zip 损坏: $f"; STATUS=1; fi
done
if [ -f "$OUT/export/自检测试书-epub.epub" ]; then
  first=$(unzip -Z1 "$OUT/export/自检测试书-epub.epub" | head -1)
  [ "$first" = "mimetype" ] || { echo "EPUB 第一个文件不是 mimetype"; STATUS=1; }
fi
if [ -f "$OUT/export/自检测试书-pdf.pdf" ]; then
  pages=$(mdls -raw -name kMDItemNumberOfPages "$OUT/export/自检测试书-pdf.pdf" 2>/dev/null || echo "?")
  echo "PDF 页数: $pages"
fi
exit $STATUS
