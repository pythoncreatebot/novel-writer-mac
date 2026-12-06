## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 34.2 ms |
| 导出·读全书分段（50 万字） | 9.0 ms |
| 导出·txt（50 万字） | 5.0 ms |
| 导出·webTxt（50 万字） | 5.5 ms |
| 导出·chapterFiles（50 万字） | 54.4 ms |
| 导出·docx（50 万字） | 32.9 ms |
| 导出·pdf（50 万字） | 2392.5 ms |
| 导出·epub（50 万字） | 57.9 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 30.1 ms |
| 导入·DOCX 分章（50 万字，200 章） | 62.0 ms |
| 导入·写成新书（200 个章节文件） | 39.9 ms |
| 内存·打开并滚完 15 万字章 | 264 MB → 263 MB（+-2 MB） |
| 全书替换（3094 处，含每章留历史版本） | 33.0 ms |
| 全书替换·后台写盘和留版本剩余 | 178.2 ms |
| 全书替换回来 | 70.4 ms |
| 15 万字章·全选 | 12.5 ms |
| 15 万字章·复制全文 | 18.4 ms |
| 15 万字章·粘贴 15 万字 | 13.2 ms |
| 撤销这次大粘贴 | 26.5 ms |
| 启动·第一次加载正文字体 | 0.2 ms |
| 启动·主窗口分段 | 建视图 215 ms，放进窗口 1409 ms，主循环 170 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 410.8 ms |
| 启动·读书稿（AppModel） | 131.2 ms |
| 启动·主窗口第一次画出来 | 1796.1 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 2.44 ms · p95 4.43 ms · 最慢 34.90 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.25 ms · p95 0.58 ms · 最慢 1.96 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 1.89 ms · p95 2.44 ms · 最慢 2.93 ms（18 次） |
| 15 万字章·重做（每步） | 平均 1.72 ms · p95 1.88 ms · 最慢 1.95 ms（18 次） |
| 300万字(1200章)·平时打开 | 11.9 ms |
| 300万字·全书搜索(首次冷读/热缓存/无命中) | 9.8 ms / 9.2 ms / 3.5 ms |
| 300万字·全书体检(含错字+口头禅) | 33.7 ms |
| 300万字·单文件ZIP备份(首次/无改动跳过) | 48.4 ms / 4.7 ms |
| 人物识别：50 万字首次全书（读文件+扫描） | 14.8 ms |
| 人物识别：改一章后增量更新 | 0.4 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 67 ms |
| 打开书：首次（逐章统计字数） | 10.6 ms |
| 打开书：平时 | 3.9 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 3.08 ms · p95 6.45 ms · 最慢 7.48 ms（60 次） |
| 切到 10 万字的超长章 | 12.4 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.54 ms · p95 1.26 ms · 最慢 2.81 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.53 ms · p95 1.29 ms · 最慢 2.90 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.67 ms · p95 1.56 ms · 最慢 2.96 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.20 ms · p95 0.77 ms · 最慢 1.55 ms（200 次） |
| 10 万字章跳到末尾 | 4.3 ms |
| 10 万字章跳回开头 | 0.3 ms |
| 全书搜索·词（1404 处） | 5.0 ms |
| 全书搜索·无结果（扫完全书） | 0.8 ms |
| 全书搜索·高频字（上限 2000 处） | 13.5 ms |
| 全书搜索·正则（2000 处） | 8.0 ms |
| 全书数字数（新算法 / 旧算法） | 1.6 ms / 56.4 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.63 ms · p95 0.74 ms · 最慢 0.79 ms（20 次） |
| 自动保存·后台写盘剩余 | 6.6 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 3.19 ms · p95 8.26 ms · 最慢 13.50 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 3.93 ms · p95 8.12 ms · 最慢 86.73 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 8.06 ms · p95 16.13 ms · 最慢 24.32 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 15.31 ms · p95 20.69 ms · 最慢 32.27 ms（40 次） |
| 调用栈采样 | 200 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 2.40 ms · p95 7.63 ms · 最慢 9.33 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 2.08 ms · p95 6.41 ms · 最慢 7.38 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.270 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.952 (6.952) seconds
Test Case '-[NovelWriterTests.InvariantTests testChapterFilesExportImportRoundTrip]' passed (0.114 seconds).
Test Case '-[NovelWriterTests.InvariantTests testChineseNumberRoundTrip]' passed (2.211 seconds).
Test Case '-[NovelWriterTests.InvariantTests testDocxExportImportRoundTrip]' passed (0.086 seconds).
Test Case '-[NovelWriterTests.InvariantTests testEncodingDetectionRoundTrip]' passed (0.053 seconds).
Test Case '-[NovelWriterTests.InvariantTests testExportedXMLIsWellFormedForAnyText]' passed (2.169 seconds).
Test Case '-[NovelWriterTests.InvariantTests testFolderImportUsesNaturalOrder]' passed (0.595 seconds).
Test Case '-[NovelWriterTests.InvariantTests testHashParagraphInTxtIsKept]' passed (0.023 seconds).
Test Case '-[NovelWriterTests.InvariantTests testPlainTextExportImportRoundTrip]' passed (0.048 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWebTextExportImportRoundTrip]' passed (0.048 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWhitespaceTableMatchesFoundationExhaustive]' passed (0.013 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWordCountStringAndNSStringAgreeAndAreAdditive]' passed (0.039 seconds).
Test Case '-[NovelWriterTests.InvariantTests testZipWriterReaderRoundTrip]' passed (0.042 seconds).
	 Executed 12 tests, with 0 failures (0 unexpected) in 5.440 (5.441) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.212 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.474 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.139 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (8.887 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.601 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.150 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 10.463 (10.464) seconds
Test Case '-[NovelWriterTests.MillionWordInvariantTests testActiveSheetMutualExclusionAndFormatPanelGeometry]' passed (0.297 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testAutoPairBijectionAndIMESafety]' passed (0.025 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterMetaTrailingSpaceBufferedSummaryAndBatchVolumeDelete]' passed (0.478 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterScopedGraphSubgraphClosureAndOneHopRecall]' passed (0.031 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testCodexQuickLookupLongestMatchAndBoundarySafety]' passed (0.028 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testContinuityAndForgottenForeshadowChecks]' passed (0.108 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testDeflateZipRoundTripAndPathTraversalSafety]' passed (0.033 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testEntityCascadeRenameUpdatesAllSurfacesAndKeepsSnapshots]' passed (0.158 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testExternalConflictDetectionAndLosslessResolution]' passed (0.116 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testFastLiteralSearchEqualsRegexReference]' passed (0.181 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testForeshadowGroupingLinearEquivalence]' passed (0.011 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testIndexBijectionAndCacheCoherenceUnderRandomMutations]' passed (0.874 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMindMapLayoutIsDeterministicFiniteAndNonOverlapping]' passed (0.152 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoDetectorFindsSingleCharEditsAndNeverFlagsCanonical]' passed (0.013 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoMiddleCharExactCountAndFlatCounterClicheEquivalence]' passed (0.109 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorNeverClipsTopCJKLine]' passed (0.064 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorUndoIsolationAndIMESafety]' passed (0.116 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testParallelZipPackByteIdenticalAndFingerprintSensitivity]' passed (0.282 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testPureUTF8MemmemSearchAndContextWithEmojiAndBoundaries]' passed (0.154 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testRelationGraphIntegrityAndCascadeDelete]' passed (0.120 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testReplaceHitOnlyModifiesTargetOccurrence]' passed (0.153 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStoryScrapsPersistenceAndBackwardCompatibility]' passed (0.027 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStreakBufferedRangeExportStateAndLinksInvariants]' passed (0.018 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testThreeMillionWordPerformance]' passed (0.417 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testTieredSnapshotRetentionAndMilestoneImmunity]' passed (0.276 seconds).
	 Executed 25 tests, with 0 failures (0 unexpected) in 4.240 (4.241) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (0.786 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 0.786 (0.787) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.163 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.253 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.002 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.421 (0.422) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.093 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.219 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.283 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.377 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.067 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.033 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.090 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (0.829 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (6.590 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 14.580 (14.581) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.388 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.316 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.332 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.128 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (1.245 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.505 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.913 (2.914) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.051 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.052 (0.052) seconds
	 Executed 100 tests, with 0 failures (0 unexpected) in 87.454 (87.463) seconds
	 Executed 100 tests, with 0 failures (0 unexpected) in 87.454 (87.466) seconds
```
