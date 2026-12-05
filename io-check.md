# 导入/导出自检

**全部通过**

## 导入分章
- ✅ 识别卷名
- ✅ 识别章名、去掉开头目录、正文里的“第二章写完了”不误判
- ✅ 去掉段首空格和空行
- ✅ 正文句子保留在章内
- ✅ 无卷名时放进第一卷，开头简介成为前言
- ✅ Markdown 标题分卷分章
- ✅ 没有章节标题的长文自动切成若干部分
- ✅ 短文成为第一章

## 文本编码
- ✅ 读取 UTF-8
- ✅ 识别“作者：”行
- ✅ 读取 UTF-8 带 BOM + Windows 换行
- ✅ 读取 GBK/GB18030
- ✅ 读取 UTF-16 带 BOM
- ✅ 读取 UTF-16LE 无 BOM
- ✅ 读取 .doc
- ✅ 读取 .rtf
- ✅ 读取 .odt

## 导出
- ✅ 导出 纯文本 TXT（9154 字节）
- ✅ 导出 网文平台 TXT（段首两全角空格、段间空行）（10535 字节）
- ✅ 导出 Word 文档 DOCX（25283 字节）
- ✅ 导出 PDF（70337 字节）
- ✅ 导出 电子书 EPUB（16225 字节）
- ✅ 纯文本 TXT 再导入章节一致
- ✅ 纯文本 TXT 特殊字符原样保留
- ✅ 网文平台 TXT（段首两全角空格、段间空行） 再导入章节一致
- ✅ 网文平台 TXT（段首两全角空格、段间空行） 特殊字符原样保留
- ✅ 网文 TXT 段首两个全角空格
- ✅ 网文 TXT 章名后空行
- ✅ DOCX [Content_Types].xml 是合法 XML
- ✅ DOCX _rels/.rels 是合法 XML
- ✅ DOCX word/document.xml 是合法 XML
- ✅ DOCX word/styles.xml 是合法 XML
- ✅ DOCX docProps/core.xml 是合法 XML
- ✅ DOCX 再导入章节一致
- ✅ DOCX 再导入卷名一致
- ✅ DOCX 去掉了控制字符
- ✅ EPUB 第一个文件是 mimetype
- ✅ EPUB mimetype 内容正确
- ✅ EPUB 所有 XHTML/OPF 都是合法 XML（11 个文件）
- ✅ PDF 有 11 页
- ✅ PDF 能提取到中文正文

## Word 样例
- ✅ 按“标题 1”分卷
- ✅ 按“标题 2”分章
- ✅ 段落和软回车

## 速度
- ✅ 50 万字 TXT 分出 250 章
- ✅ 50 万字 TXT 导入用时 231 毫秒
- ✅ 写成书稿：250 个章节文件，用时 156 毫秒
- ✅ 应用能打开导入的书，字数一致

## 深色模式
- ✅ 背景“自动”：深色用夜间、浅色用暖纸
- ✅ 手动选的背景不受外观影响

## 第三方库校验
- ✅ export-docx.docx ZIP 校验
- ✅ export-epub.epub ZIP 校验
- ✅ python-docx 读到章名
- ✅ 章名是“标题”样式（Word 导航窗格可见）
- ✅ 特殊字符原样保留
- ✅ pypdf 读到 11 页
- ✅ PDF 纸张 A4（595×842）
- ✅ export-txt.txt 是 UTF-8
- ✅ export-webTxt.txt 是 UTF-8
