## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 资料栏本章页·12 万字章扫 300 个条目（后台） | 96.9 ms |
| 切回 10 万字章并回到末尾附近的位置 | 60.0 ms |
| 导出·读全书分段（50 万字） | 14.8 ms |
| 导出·txt（50 万字） | 5.5 ms |
| 导出·webTxt（50 万字） | 5.1 ms |
| 导出·chapterFiles（50 万字） | 173.7 ms |
| 导出·docx（50 万字） | 75.6 ms |
| 导出·pdf（50 万字） | 3718.1 ms |
| 导出·epub（50 万字） | 60.7 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 38.2 ms |
| 导入·DOCX 分章（50 万字，200 章） | 71.0 ms |
| 导入·写成新书（200 个章节文件） | 53.5 ms |
| 内存·打开并滚完 15 万字章 | 348 MB → 346 MB（+-2 MB） |
| 全书替换（3094 处，含每章留历史版本） | 27.5 ms |
| 全书替换·后台写盘和留版本剩余 | 311.9 ms |
| 全书替换回来 | 20.1 ms |
| 15 万字章·全选 | 17.1 ms |
| 15 万字章·复制全文 | 21.5 ms |
| 15 万字章·粘贴 15 万字 | 15.1 ms |
| 撤销这次大粘贴 | 9.8 ms |
| 启动·第一次加载正文字体 | 0.1 ms |
| 启动·主窗口分段 | 建视图 63 ms，放进窗口 1688 ms，主循环 455 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 1293.9 ms |
| 启动·读书稿（AppModel） | 28.0 ms |
| 启动·主窗口第一次画出来 | 2207.9 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 3.23 ms · p95 6.13 ms · 最慢 27.19 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.62 ms · p95 1.39 ms · 最慢 4.33 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 2.52 ms · p95 3.48 ms · 最慢 3.68 ms（18 次） |
| 15 万字章·重做（每步） | 平均 3.45 ms · p95 6.47 ms · 最慢 6.70 ms（18 次） |
| 300万字(1200章)·平时打开 | 29.7 ms |
| 300万字·全书搜索(首次冷读/热缓存/无命中) | 16.3 ms / 11.8 ms / 3.6 ms |
| 300万字·全书体检(含错字+口头禅) | 44.9 ms |
| 300万字·单文件ZIP备份(首次/无改动跳过) | 97.6 ms / 7.6 ms |
| 人物识别：50 万字首次全书（读文件+扫描） | 19.7 ms |
| 人物识别：改一章后增量更新 | 1.0 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 123 ms |
| 打开书：首次（逐章统计字数） | 15.3 ms |
| 打开书：平时 | 6.1 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 4.78 ms · p95 9.18 ms · 最慢 9.94 ms（60 次） |
| 切到 10 万字的超长章 | 12.7 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.79 ms · p95 2.31 ms · 最慢 4.81 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.63 ms · p95 1.36 ms · 最慢 4.36 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.89 ms · p95 2.25 ms · 最慢 5.36 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.34 ms · p95 1.28 ms · 最慢 3.21 ms（200 次） |
| 10 万字章跳到末尾 | 8.4 ms |
| 10 万字章跳回开头 | 0.9 ms |
| 全书搜索·词（1404 处） | 9.9 ms |
| 全书搜索·无结果（扫完全书） | 1.5 ms |
| 全书搜索·高频字（上限 2000 处） | 22.0 ms |
| 全书搜索·正则（2000 处） | 12.8 ms |
| 全书数字数（新算法 / 旧算法） | 4.3 ms / 38.8 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.91 ms · p95 1.57 ms · 最慢 2.45 ms（20 次） |
| 自动保存·后台写盘剩余 | 16.1 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 12.21 ms · p95 24.78 ms · 最慢 28.21 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 11.73 ms · p95 16.47 ms · 最慢 34.14 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 38.07 ms · p95 70.78 ms · 最慢 84.48 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 50.56 ms · p95 73.75 ms · 最慢 83.53 ms（40 次） |
| 调用栈采样 | 124 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 7.64 ms · p95 12.94 ms · 最慢 19.64 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 2.48 ms · p95 6.71 ms · 最慢 17.37 ms（40 次） |

