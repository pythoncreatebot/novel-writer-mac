# 导入/导出自检

**全部通过**

- ✅ 导出 纯文本 TXT（9154 字节）
- ✅ 导出 网文平台 TXT（段首两全角空格、段间空行）（10535 字节）
- ✅ 导出 Word 文档 DOCX（26422 字节）
- ✅ 导出 PDF（76207 字节）
- ✅ 导出 电子书 EPUB（108776 字节）
- ✅ 纯文本 TXT 再导入章节一致
- ✅ 网文平台 TXT（段首两全角空格、段间空行） 再导入章节一致
- ✅ DOCX XML 合法且再导入一致
- ✅ EPUB 结构、XML 与封面合法
- ✅ PDF 页数与书签目录正确
- ✅ Word 样例按标题 1/2 分卷分章

## 第三方库校验
- ✅ export-docx.docx ZIP 校验
- ✅ export-epub.epub ZIP 校验
- ✅ python-docx 读到章名
- ✅ 章名是“标题”样式（Word 导航窗格可见）
- ✅ 特殊字符原样保留
- ✅ 页脚有页码域
- ✅ 作者写进文档属性
- ✅ pypdf 读到 13 页
- ✅ PDF 纸张 A4（595×842）
- ✅ export-txt.txt 是 UTF-8
- ✅ export-webTxt.txt 是 UTF-8
