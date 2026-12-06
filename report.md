## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 41.5 ms |
| 导出·读全书分段（50 万字） | 17.0 ms |
| 导出·txt（50 万字） | 3.9 ms |
| 导出·webTxt（50 万字） | 7.7 ms |
| 导出·chapterFiles（50 万字） | 89.2 ms |
| 导出·docx（50 万字） | 28.6 ms |
| 导出·pdf（50 万字） | 2279.1 ms |
| 导出·epub（50 万字） | 44.3 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 27.7 ms |
| 导入·DOCX 分章（50 万字，200 章） | 130.4 ms |
| 导入·写成新书（200 个章节文件） | 85.0 ms |
| 内存·打开并滚完 15 万字章 | 233 MB → 233 MB（+-1 MB） |
| 全书替换（3094 处，含每章留历史版本） | 100.3 ms |
| 全书替换·后台写盘和留版本剩余 | 639.3 ms |
| 全书替换回来 | 38.1 ms |
| 15 万字章·全选 | 16.2 ms |
| 15 万字章·复制全文 | 11.4 ms |
| 15 万字章·粘贴 15 万字 | 32.3 ms |
| 撤销这次大粘贴 | 9.7 ms |
| 启动·第一次加载正文字体 | 0.1 ms |
| 启动·主窗口分段 | 建视图 16 ms，放进窗口 1305 ms，主循环 162 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 790.6 ms |
| 启动·读书稿（AppModel） | 35.5 ms |
| 启动·主窗口第一次画出来 | 1484.5 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 2.50 ms · p95 4.77 ms · 最慢 33.72 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.29 ms · p95 0.49 ms · 最慢 2.29 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 1.67 ms · p95 1.85 ms · 最慢 1.92 ms（18 次） |
| 15 万字章·重做（每步） | 平均 1.72 ms · p95 2.05 ms · 最慢 2.12 ms（18 次） |
| 300万字(1200章)·平时打开 | 17.3 ms |
| 300万字·全书搜索(首次冷读/热缓存/无命中) | 15.7 ms / 16.0 ms / 4.1 ms |
| 300万字·全书体检(含错字+口头禅) | 45.1 ms |
| 300万字·单文件ZIP备份(首次/无改动跳过) | 72.7 ms / 5.9 ms |
| 人物识别：50 万字首次全书（读文件+扫描） | 17.7 ms |
| 人物识别：改一章后增量更新 | 0.7 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 61 ms |
| 打开书：首次（逐章统计字数） | 15.9 ms |
| 打开书：平时 | 5.8 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 3.20 ms · p95 5.05 ms · 最慢 6.18 ms（60 次） |
| 切到 10 万字的超长章 | 5.8 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 1.35 ms · p95 3.06 ms · 最慢 17.71 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.80 ms · p95 1.78 ms · 最慢 7.24 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.94 ms · p95 2.28 ms · 最慢 4.96 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.24 ms · p95 0.86 ms · 最慢 1.67 ms（200 次） |
| 10 万字章跳到末尾 | 4.9 ms |
| 10 万字章跳回开头 | 0.5 ms |
| 全书搜索·词（1404 处） | 10.7 ms |
| 全书搜索·无结果（扫完全书） | 1.1 ms |
| 全书搜索·高频字（上限 2000 处） | 28.2 ms |
| 全书搜索·正则（2000 处） | 13.1 ms |
| 全书数字数（新算法 / 旧算法） | 2.4 ms / 70.7 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.91 ms · p95 1.31 ms · 最慢 1.32 ms（20 次） |
| 自动保存·后台写盘剩余 | 17.9 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 4.95 ms · p95 12.18 ms · 最慢 14.43 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 4.12 ms · p95 9.13 ms · 最慢 104.91 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 9.25 ms · p95 19.61 ms · 最慢 27.71 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 19.37 ms · p95 26.57 ms · 最慢 37.73 ms（40 次） |
| 调用栈采样 | 124 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 7.32 ms · p95 18.06 ms · 最慢 24.76 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 2.52 ms · p95 6.28 ms · 最慢 12.32 ms（40 次） |

