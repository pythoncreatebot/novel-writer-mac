## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 资料栏本章页·12 万字章扫 300 个条目（后台） | 63.1 ms |
| 切回 10 万字章并回到末尾附近的位置 | 73.1 ms |
| 导出·读全书分段（50 万字） | 12.2 ms |
| 导出·txt（50 万字） | 4.7 ms |
| 导出·webTxt（50 万字） | 4.6 ms |
| 导出·chapterFiles（50 万字） | 114.5 ms |
| 导出·docx（50 万字） | 31.7 ms |
| 导出·pdf（50 万字） | 3398.0 ms |
| 导出·epub（50 万字） | 54.2 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 37.5 ms |
| 导入·DOCX 分章（50 万字，200 章） | 79.0 ms |
| 导入·写成新书（200 个章节文件） | 66.8 ms |
| 内存·打开并滚完 15 万字章 | 387 MB → 388 MB（+0 MB） |
| 全书替换（3094 处，含每章留历史版本） | 30.9 ms |
| 全书替换·后台写盘和留版本剩余 | 274.9 ms |
| 全书替换回来 | 18.1 ms |
| 15 万字章·全选 | 16.6 ms |
| 15 万字章·复制全文 | 14.2 ms |
| 15 万字章·粘贴 15 万字 | 11.2 ms |
| 撤销这次大粘贴 | 15.8 ms |
| 启动·第一次加载正文字体 | 0.1 ms |
| 启动·主窗口分段 | 建视图 49 ms，放进窗口 1430 ms，主循环 304 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 685.3 ms |
| 启动·读书稿（AppModel） | 23.5 ms |
| 启动·主窗口第一次画出来 | 1785.0 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 2.67 ms · p95 4.85 ms · 最慢 24.10 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.49 ms · p95 1.17 ms · 最慢 1.96 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 3.14 ms · p95 6.01 ms · 最慢 9.32 ms（18 次） |
| 15 万字章·重做（每步） | 平均 4.56 ms · p95 8.09 ms · 最慢 9.97 ms（18 次） |
| 300万字(1200章)·平时打开 | 27.4 ms |
| 300万字·全书搜索(首次冷读/热缓存/无命中) | 17.3 ms / 22.1 ms / 7.9 ms |
| 300万字·全书体检(含错字+口头禅) | 64.4 ms |
| 300万字·单文件ZIP备份(首次/无改动跳过) | 123.1 ms / 11.5 ms |
| 人物识别：50 万字首次全书（读文件+扫描） | 30.8 ms |
| 人物识别：改一章后增量更新 | 0.6 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 319 ms |
| 打开书：首次（逐章统计字数） | 31.3 ms |
| 打开书：平时 | 11.9 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 8.07 ms · p95 12.56 ms · 最慢 17.31 ms（60 次） |
| 切到 10 万字的超长章 | 18.7 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 2.29 ms · p95 5.23 ms · 最慢 14.72 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 1.46 ms · p95 3.52 ms · 最慢 7.59 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 1.69 ms · p95 4.21 ms · 最慢 6.75 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.54 ms · p95 2.40 ms · 最慢 5.29 ms（200 次） |
| 10 万字章跳到末尾 | 5.1 ms |
| 10 万字章跳回开头 | 0.4 ms |
| 全书搜索·词（1404 处） | 11.6 ms |
| 全书搜索·无结果（扫完全书） | 1.8 ms |
| 全书搜索·高频字（上限 2000 处） | 39.1 ms |
| 全书搜索·正则（2000 处） | 13.3 ms |
| 全书数字数（新算法 / 旧算法） | 2.1 ms / 64.1 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.98 ms · p95 2.64 ms · 最慢 2.76 ms（20 次） |
| 自动保存·后台写盘剩余 | 34.2 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 16.37 ms · p95 29.83 ms · 最慢 45.67 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 13.73 ms · p95 22.45 ms · 最慢 53.39 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 35.59 ms · p95 52.56 ms · 最慢 94.31 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 46.93 ms · p95 76.59 ms · 最慢 97.03 ms（40 次） |
| 调用栈采样 | 121 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 11.57 ms · p95 23.18 ms · 最慢 46.25 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 2.42 ms · p95 7.37 ms · 最慢 22.33 ms（40 次） |

