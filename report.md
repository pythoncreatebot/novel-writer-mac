## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 74.9 ms |
| 导出·读全书分段（50 万字） | 30.0 ms |
| 导出·txt（50 万字） | 4.9 ms |
| 导出·webTxt（50 万字） | 6.2 ms |
| 导出·chapterFiles（50 万字） | 111.1 ms |
| 导出·docx（50 万字） | 108.0 ms |
| 导出·pdf（50 万字） | 2880.4 ms |
| 导出·epub（50 万字） | 155.2 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 30.5 ms |
| 导入·DOCX 分章（50 万字，200 章） | 91.5 ms |
| 导入·写成新书（200 个章节文件） | 99.5 ms |
| 内存·打开并滚完 15 万字章 | 293 MB → 293 MB（+0 MB） |
| 全书替换（3094 处，含每章留历史版本） | 75.4 ms |
| 全书替换·后台写盘和留版本剩余 | 197.1 ms |
| 全书替换回来 | 70.3 ms |
| 15 万字章·全选 | 16.8 ms |
| 15 万字章·复制全文 | 24.5 ms |
| 15 万字章·粘贴 15 万字 | 33.3 ms |
| 撤销这次大粘贴 | 22.4 ms |
| 启动·第一次加载正文字体 | 0.1 ms |
| 启动·主窗口分段 | 建视图 33 ms，放进窗口 1084 ms，主循环 155 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 434.5 ms |
| 启动·读书稿（AppModel） | 14.1 ms |
| 启动·主窗口第一次画出来 | 1273.6 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 1.81 ms · p95 2.08 ms · 最慢 19.07 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.27 ms · p95 0.43 ms · 最慢 1.49 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 1.50 ms · p95 1.57 ms · 最慢 1.58 ms（18 次） |
| 15 万字章·重做（每步） | 平均 1.51 ms · p95 1.53 ms · 最慢 1.70 ms（18 次） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 42 ms |
| 打开书：首次（逐章统计字数） | 11.3 ms |
| 打开书：平时 | 5.8 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 1.48 ms · p95 1.75 ms · 最慢 4.35 ms（60 次） |
| 切到 10 万字的超长章 | 4.5 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.63 ms · p95 1.59 ms · 最慢 4.94 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.70 ms · p95 1.55 ms · 最慢 2.61 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.91 ms · p95 1.87 ms · 最慢 4.82 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.29 ms · p95 1.15 ms · 最慢 2.37 ms（200 次） |
| 10 万字章跳到末尾 | 5.9 ms |
| 10 万字章跳回开头 | 0.5 ms |
| 全书搜索·词（1404 处） | 25.3 ms |
| 全书搜索·无结果（扫完全书） | 17.8 ms |
| 全书搜索·高频字（上限 2000 处） | 7.9 ms |
| 全书搜索·正则（2000 处） | 18.5 ms |
| 全书数字数（新算法 / 旧算法） | 1.9 ms / 69.3 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.3 ms |
| 自动保存·10 万字章（主线程占用） | 平均 1.28 ms · p95 1.76 ms · 最慢 2.01 ms（20 次） |
| 自动保存·后台写盘剩余 | 1.7 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 4.36 ms · p95 11.63 ms · 最慢 13.57 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 1.03 ms · p95 2.98 ms · 最慢 18.18 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 7.84 ms · p95 19.99 ms · 最慢 21.40 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 17.92 ms · p95 23.68 ms · 最慢 35.69 ms（40 次） |
| 调用栈采样 | 142 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 5.08 ms · p95 14.73 ms · 最慢 21.37 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 2.42 ms · p95 7.86 ms · 最慢 13.93 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (1.456 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.182 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.638 (1.638) seconds
Test Case '-[NovelWriterTests.ExportImportPerfTests testExportAndImportBigBook]' passed (42.716 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 42.716 (42.716) seconds
Test Case '-[NovelWriterTests.ImportSpeedupTests testFirstCharPrefilterIsExact]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.ImportSpeedupTests testSplitLinesMatchesEnumerateLines]' passed (0.037 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.038 (0.039) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.309 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.615 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.061 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.053 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.365 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.402 (7.404) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.305 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.567 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.162 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (7.211 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.463 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.122 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 8.829 (8.830) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (0.664 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 0.664 (0.664) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.063 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.109 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.670 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.594 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.093 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.082 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.123 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (0.764 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (7.202 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 15.700 (15.701) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.241 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.346 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.434 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.193 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.980 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.551 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.745 (2.746) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.044 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.044 (0.044) seconds
	 Executed 34 tests, with 0 failures (0 unexpected) in 79.777 (79.782) seconds
	 Executed 34 tests, with 0 failures (0 unexpected) in 79.777 (79.787) seconds
```