## 测试结果
```
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.248 (7.248) seconds
Test Case '-[NovelWriterTests.InvariantTests testChapterFilesExportImportRoundTrip]' passed (0.176 seconds).
Test Case '-[NovelWriterTests.InvariantTests testChineseNumberRoundTrip]' passed (2.395 seconds).
Test Case '-[NovelWriterTests.InvariantTests testDocxExportImportRoundTrip]' passed (0.075 seconds).
Test Case '-[NovelWriterTests.InvariantTests testEncodingDetectionRoundTrip]' passed (0.044 seconds).
Test Case '-[NovelWriterTests.InvariantTests testExportedXMLIsWellFormedForAnyText]' passed (1.839 seconds).
Test Case '-[NovelWriterTests.InvariantTests testFolderImportUsesNaturalOrder]' passed (0.140 seconds).
Test Case '-[NovelWriterTests.InvariantTests testHashParagraphInTxtIsKept]' passed (0.021 seconds).
Test Case '-[NovelWriterTests.InvariantTests testPlainTextExportImportRoundTrip]' passed (0.045 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWebTextExportImportRoundTrip]' passed (0.046 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWhitespaceTableMatchesFoundationExhaustive]' passed (0.015 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWordCountStringAndNSStringAgreeAndAreAdditive]' passed (0.050 seconds).
Test Case '-[NovelWriterTests.InvariantTests testZipWriterReaderRoundTrip]' passed (0.029 seconds).
	 Executed 12 tests, with 0 failures (0 unexpected) in 4.877 (4.878) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.256 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (1.075 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.129 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (9.039 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.642 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.151 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 11.291 (11.291) seconds
Test Case '-[NovelWriterTests.MillionWordInvariantTests testActiveSheetMutualExclusionAndFormatPanelGeometry]' passed (0.311 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testAutoPairBijectionAndIMESafety]' passed (0.027 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterMetaTrailingSpaceBufferedSummaryAndBatchVolumeDelete]' passed (0.572 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterScopedGraphSubgraphClosureAndOneHopRecall]' passed (0.020 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testCodexQuickLookupLongestMatchAndBoundarySafety]' passed (0.013 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testContinuityAndForgottenForeshadowChecks]' passed (0.127 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testDeflateZipRoundTripAndPathTraversalSafety]' passed (0.032 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testEntityCascadeRenameUpdatesAllSurfacesAndKeepsSnapshots]' passed (0.232 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testExternalConflictDetectionAndLosslessResolution]' passed (0.176 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testFastLiteralSearchEqualsRegexReference]' passed (0.233 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testForeshadowGroupingLinearEquivalence]' passed (0.012 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testIndexBijectionAndCacheCoherenceUnderRandomMutations]' passed (1.099 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMindMapLayoutIsDeterministicFiniteAndNonOverlapping]' passed (0.134 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMotionReduceMotionComplianceAndNativeChromeRender]' passed (0.241 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoDetectorFindsSingleCharEditsAndNeverFlagsCanonical]' passed (0.020 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoMiddleCharExactCountAndFlatCounterClicheEquivalence]' passed (0.102 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorNeverClipsTopCJKLine]' passed (0.074 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorUndoIsolationAndIMESafety]' passed (0.124 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testParallelZipPackByteIdenticalAndFingerprintSensitivity]' passed (0.356 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testPureUTF8MemmemSearchAndContextWithEmojiAndBoundaries]' passed (0.211 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testRelationGraphIntegrityAndCascadeDelete]' passed (0.253 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testReplaceHitOnlyModifiesTargetOccurrence]' passed (0.297 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStoryScrapsPersistenceAndBackwardCompatibility]' passed (0.041 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStreakBufferedRangeExportStateAndLinksInvariants]' passed (0.023 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testThreeMillionWordPerformance]' passed (0.728 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testTieredSnapshotRetentionAndMilestoneImmunity]' passed (0.297 seconds).
	 Executed 26 tests, with 0 failures (0 unexpected) in 5.755 (5.757) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (0.786 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 0.786 (0.786) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.208 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.002 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.300 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.002 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.513 (0.514) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.092 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.222 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.977 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.479 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.077 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.061 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.126 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (1.014 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (7.712 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 16.761 (16.762) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.340 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.575 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.534 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.273 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.676 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.637 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 3.037 (3.038) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.041 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.041 (0.042) seconds
	 Executed 101 tests, with 0 failures (0 unexpected) in 94.172 (94.182) seconds
	 Executed 101 tests, with 0 failures (0 unexpected) in 94.172 (94.183) seconds
```