## 测试结果
```
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.557 (7.568) seconds
Test Case '-[NovelWriterTests.InvariantTests testChapterFilesExportImportRoundTrip]' passed (0.149 seconds).
Test Case '-[NovelWriterTests.InvariantTests testChineseNumberRoundTrip]' passed (2.636 seconds).
Test Case '-[NovelWriterTests.InvariantTests testDocxExportImportRoundTrip]' passed (0.166 seconds).
Test Case '-[NovelWriterTests.InvariantTests testEncodingDetectionRoundTrip]' passed (0.058 seconds).
Test Case '-[NovelWriterTests.InvariantTests testExportedXMLIsWellFormedForAnyText]' passed (2.521 seconds).
Test Case '-[NovelWriterTests.InvariantTests testFolderImportUsesNaturalOrder]' passed (0.133 seconds).
Test Case '-[NovelWriterTests.InvariantTests testHashParagraphInTxtIsKept]' passed (0.020 seconds).
Test Case '-[NovelWriterTests.InvariantTests testPlainTextExportImportRoundTrip]' passed (0.048 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWebTextExportImportRoundTrip]' passed (0.047 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWhitespaceTableMatchesFoundationExhaustive]' passed (0.018 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWordCountStringAndNSStringAgreeAndAreAdditive]' passed (0.051 seconds).
Test Case '-[NovelWriterTests.InvariantTests testZipWriterReaderRoundTrip]' passed (0.045 seconds).
	 Executed 12 tests, with 0 failures (0 unexpected) in 5.894 (5.896) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.427 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.578 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.138 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (14.244 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (1.343 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.387 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 17.116 (17.118) seconds
Test Case '-[NovelWriterTests.MillionWordInvariantTests testActiveSheetMutualExclusionAndFormatPanelGeometry]' passed (0.703 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testAutoPairBijectionAndIMESafety]' passed (0.077 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterMetaTrailingSpaceBufferedSummaryAndBatchVolumeDelete]' passed (0.963 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterScopedGraphSubgraphClosureAndOneHopRecall]' passed (0.023 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testCodexQuickLookupLongestMatchAndBoundarySafety]' passed (0.020 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testContinuityAndForgottenForeshadowChecks]' passed (0.151 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testDeflateZipRoundTripAndPathTraversalSafety]' passed (0.045 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testEntityCascadeRenameUpdatesAllSurfacesAndKeepsSnapshots]' passed (0.333 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testExternalConflictDetectionAndLosslessResolution]' passed (0.189 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testFastLiteralSearchEqualsRegexReference]' passed (0.301 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testForeshadowGroupingLinearEquivalence]' passed (0.019 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testIndexBijectionAndCacheCoherenceUnderRandomMutations]' passed (1.856 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMindMapLayoutIsDeterministicFiniteAndNonOverlapping]' passed (0.223 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMotionReduceMotionComplianceAndNativeChromeRender]' passed (0.311 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoDetectorFindsSingleCharEditsAndNeverFlagsCanonical]' passed (0.013 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoMiddleCharExactCountAndFlatCounterClicheEquivalence]' passed (0.142 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorNeverClipsTopCJKLine]' passed (0.135 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorUndoIsolationAndIMESafety]' passed (0.258 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testParallelZipPackByteIdenticalAndFingerprintSensitivity]' passed (0.738 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testPureUTF8MemmemSearchAndContextWithEmojiAndBoundaries]' passed (0.389 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testRelationGraphIntegrityAndCascadeDelete]' passed (0.310 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testReplaceHitOnlyModifiesTargetOccurrence]' passed (0.436 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStoryScrapsPersistenceAndBackwardCompatibility]' passed (0.099 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStreakBufferedRangeExportStateAndLinksInvariants]' passed (0.026 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testThreeMillionWordPerformance]' passed (1.061 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testTieredSnapshotRetentionAndMilestoneImmunity]' passed (0.151 seconds).
	 Executed 26 tests, with 0 failures (0 unexpected) in 8.970 (8.979) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (1.031 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 1.031 (1.031) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.002 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.169 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.233 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.004 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.410 (0.412) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.155 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.341 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.808 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.386 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.126 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.057 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.094 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (3.113 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (9.043 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 20.122 (20.124) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.295 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.286 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.301 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.161 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.619 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.642 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.304 (2.306) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.038 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.038 (0.038) seconds
	 Executed 104 tests, with 0 failures (0 unexpected) in 134.712 (134.753) seconds
	 Executed 104 tests, with 0 failures (0 unexpected) in 134.712 (134.772) seconds
```
