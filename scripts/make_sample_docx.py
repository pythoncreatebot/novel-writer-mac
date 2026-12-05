"""生成一个标准 Word 样例（deflate 压缩、用“标题 1/2”样式），给 --check-io 测试 DOCX 导入。"""
import sys
from docx import Document

doc = Document()
doc.add_heading("测试书", level=0)          # Title 样式：应被当作书名丢掉
doc.add_heading("上部", level=1)
doc.add_heading("相遇", level=2)
p = doc.add_paragraph("春天的雨。")
p.add_run().add_break()                     # 软回车
p.add_run("他撑着伞。")
doc.add_paragraph("")
doc.add_heading("别离", level=2)
doc.add_paragraph("秋天的风。")
doc.add_heading("下部", level=1)
doc.add_heading("重逢", level=2)
doc.add_paragraph("冬天的雪。")
doc.save(sys.argv[1])
