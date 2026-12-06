## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 40.7 ms |
| 导出·读全书分段（50 万字） | 22.3 ms |
| 导出·txt（50 万字） | 2.6 ms |
| 导出·webTxt（50 万字） | 3.2 ms |
| 导出·chapterFiles（50 万字） | 45.1 ms |
| 导出·docx（50 万字） | 72.6 ms |
| 导出·pdf（50 万字） | 1700.0 ms |
| 导出·epub（50 万字） | 93.7 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 18.7 ms |
| 导入·DOCX 分章（50 万字，200 章） | 52.2 ms |
| 导入·写成新书（200 个章节文件） | 57.2 ms |
| 内存·打开并滚完 15 万字章 | 316 MB → 316 MB（+0 MB） |
| 全书替换（3094 处，含每章留历史版本） | 40.9 ms |
| 全书替换·后台写盘和留版本剩余 | 71.4 ms |
| 全书替换回来 | 39.4 ms |
| 15 万字章·全选 | 10.7 ms |
| 15 万字章·复制全文 | 6.1 ms |
| 15 万字章·粘贴 15 万字 | 30.2 ms |
| 撤销这次大粘贴 | 7.3 ms |
| 启动·第一次加载正文字体 | 0.0 ms |
| 启动·主窗口分段 | 建视图 7 ms，放进窗口 426 ms，主循环 85 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 167.3 ms |
| 启动·读书稿（AppModel） | 6.3 ms |
| 启动·主窗口第一次画出来 | 519.7 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 1.65 ms · p95 1.81 ms · 最慢 21.91 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.27 ms · p95 0.43 ms · 最慢 1.42 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 1.51 ms · p95 1.60 ms · 最慢 1.63 ms（18 次） |
| 15 万字章·重做（每步） | 平均 1.50 ms · p95 1.56 ms · 最慢 1.57 ms（18 次） |
| 人物识别：50 万字首次全书（读文件+扫描） | 13.1 ms |
| 人物识别：改一章后增量更新 | 0.4 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 38 ms |
| 打开书：首次（逐章统计字数） | 11.7 ms |
| 打开书：平时 | 5.3 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 2.09 ms · p95 6.12 ms · 最慢 15.33 ms（60 次） |
| 切到 10 万字的超长章 | 4.5 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.65 ms · p95 1.65 ms · 最慢 3.50 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.53 ms · p95 0.76 ms · 最慢 2.30 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.70 ms · p95 1.31 ms · 最慢 4.39 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.22 ms · p95 0.85 ms · 最慢 1.55 ms（200 次） |
| 10 万字章跳到末尾 | 4.7 ms |
| 10 万字章跳回开头 | 0.3 ms |
| 全书搜索·词（1404 处） | 17.9 ms |
| 全书搜索·无结果（扫完全书） | 13.7 ms |
| 全书搜索·高频字（上限 2000 处） | 6.1 ms |
| 全书搜索·正则（2000 处） | 11.3 ms |
| 全书数字数（新算法 / 旧算法） | 1.5 ms / 47.9 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.62 ms · p95 0.72 ms · 最慢 0.80 ms（20 次） |
| 自动保存·后台写盘剩余 | 1.1 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 2.63 ms · p95 6.77 ms · 最慢 11.81 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 2.87 ms · p95 8.66 ms · 最慢 78.85 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 4.42 ms · p95 13.44 ms · 最慢 14.49 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 12.03 ms · p95 14.32 ms · 最慢 18.69 ms（40 次） |
| 调用栈采样 | 228 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 2.64 ms · p95 7.72 ms · 最慢 8.08 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 1.71 ms · p95 5.71 ms · 最慢 8.47 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (0.804 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.104 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.908 (0.909) seconds
Test Case '-[NovelWriterTests.ExportImportPerfTests testExportAndImportBigBook]' passed (27.193 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 27.193 (27.194) seconds
Test Case '-[NovelWriterTests.ImportSpeedupTests testFirstCharPrefilterIsExact]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.ImportSpeedupTests testSplitLinesMatchesEnumerateLines]' passed (0.027 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.027 (0.027) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.165 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.003 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.024 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.023 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.257 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.471 (6.472) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.173 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.262 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.085 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (5.931 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.428 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.114 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 6.994 (6.995) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (0.634 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 0.634 (0.634) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.121 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.219 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.002 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.345 (0.346) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.059 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.145 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.279 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.286 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.069 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.057 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.079 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (0.556 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (5.745 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 13.276 (13.276) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.247 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.296 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.282 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.171 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.781 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.358 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.135 (2.136) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.038 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.038 (0.038) seconds
	 Executed 41 tests, with 0 failures (0 unexpected) in 58.023 (58.026) seconds
	 Executed 41 tests, with 0 failures (0 unexpected) in 58.023 (58.028) seconds
```