## 测试结果
```
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.208 (7.210) seconds
Test Case '-[NovelWriterTests.InvariantTests testChapterFilesExportImportRoundTrip]' passed (0.088 seconds).
Test Case '-[NovelWriterTests.InvariantTests testChineseNumberRoundTrip]' passed (1.742 seconds).
Test Case '-[NovelWriterTests.InvariantTests testDocxExportImportRoundTrip]' passed (0.065 seconds).
Test Case '-[NovelWriterTests.InvariantTests testEncodingDetectionRoundTrip]' passed (0.038 seconds).
Test Case '-[NovelWriterTests.InvariantTests testExportedXMLIsWellFormedForAnyText]' passed (1.437 seconds).
Test Case '-[NovelWriterTests.InvariantTests testFolderImportUsesNaturalOrder]' passed (0.092 seconds).
Test Case '-[NovelWriterTests.InvariantTests testHashParagraphInTxtIsKept]' passed (0.025 seconds).
Test Case '-[NovelWriterTests.InvariantTests testPlainTextExportImportRoundTrip]' passed (0.044 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWebTextExportImportRoundTrip]' passed (0.052 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWhitespaceTableMatchesFoundationExhaustive]' passed (0.020 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWordCountStringAndNSStringAgreeAndAreAdditive]' passed (0.039 seconds).
Test Case '-[NovelWriterTests.InvariantTests testZipWriterReaderRoundTrip]' passed (0.028 seconds).
	 Executed 12 tests, with 0 failures (0 unexpected) in 3.669 (3.671) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.418 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.542 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.142 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (10.107 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (1.091 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.506 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 12.806 (12.807) seconds
Test Case '-[NovelWriterTests.MillionWordInvariantTests testActiveSheetMutualExclusionAndFormatPanelGeometry]' passed (0.480 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testAutoPairBijectionAndIMESafety]' passed (0.051 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterMetaTrailingSpaceBufferedSummaryAndBatchVolumeDelete]' passed (0.826 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterScopedGraphSubgraphClosureAndOneHopRecall]' passed (0.034 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testCodexQuickLookupLongestMatchAndBoundarySafety]' passed (0.016 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testContinuityAndForgottenForeshadowChecks]' passed (0.153 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testDeflateZipRoundTripAndPathTraversalSafety]' passed (0.045 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testEntityCascadeRenameUpdatesAllSurfacesAndKeepsSnapshots]' passed (0.320 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testExternalConflictDetectionAndLosslessResolution]' passed (0.245 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testFastLiteralSearchEqualsRegexReference]' passed (0.332 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testForeshadowGroupingLinearEquivalence]' passed (0.016 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testIndexBijectionAndCacheCoherenceUnderRandomMutations]' passed (1.901 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMindMapLayoutIsDeterministicFiniteAndNonOverlapping]' passed (0.211 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMotionReduceMotionComplianceAndNativeChromeRender]' passed (0.398 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoDetectorFindsSingleCharEditsAndNeverFlagsCanonical]' passed (0.026 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoMiddleCharExactCountAndFlatCounterClicheEquivalence]' passed (0.166 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorNeverClipsTopCJKLine]' passed (0.171 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorUndoIsolationAndIMESafety]' passed (0.288 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testParallelZipPackByteIdenticalAndFingerprintSensitivity]' passed (0.900 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testPureUTF8MemmemSearchAndContextWithEmojiAndBoundaries]' passed (0.404 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testRelationGraphIntegrityAndCascadeDelete]' passed (0.469 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testReplaceHitOnlyModifiesTargetOccurrence]' passed (0.489 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStoryScrapsPersistenceAndBackwardCompatibility]' passed (0.111 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStreakBufferedRangeExportStateAndLinksInvariants]' passed (0.041 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testThreeMillionWordPerformance]' passed (1.180 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testTieredSnapshotRetentionAndMilestoneImmunity]' passed (0.195 seconds).
	 Executed 26 tests, with 0 failures (0 unexpected) in 9.467 (9.476) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (2.048 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 2.048 (2.049) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.003 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.002 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.196 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.380 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.007 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.590 (0.594) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.385 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.612 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (5.363 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.974 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.165 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.093 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.154 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (3.533 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (9.663 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 22.942 (22.947) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.306 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.324 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.313 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.229 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.609 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.846 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.626 (2.628) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.038 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.038 (0.038) seconds
	 Executed 104 tests, with 0 failures (0 unexpected) in 121.008 (121.042) seconds
	 Executed 104 tests, with 0 failures (0 unexpected) in 121.008 (121.047) seconds
```
