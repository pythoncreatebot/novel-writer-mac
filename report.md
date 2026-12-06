## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 48.4 ms |
| 导出·读全书分段（50 万字） | 30.9 ms |
| 导出·txt（50 万字） | 8.0 ms |
| 导出·webTxt（50 万字） | 9.3 ms |
| 导出·chapterFiles（50 万字） | 126.9 ms |
| 导出·docx（50 万字） | 103.3 ms |
| 导出·pdf（50 万字） | 2592.5 ms |
| 导出·epub（50 万字） | 135.4 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 19.9 ms |
| 导入·DOCX 分章（50 万字，200 章） | 77.7 ms |
| 导入·写成新书（200 个章节文件） | 78.3 ms |
| 内存·打开并滚完 15 万字章 | 275 MB → 275 MB（+0 MB） |
| 全书替换（3094 处，含每章留历史版本） | 51.7 ms |
| 全书替换·后台写盘和留版本剩余 | 221.1 ms |
| 全书替换回来 | 59.8 ms |
| 15 万字章·全选 | 11.5 ms |
| 15 万字章·复制全文 | 15.6 ms |
| 15 万字章·粘贴 15 万字 | 32.6 ms |
| 撤销这次大粘贴 | 8.7 ms |
| 启动·第一次加载正文字体 | 0.0 ms |
| 启动·主窗口分段 | 建视图 16 ms，放进窗口 809 ms，主循环 141 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 351.4 ms |
| 启动·读书稿（AppModel） | 8.2 ms |
| 启动·主窗口第一次画出来 | 967.8 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 3.77 ms · p95 6.27 ms · 最慢 93.08 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.36 ms · p95 1.23 ms · 最慢 3.32 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 3.26 ms · p95 5.46 ms · 最慢 6.55 ms（18 次） |
| 15 万字章·重做（每步） | 平均 2.53 ms · p95 3.69 ms · 最慢 4.86 ms（18 次） |
| 人物识别：50 万字首次全书（读文件+扫描） | 23.7 ms |
| 人物识别：改一章后增量更新 | 0.5 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 92 ms |
| 打开书：首次（逐章统计字数） | 12.9 ms |
| 打开书：平时 | 14.8 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 3.28 ms · p95 5.62 ms · 最慢 6.88 ms（60 次） |
| 切到 10 万字的超长章 | 8.8 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.97 ms · p95 2.43 ms · 最慢 9.85 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.69 ms · p95 2.02 ms · 最慢 4.53 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.89 ms · p95 2.34 ms · 最慢 31.51 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.23 ms · p95 0.89 ms · 最慢 1.62 ms（200 次） |
| 10 万字章跳到末尾 | 4.6 ms |
| 10 万字章跳回开头 | 0.3 ms |
| 全书搜索·词（1404 处） | 27.8 ms |
| 全书搜索·无结果（扫完全书） | 24.5 ms |
| 全书搜索·高频字（上限 2000 处） | 6.4 ms |
| 全书搜索·正则（2000 处） | 15.0 ms |
| 全书数字数（新算法 / 旧算法） | 1.6 ms / 53.5 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.67 ms · p95 0.76 ms · 最慢 0.93 ms（20 次） |
| 自动保存·后台写盘剩余 | 18.1 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 3.91 ms · p95 10.90 ms · 最慢 14.36 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 3.87 ms · p95 13.09 ms · 最慢 91.93 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 8.39 ms · p95 19.03 ms · 最慢 23.85 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 19.25 ms · p95 31.39 ms · 最慢 55.44 ms（40 次） |
| 调用栈采样 | 170 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 3.98 ms · p95 10.30 ms · 最慢 12.17 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 1.78 ms · p95 4.50 ms · 最慢 12.80 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (1.050 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.131 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.181 (1.182) seconds
Test Case '-[NovelWriterTests.ExportImportPerfTests testExportAndImportBigBook]' passed (32.338 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 32.338 (32.339) seconds
Test Case '-[NovelWriterTests.ImportSpeedupTests testFirstCharPrefilterIsExact]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.ImportSpeedupTests testSplitLinesMatchesEnumerateLines]' passed (0.049 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.050 (0.050) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.237 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (4.997 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.033 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.044 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.262 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.572 (6.573) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.210 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.551 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.110 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (8.029 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.915 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.237 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 10.052 (10.053) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (1.170 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 1.170 (1.170) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.139 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.002 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.433 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.002 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.578 (0.578) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.140 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.239 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.384 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.346 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.077 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.097 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.135 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (0.877 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (6.705 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 14.999 (15.001) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.205 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.253 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.292 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.171 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.790 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.430 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.141 (2.142) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.041 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.041 (0.041) seconds
	 Executed 41 tests, with 0 failures (0 unexpected) in 69.125 (69.131) seconds
	 Executed 41 tests, with 0 failures (0 unexpected) in 69.125 (69.143) seconds
```
