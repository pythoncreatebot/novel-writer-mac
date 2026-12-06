## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 50.8 ms |
| 导出·读全书分段（50 万字） | 24.4 ms |
| 导出·txt（50 万字） | 3.2 ms |
| 导出·webTxt（50 万字） | 4.6 ms |
| 导出·chapterFiles（50 万字） | 124.5 ms |
| 导出·docx（50 万字） | 35.6 ms |
| 导出·pdf（50 万字） | 2334.6 ms |
| 导出·epub（50 万字） | 107.7 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 18.1 ms |
| 导入·DOCX 分章（50 万字，200 章） | 56.1 ms |
| 导入·写成新书（200 个章节文件） | 86.1 ms |
| 内存·打开并滚完 15 万字章 | 308 MB → 308 MB（+0 MB） |
| 全书替换（3094 处，含每章留历史版本） | 42.1 ms |
| 全书替换·后台写盘和留版本剩余 | 147.6 ms |
| 全书替换回来 | 28.5 ms |
| 15 万字章·全选 | 11.0 ms |
| 15 万字章·复制全文 | 30.9 ms |
| 15 万字章·粘贴 15 万字 | 27.3 ms |
| 撤销这次大粘贴 | 8.5 ms |
| 启动·第一次加载正文字体 | 0.1 ms |
| 启动·主窗口分段 | 建视图 11 ms，放进窗口 1336 ms，主循环 171 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 407.2 ms |
| 启动·读书稿（AppModel） | 36.6 ms |
| 启动·主窗口第一次画出来 | 1519.6 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 2.22 ms · p95 4.79 ms · 最慢 23.47 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.31 ms · p95 0.65 ms · 最慢 2.24 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 1.79 ms · p95 2.04 ms · 最慢 2.07 ms（18 次） |
| 15 万字章·重做（每步） | 平均 2.03 ms · p95 2.55 ms · 最慢 4.11 ms（18 次） |
| 300万字(1200章)·平时打开 | 35.4 ms |
| 300万字·全书搜索(首次冷读/热缓存/无命中) | 83.1 ms / 81.6 ms / 29.4 ms |
| 300万字·全书体检(含错字+口头禅) | 1298.9 ms |
| 300万字·单文件ZIP备份(首次/无改动跳过) | 250.8 ms / 44.5 ms |
| 人物识别：50 万字首次全书（读文件+扫描） | 23.9 ms |
| 人物识别：改一章后增量更新 | 1.2 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 70 ms |
| 打开书：首次（逐章统计字数） | 19.9 ms |
| 打开书：平时 | 9.3 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 3.18 ms · p95 6.36 ms · 最慢 8.03 ms（60 次） |
| 切到 10 万字的超长章 | 5.3 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.58 ms · p95 1.95 ms · 最慢 3.14 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.58 ms · p95 1.44 ms · 最慢 4.26 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.75 ms · p95 1.97 ms · 最慢 3.58 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.28 ms · p95 1.24 ms · 最慢 2.70 ms（200 次） |
| 10 万字章跳到末尾 | 4.3 ms |
| 10 万字章跳回开头 | 0.3 ms |
| 全书搜索·词（1404 处） | 19.4 ms |
| 全书搜索·无结果（扫完全书） | 7.1 ms |
| 全书搜索·高频字（上限 2000 处） | 46.4 ms |
| 全书搜索·正则（2000 处） | 16.6 ms |
| 全书数字数（新算法 / 旧算法） | 1.6 ms / 49.1 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.67 ms · p95 1.09 ms · 最慢 1.57 ms（20 次） |
| 自动保存·后台写盘剩余 | 12.9 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 3.86 ms · p95 11.54 ms · 最慢 16.47 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 0.52 ms · p95 1.06 ms · 最慢 10.53 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 9.45 ms · p95 21.86 ms · 最慢 83.56 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 16.81 ms · p95 24.54 ms · 最慢 25.59 ms（40 次） |
| 调用栈采样 | 175 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 4.34 ms · p95 10.92 ms · 最慢 13.70 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 1.60 ms · p95 4.81 ms · 最慢 8.06 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (1.052 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.123 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.175 (1.176) seconds
Test Case '-[NovelWriterTests.ExportImportPerfTests testExportAndImportBigBook]' passed (36.701 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 36.701 (36.701) seconds
Test Case '-[NovelWriterTests.ImportSpeedupTests testFirstCharPrefilterIsExact]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.ImportSpeedupTests testSplitLinesMatchesEnumerateLines]' passed (0.024 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.024 (0.024) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.169 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (4.763 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.027 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.028 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.237 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.223 (6.224) seconds
Test Case '-[NovelWriterTests.InvariantTests testChapterFilesExportImportRoundTrip]' passed (0.111 seconds).
Test Case '-[NovelWriterTests.InvariantTests testChineseNumberRoundTrip]' passed (4.304 seconds).
Test Case '-[NovelWriterTests.InvariantTests testDocxExportImportRoundTrip]' passed (0.110 seconds).
Test Case '-[NovelWriterTests.InvariantTests testEncodingDetectionRoundTrip]' passed (0.055 seconds).
Test Case '-[NovelWriterTests.InvariantTests testExportedXMLIsWellFormedForAnyText]' passed (1.748 seconds).
Test Case '-[NovelWriterTests.InvariantTests testFolderImportUsesNaturalOrder]' passed (0.088 seconds).
Test Case '-[NovelWriterTests.InvariantTests testHashParagraphInTxtIsKept]' passed (0.022 seconds).
Test Case '-[NovelWriterTests.InvariantTests testPlainTextExportImportRoundTrip]' passed (0.042 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWebTextExportImportRoundTrip]' passed (0.042 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWhitespaceTableMatchesFoundationExhaustive]' passed (0.015 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWordCountStringAndNSStringAgreeAndAreAdditive]' passed (0.041 seconds).
Test Case '-[NovelWriterTests.InvariantTests testZipWriterReaderRoundTrip]' passed (0.034 seconds).
	 Executed 12 tests, with 0 failures (0 unexpected) in 6.612 (6.613) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.205 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.372 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.124 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (8.608 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.585 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.156 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 10.050 (10.051) seconds
Test Case '-[NovelWriterTests.MillionWordInvariantTests testAutoPairBijectionAndIMESafety]' passed (0.033 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterScopedGraphSubgraphClosureAndOneHopRecall]' passed (0.023 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testDeflateZipRoundTripAndPathTraversalSafety]' passed (0.030 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testExternalConflictDetectionAndLosslessResolution]' passed (0.139 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testFastLiteralSearchEqualsRegexReference]' passed (0.253 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testIndexBijectionAndCacheCoherenceUnderRandomMutations]' passed (1.140 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMindMapLayoutIsDeterministicFiniteAndNonOverlapping]' passed (0.129 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoDetectorFindsSingleCharEditsAndNeverFlagsCanonical]' passed (0.008 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testRelationGraphIntegrityAndCascadeDelete]' passed (0.180 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testReplaceHitOnlyModifiesTargetOccurrence]' passed (0.283 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStreakBufferedRangeExportStateAndLinksInvariants]' passed (0.023 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testThreeMillionWordPerformance]' passed (2.333 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testTieredSnapshotRetentionAndMilestoneImmunity]' passed (0.318 seconds).
	 Executed 13 tests, with 0 failures (0 unexpected) in 4.893 (4.894) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (0.838 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 0.838 (0.839) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.130 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.312 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.003 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.447 (0.448) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.112 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.246 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.311 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.384 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.089 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.102 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.098 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (0.735 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (6.256 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 14.333 (14.333) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.180 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.260 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.267 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.162 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.733 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.445 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.046 (2.047) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.036 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.036 (0.036) seconds
	 Executed 88 tests, with 0 failures (0 unexpected) in 92.956 (92.964) seconds
	 Executed 88 tests, with 0 failures (0 unexpected) in 92.956 (92.965) seconds
```
