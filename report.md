## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 57.7 ms |
| 导出·读全书分段（50 万字） | 18.4 ms |
| 导出·txt（50 万字） | 5.1 ms |
| 导出·webTxt（50 万字） | 15.7 ms |
| 导出·chapterFiles（50 万字） | 154.0 ms |
| 导出·docx（50 万字） | 58.4 ms |
| 导出·pdf（50 万字） | 3592.5 ms |
| 导出·epub（50 万字） | 163.2 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 31.4 ms |
| 导入·DOCX 分章（50 万字，200 章） | 82.2 ms |
| 导入·写成新书（200 个章节文件） | 75.0 ms |
| 内存·打开并滚完 15 万字章 | 281 MB → 279 MB（+-2 MB） |
| 全书替换（3094 处，含每章留历史版本） | 48.2 ms |
| 全书替换·后台写盘和留版本剩余 | 319.4 ms |
| 全书替换回来 | 44.1 ms |
| 15 万字章·全选 | 13.5 ms |
| 15 万字章·复制全文 | 18.5 ms |
| 15 万字章·粘贴 15 万字 | 12.9 ms |
| 撤销这次大粘贴 | 26.4 ms |
| 启动·第一次加载正文字体 | 0.2 ms |
| 启动·主窗口分段 | 建视图 54 ms，放进窗口 1517 ms，主循环 225 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 591.2 ms |
| 启动·读书稿（AppModel） | 62.4 ms |
| 启动·主窗口第一次画出来 | 1798.5 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 2.47 ms · p95 4.90 ms · 最慢 27.58 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.35 ms · p95 0.84 ms · 最慢 4.32 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 2.00 ms · p95 2.53 ms · 最慢 2.88 ms（18 次） |
| 15 万字章·重做（每步） | 平均 1.85 ms · p95 2.03 ms · 最慢 2.14 ms（18 次） |
| 300万字(1200章)·平时打开 | 20.6 ms |
| 300万字·全书搜索(首次冷读/热缓存/无命中) | 17.0 ms / 16.0 ms / 5.3 ms |
| 300万字·全书体检(含错字+口头禅) | 55.0 ms |
| 300万字·单文件ZIP备份(首次/无改动跳过) | 75.7 ms / 13.7 ms |
| 人物识别：50 万字首次全书（读文件+扫描） | 25.3 ms |
| 人物识别：改一章后增量更新 | 1.3 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 111 ms |
| 打开书：首次（逐章统计字数） | 19.5 ms |
| 打开书：平时 | 4.7 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 5.47 ms · p95 8.68 ms · 最慢 16.68 ms（60 次） |
| 切到 10 万字的超长章 | 8.2 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 1.34 ms · p95 2.74 ms · 最慢 4.40 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 1.05 ms · p95 2.59 ms · 最慢 5.40 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.90 ms · p95 2.25 ms · 最慢 4.20 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.29 ms · p95 1.09 ms · 最慢 3.71 ms（200 次） |
| 10 万字章跳到末尾 | 4.8 ms |
| 10 万字章跳回开头 | 0.3 ms |
| 全书搜索·词（1404 处） | 6.8 ms |
| 全书搜索·无结果（扫完全书） | 0.9 ms |
| 全书搜索·高频字（上限 2000 处） | 27.5 ms |
| 全书搜索·正则（2000 处） | 12.6 ms |
| 全书数字数（新算法 / 旧算法） | 1.6 ms / 67.1 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.68 ms · p95 1.03 ms · 最慢 1.30 ms（20 次） |
| 自动保存·后台写盘剩余 | 23.0 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 3.64 ms · p95 11.92 ms · 最慢 16.88 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 4.63 ms · p95 7.93 ms · 最慢 117.62 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 11.29 ms · p95 28.58 ms · 最慢 43.40 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 30.99 ms · p95 48.08 ms · 最慢 64.82 ms（40 次） |
| 调用栈采样 | 153 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 6.13 ms · p95 15.68 ms · 最慢 19.60 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 2.77 ms · p95 7.40 ms · 最慢 13.73 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.361 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.002 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.068 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.046 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.300 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.778 (6.779) seconds
Test Case '-[NovelWriterTests.InvariantTests testChapterFilesExportImportRoundTrip]' passed (0.243 seconds).
Test Case '-[NovelWriterTests.InvariantTests testChineseNumberRoundTrip]' passed (3.097 seconds).
Test Case '-[NovelWriterTests.InvariantTests testDocxExportImportRoundTrip]' passed (0.153 seconds).
Test Case '-[NovelWriterTests.InvariantTests testEncodingDetectionRoundTrip]' passed (0.088 seconds).
Test Case '-[NovelWriterTests.InvariantTests testExportedXMLIsWellFormedForAnyText]' passed (2.786 seconds).
Test Case '-[NovelWriterTests.InvariantTests testFolderImportUsesNaturalOrder]' passed (0.180 seconds).
Test Case '-[NovelWriterTests.InvariantTests testHashParagraphInTxtIsKept]' passed (0.025 seconds).
Test Case '-[NovelWriterTests.InvariantTests testPlainTextExportImportRoundTrip]' passed (0.066 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWebTextExportImportRoundTrip]' passed (0.052 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWhitespaceTableMatchesFoundationExhaustive]' passed (0.022 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWordCountStringAndNSStringAgreeAndAreAdditive]' passed (0.053 seconds).
Test Case '-[NovelWriterTests.InvariantTests testZipWriterReaderRoundTrip]' passed (0.037 seconds).
	 Executed 12 tests, with 0 failures (0 unexpected) in 6.802 (6.803) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.294 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.708 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.157 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (9.173 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.649 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.203 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 11.184 (11.185) seconds
Test Case '-[NovelWriterTests.MillionWordInvariantTests testActiveSheetMutualExclusionAndFormatPanelGeometry]' passed (0.360 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testAutoPairBijectionAndIMESafety]' passed (0.029 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterMetaTrailingSpaceBufferedSummaryAndBatchVolumeDelete]' passed (0.682 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testChapterScopedGraphSubgraphClosureAndOneHopRecall]' passed (0.021 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testDeflateZipRoundTripAndPathTraversalSafety]' passed (0.030 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testExternalConflictDetectionAndLosslessResolution]' passed (0.220 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testFastLiteralSearchEqualsRegexReference]' passed (0.217 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testForeshadowGroupingLinearEquivalence]' passed (0.011 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testIndexBijectionAndCacheCoherenceUnderRandomMutations]' passed (1.209 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testMindMapLayoutIsDeterministicFiniteAndNonOverlapping]' passed (0.149 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoDetectorFindsSingleCharEditsAndNeverFlagsCanonical]' passed (0.011 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNameTypoMiddleCharExactCountAndFlatCounterClicheEquivalence]' passed (0.144 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorNeverClipsTopCJKLine]' passed (0.083 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testNoteTextEditorUndoIsolationAndIMESafety]' passed (0.141 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testParallelZipPackByteIdenticalAndFingerprintSensitivity]' passed (0.490 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testPureUTF8MemmemSearchAndContextWithEmojiAndBoundaries]' passed (0.284 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testRelationGraphIntegrityAndCascadeDelete]' passed (0.417 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testReplaceHitOnlyModifiesTargetOccurrence]' passed (0.281 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testStreakBufferedRangeExportStateAndLinksInvariants]' passed (0.027 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testThreeMillionWordPerformance]' passed (0.705 seconds).
Test Case '-[NovelWriterTests.MillionWordInvariantTests testTieredSnapshotRetentionAndMilestoneImmunity]' passed (0.266 seconds).
	 Executed 21 tests, with 0 failures (0 unexpected) in 5.778 (5.780) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (1.271 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 1.271 (1.271) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.177 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.002 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.584 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.002 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.767 (0.768) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.156 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.395 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (5.095 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.487 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.088 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.055 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.120 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (1.073 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (7.920 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 17.391 (17.393) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.233 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.550 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.434 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.267 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (1.079 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.587 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 3.151 (3.151) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.047 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.047 (0.047) seconds
	 Executed 96 tests, with 0 failures (0 unexpected) in 111.774 (111.786) seconds
	 Executed 96 tests, with 0 failures (0 unexpected) in 111.774 (111.791) seconds
```
