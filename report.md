## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 44.5 ms |
| 导出·读全书分段（50 万字） | 9.2 ms |
| 导出·txt（50 万字） | 8.6 ms |
| 导出·webTxt（50 万字） | 7.5 ms |
| 导出·chapterFiles（50 万字） | 79.5 ms |
| 导出·docx（50 万字） | 33.8 ms |
| 导出·pdf（50 万字） | 2070.5 ms |
| 导出·epub（50 万字） | 42.8 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 18.3 ms |
| 导入·DOCX 分章（50 万字，200 章） | 68.7 ms |
| 导入·写成新书（200 个章节文件） | 66.0 ms |
| 内存·打开并滚完 15 万字章 | 219 MB → 220 MB（+1 MB） |
| 全书替换（3094 处，含每章留历史版本） | 39.9 ms |
| 全书替换·后台写盘和留版本剩余 | 163.4 ms |
| 全书替换回来 | 34.1 ms |
| 15 万字章·全选 | 20.1 ms |
| 15 万字章·复制全文 | 53.1 ms |
| 15 万字章·粘贴 15 万字 | 32.0 ms |
| 撤销这次大粘贴 | 39.1 ms |
| 启动·第一次加载正文字体 | 0.1 ms |
| 启动·主窗口分段 | 建视图 57 ms，放进窗口 1280 ms，主循环 167 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 334.2 ms |
| 启动·读书稿（AppModel） | 23.9 ms |
| 启动·主窗口第一次画出来 | 1504.9 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 3.05 ms · p95 4.84 ms · 最慢 30.13 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.50 ms · p95 1.33 ms · 最慢 3.86 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 2.91 ms · p95 4.81 ms · 最慢 5.07 ms（18 次） |
| 15 万字章·重做（每步） | 平均 2.72 ms · p95 4.35 ms · 最慢 4.84 ms（18 次） |
| 300万字(1200章)·平时打开 | 25.4 ms |
| 300万字·全书搜索(首次冷读/热缓存/无命中) | 19.5 ms / 18.2 ms / 6.5 ms |
| 300万字·全书体检(含错字+口头禅) | 46.4 ms |
| 300万字·单文件ZIP备份(首次/无改动跳过) | 107.7 ms / 9.9 ms |
| 人物识别：50 万字首次全书（读文件+扫描） | 27.9 ms |
| 人物识别：改一章后增量更新 | 0.6 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 99 ms |
| 打开书：首次（逐章统计字数） | 10.6 ms |
| 打开书：平时 | 4.4 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 4.87 ms · p95 8.43 ms · 最慢 24.24 ms（60 次） |
| 切到 10 万字的超长章 | 8.9 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 1.04 ms · p95 2.73 ms · 最慢 6.66 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 1.01 ms · p95 2.50 ms · 最慢 6.43 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 1.09 ms · p95 2.75 ms · 最慢 5.55 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.37 ms · p95 1.69 ms · 最慢 3.50 ms（200 次） |
| 10 万字章跳到末尾 | 6.4 ms |
| 10 万字章跳回开头 | 1.2 ms |
| 全书搜索·词（1404 处） | 10.9 ms |
| 全书搜索·无结果（扫完全书） | 1.7 ms |
| 全书搜索·高频字（上限 2000 处） | 34.8 ms |
| 全书搜索·正则（2000 处） | 12.7 ms |
| 全书数字数（新算法 / 旧算法） | 2.0 ms / 67.1 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 1.35 ms · p95 2.69 ms · 最慢 2.81 ms（20 次） |
| 自动保存·后台写盘剩余 | 12.9 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 7.68 ms · p95 17.16 ms · 最慢 31.20 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 6.37 ms · p95 16.37 ms · 最慢 152.64 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 13.04 ms · p95 26.78 ms · 最慢 48.75 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 29.20 ms · p95 52.60 ms · 最慢 66.13 ms（40 次） |
| 调用栈采样 | 155 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 4.26 ms · p95 10.69 ms · 最慢 11.69 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 2.20 ms · p95 5.89 ms · 最慢 11.70 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.226 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (4.786 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.032 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.027 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.228 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.299 (6.300) seconds
Test Case '-[NovelWriterTests.InvariantTests testChapterFilesExportImportRoundTrip]' passed (0.112 seconds).
Test Case '-[NovelWriterTests.InvariantTests testChineseNumberRoundTrip]' passed (2.173 seconds).
Test Case '-[NovelWriterTests.InvariantTests testDocxExportImportRoundTrip]' passed (0.084 seconds).
Test Case '-[NovelWriterTests.InvariantTests testEncodingDetectionRoundTrip]' passed (0.049 seconds).
Test Case '-[NovelWriterTests.InvariantTests testExportedXMLIsWellFormedForAnyText]' passed (1.853 seconds).
Test Case '-[NovelWriterTests.InvariantTests testFolderImportUsesNaturalOrder]' passed (0.089 seconds).
Test Case '-[NovelWriterTests.InvariantTests testHashParagraphInTxtIsKept]' passed (0.022 seconds).
Test Case '-[NovelWriterTests.InvariantTests testPlainTextExportImportRoundTrip]' passed (0.045 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWebTextExportImportRoundTrip]' passed (0.048 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWhitespaceTableMatchesFoundationExhaustive]' passed (0.016 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWordCountStringAndNSStringAgreeAndAreAdditive]' passed (0.044 seconds).
Test Case '-[NovelWriterTests.InvariantTests testZipWriterReaderRoundTrip]' passed (0.030 seconds).
	 Executed 12 tests, with 0 failures (0 unexpected) in 4.565 (4.566) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.207 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.490 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.306 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (8.634 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.803 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.219 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 10.659 (10.660) seconds
Test Case '-[NovelWriterTests.MillionWordInvariantTests testActiveSheetMutualExclusionAndFormatPanelGeometry]' passed (0.444 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testAutoPairBijectionAndIMESafety]' passed (0.053 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterMetaTrailingSpaceBufferedSummaryAndBatchVolumeDelete]' passed (0.694 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterScopedGraphSubgraphClosureAndOneHopRecall]' passed (0.022 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testDeflateZipRoundTripAndPathTraversalSafety]' passed (0.043 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testExternalConflictDetectionAndLosslessResolution]' passed (0.177 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testFastLiteralSearchEqualsRegexReference]' passed (0.244 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testForeshadowGroupingLinearEquivalence]' passed (0.014 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testIndexBijectionAndCacheCoherenceUnderRandomMutations]' passed (1.465 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMindMapLayoutIsDeterministicFiniteAndNonOverlapping]' passed (0.172 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoDetectorFindsSingleCharEditsAndNeverFlagsCanonical]' passed (0.012 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoMiddleCharExactCountAndFlatCounterClicheEquivalence]' passed (0.133 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorNeverClipsTopCJKLine]' passed (0.174 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorUndoIsolationAndIMESafety]' passed (0.152 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testParallelZipPackByteIdenticalAndFingerprintSensitivity]' passed (0.591 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testPureUTF8MemmemSearchAndContextWithEmojiAndBoundaries]' passed (0.386 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testRelationGraphIntegrityAndCascadeDelete]' passed (0.349 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testReplaceHitOnlyModifiesTargetOccurrence]' passed (0.503 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStreakBufferedRangeExportStateAndLinksInvariants]' passed (0.067 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testThreeMillionWordPerformance]' passed (1.033 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testTieredSnapshotRetentionAndMilestoneImmunity]' passed (0.374 seconds).
	 Executed 21 tests, with 0 failures (0 unexpected) in 7.102 (7.105) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (1.312 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 1.312 (1.313) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.134 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.014 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.490 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.002 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.641 (0.641) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.142 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.345 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.549 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.532 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.114 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.069 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.125 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (1.461 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (7.150 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 16.488 (16.489) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.232 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.319 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.224 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.256 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.632 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.470 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.133 (2.134) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.038 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.038 (0.038) seconds
	 Executed 96 tests, with 0 failures (0 unexpected) in 87.453 (87.464) seconds
	 Executed 96 tests, with 0 failures (0 unexpected) in 87.453 (87.467) seconds
```
