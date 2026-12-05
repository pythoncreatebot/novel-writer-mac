"""用第三方库再校验一遍 --check-io 导出的文件：DOCX 能被 python-docx 打开，ZIP 完整，PDF 能被 pypdf 读出页数。"""
import sys, zipfile, pathlib

out = pathlib.Path(sys.argv[1])
failed = []
lines = []

def check(ok, name, detail=""):
    lines.append(("- ✅ " if ok else "- ❌ ") + name + ("" if ok else f"：{detail}"))
    if not ok:
        failed.append(name)

for f in ["export-docx.docx", "export-epub.epub"]:
    with zipfile.ZipFile(out / f) as z:
        bad = z.testzip()
        check(bad is None, f"{f} ZIP 校验", bad)

from docx import Document
doc = Document(out / "export-docx.docx")
texts = [p.text for p in doc.paragraphs]
styles = {p.text: p.style.name for p in doc.paragraphs}
check("第一章 风起" in texts and "第三章 落幕" in texts, "python-docx 读到章名", texts[:6])
check(styles.get("第一章 风起", "").lower().startswith("heading"), "章名是“标题”样式（Word 导航窗格可见）", styles.get("第一章 风起"))
check(any("你好 & 再见 <tag>" in t for t in texts), "特殊字符原样保留")
footer_xml = doc.sections[0].footer._element.xml
check("PAGE" in footer_xml, "页脚有页码域")
check(doc.core_properties.author == "某 & 人", "作者写进文档属性", doc.core_properties.author)

from pypdf import PdfReader
r = PdfReader(out / "export-pdf.pdf")
check(len(r.pages) >= 2, f"pypdf 读到 {len(r.pages)} 页")
w, h = float(r.pages[0].mediabox.width), float(r.pages[0].mediabox.height)
check(abs(w - 595) < 2 and abs(h - 842) < 2, f"PDF 纸张 A4（{w:.0f}×{h:.0f}）", f"{w}x{h}")

for f in ["export-txt.txt", "export-webTxt.txt"]:
    try:
        (out / f).read_text(encoding="utf-8")
        check(True, f"{f} 是 UTF-8")
    except Exception as e:
        check(False, f"{f} 是 UTF-8", e)

report = "\n## 第三方库校验\n" + "\n".join(lines) + "\n"
print(report)
with open(out / "io-check.md", "a", encoding="utf-8") as fh:
    fh.write(report)
sys.exit(1 if failed else 0)
