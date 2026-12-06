## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 33.1 ms |
| 导出·读全书分段（50 万字） | 18.8 ms |
| 导出·txt（50 万字） | 2.1 ms |
| 导出·webTxt（50 万字） | 2.9 ms |
| 导出·chapterFiles（50 万字） | 44.5 ms |
| 导出·docx（50 万字） | 75.3 ms |
| 导出·pdf（50 万字） | 1546.3 ms |
| 导出·epub（50 万字） | 89.0 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 19.4 ms |
| 导入·DOCX 分章（50 万字，200 章） | 50.2 ms |
| 导入·写成新书（200 个章节文件） | 43.7 ms |
| 内存·打开并滚完 15 万字章 | 302 MB → 302 MB（+0 MB） |
| 全书替换（3094 处，含每章留历史版本） | 53.7 ms |
| 全书替换·后台写盘和留版本剩余 | 90.4 ms |
| 全书替换回来 | 39.4 ms |
| 15 万字章·全选 | 9.2 ms |
| 15 万字章·复制全文 | 12.5 ms |
| 15 万字章·粘贴 15 万字 | 35.1 ms |
| 撤销这次大粘贴 | 7.0 ms |
| 启动·第一次加载正文字体 | 0.0 ms |
| 启动·主窗口分段 | 建视图 8 ms，放进窗口 404 ms，主循环 85 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 154.3 ms |
| 启动·读书稿（AppModel） | 6.6 ms |
| 启动·主窗口第一次画出来 | 497.5 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 1.80 ms · p95 2.21 ms · 最慢 19.38 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.25 ms · p95 0.44 ms · 最慢 1.27 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 1.59 ms · p95 1.75 ms · 最慢 1.78 ms（18 次） |
| 15 万字章·重做（每步） | 平均 1.85 ms · p95 2.68 ms · 最慢 2.77 ms（18 次） |
| 人物识别：50 万字首次全书（读文件+扫描） | 13.1 ms |
| 人物识别：改一章后增量更新 | 0.5 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 35 ms |
| 打开书：首次（逐章统计字数） | 10.2 ms |
| 打开书：平时 | 5.1 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 1.36 ms · p95 1.66 ms · 最慢 3.62 ms（60 次） |
| 切到 10 万字的超长章 | 4.3 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.49 ms · p95 0.73 ms · 最慢 3.35 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.46 ms · p95 0.65 ms · 最慢 1.62 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.67 ms · p95 1.15 ms · 最慢 16.45 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.20 ms · p95 0.76 ms · 最慢 1.41 ms（200 次） |
| 10 万字章跳到末尾 | 4.4 ms |
| 10 万字章跳回开头 | 0.4 ms |
| 全书搜索·词（1404 处） | 34.7 ms |
| 全书搜索·无结果（扫完全书） | 18.6 ms |
| 全书搜索·高频字（上限 2000 处） | 6.2 ms |
| 全书搜索·正则（2000 处） | 12.2 ms |
| 全书数字数（新算法 / 旧算法） | 1.6 ms / 52.2 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.56 ms · p95 0.67 ms · 最慢 0.72 ms（20 次） |
| 自动保存·后台写盘剩余 | 434.8 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 4.38 ms · p95 11.79 ms · 最慢 51.58 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 12.48 ms · p95 10.32 ms · 最慢 404.68 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 5.34 ms · p95 13.23 ms · 最慢 17.95 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 12.64 ms · p95 20.21 ms · 最慢 35.39 ms（40 次） |
| 调用栈采样 | 259 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 2.25 ms · p95 7.69 ms · 最慢 8.45 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 1.21 ms · p95 3.64 ms · 最慢 6.86 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (0.621 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.086 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.707 (0.708) seconds
Test Case '-[NovelWriterTests.ExportImportPerfTests testExportAndImportBigBook]' passed (23.725 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 23.725 (23.725) seconds
Test Case '-[NovelWriterTests.ImportSpeedupTests testFirstCharPrefilterIsExact]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.ImportSpeedupTests testSplitLinesMatchesEnumerateLines]' passed (0.025 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.025 (0.025) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.160 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (4.710 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.027 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.034 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.295 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.226 (6.227) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.143 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.262 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.099 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (6.043 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.473 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.129 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 7.150 (7.150) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (0.611 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 0.611 (0.611) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.076 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.213 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.002 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.293 (0.293) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.055 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.100 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.270 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.296 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.110 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.121 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.566 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (1.075 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (5.870 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 14.462 (14.463) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.186 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.307 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.302 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.212 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.780 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.347 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.135 (2.135) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.039 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.039 (0.039) seconds
	 Executed 41 tests, with 0 failures (0 unexpected) in 55.374 (55.377) seconds
	 Executed 41 tests, with 0 failures (0 unexpected) in 55.374 (55.378) seconds
```
