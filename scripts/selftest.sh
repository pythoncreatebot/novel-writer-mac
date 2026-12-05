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
