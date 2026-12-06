## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 44.0 ms |
| 导出·读全书分段（50 万字） | 29.9 ms |
| 导出·txt（50 万字） | 9.7 ms |
| 导出·webTxt（50 万字） | 8.7 ms |
| 导出·chapterFiles（50 万字） | 267.8 ms |
| 导出·docx（50 万字） | 72.0 ms |
| 导出·pdf（50 万字） | 3027.1 ms |
| 导出·epub（50 万字） | 66.0 ms |
| 导出·PDF 页数 | 801 页 |
| 导入·TXT 分章（50 万字，200 章） | 28.8 ms |
| 导入·DOCX 分章（50 万字，200 章） | 90.2 ms |
| 导入·写成新书（200 个章节文件） | 140.6 ms |
| 内存·打开并滚完 15 万字章 | 258 MB → 256 MB（+-2 MB） |
| 全书替换（3094 处，含每章留历史版本） | 53.9 ms |
| 全书替换·后台写盘和留版本剩余 | 160.5 ms |
| 全书替换回来 | 44.6 ms |
| 15 万字章·全选 | 13.1 ms |
| 15 万字章·复制全文 | 22.5 ms |
| 15 万字章·粘贴 15 万字 | 12.5 ms |
| 撤销这次大粘贴 | 22.2 ms |
| 启动·第一次加载正文字体 | 0.0 ms |
| 启动·主窗口分段 | 建视图 27 ms，放进窗口 863 ms，主循环 167 ms，布局 0 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 258.2 ms |
| 启动·读书稿（AppModel） | 9.2 ms |
| 启动·主窗口第一次画出来 | 1059.1 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 2.51 ms · p95 4.83 ms · 最慢 27.74 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.48 ms · p95 1.43 ms · 最慢 5.05 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 2.89 ms · p95 5.03 ms · 最慢 5.83 ms（18 次） |
| 15 万字章·重做（每步） | 平均 2.78 ms · p95 5.69 ms · 最慢 6.07 ms（18 次） |
| 人物识别：50 万字首次全书（读文件+扫描） | 18.3 ms |
| 人物识别：改一章后增量更新 | 0.5 ms |
| 人物识别：系统中文词库 | 不可用（只用规则） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 73 ms |
| 打开书：首次（逐章统计字数） | 14.5 ms |
| 打开书：平时 | 5.9 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 2.68 ms · p95 4.28 ms · 最慢 6.28 ms（60 次） |
| 切到 10 万字的超长章 | 6.2 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.73 ms · p95 1.78 ms · 最慢 4.91 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.66 ms · p95 1.85 ms · 最慢 3.27 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.85 ms · p95 2.24 ms · 最慢 4.81 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.25 ms · p95 0.94 ms · 最慢 4.50 ms（200 次） |
| 10 万字章跳到末尾 | 11.3 ms |
| 10 万字章跳回开头 | 0.5 ms |
| 全书搜索·词（1404 处） | 30.4 ms |
| 全书搜索·无结果（扫完全书） | 18.0 ms |
| 全书搜索·高频字（上限 2000 处） | 6.3 ms |
| 全书搜索·正则（2000 处） | 19.0 ms |
| 全书数字数（新算法 / 旧算法） | 4.0 ms / 58.2 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.3 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.89 ms · p95 1.64 ms · 最慢 1.77 ms（20 次） |
| 自动保存·后台写盘剩余 | 3.2 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 5.69 ms · p95 12.79 ms · 最慢 23.27 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 4.88 ms · p95 15.20 ms · 最慢 116.12 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 7.59 ms · p95 16.26 ms · 最慢 19.48 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 22.82 ms · p95 30.80 ms · 最慢 73.71 ms（40 次） |
| 调用栈采样 | 163 次切章，见 profile-switch.txt |
| 章节列表·跳着切章（200 章，要滚动） | 平均 3.97 ms · p95 10.25 ms · 最慢 11.69 ms（40 次） |
| 章节列表·点相邻章（200 章） | 平均 2.20 ms · p95 6.38 ms · 最慢 10.01 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.BugPropertyTests testImportIntoEmptyBookReplacesPlaceholder]' passed (0.186 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testKangxiRadicalsNormalizeToHanExhaustive]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testNewChapterContinuesNearestNumbering]' passed (0.111 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testNotesAndManifestJSONRoundTrip]' passed (0.025 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testNumericChapterTitles]' passed (0.073 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testOldAndNewerJSONStillDecode]' passed (0.059 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testPDFOutlinePointsEveryEntryToItsOwnPage]' passed (0.044 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testPDFOutlineTitlesMatchDespiteKangxiAndSpaces]' passed (0.024 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testReadAfterBackgroundWriteSeesLatest]' passed (0.446 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testRenumberIsIdempotentAndCheckFindsNoGaps]' passed (0.237 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testReplaceAllMatchesReferenceAndReloadsOnlyWhenNeeded]' passed (0.508 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testSnapshotsKeepEveryDistinctVersion]' passed (1.237 seconds).
Test Case '-[NovelWriterTests.BugPropertyTests testSplitAnywhereThenMergeKeepsText]' passed (3.085 seconds).
	 Executed 21 tests, with 0 failures (0 unexpected) in 8.131 (8.132) seconds
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (1.164 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.127 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.292 (1.292) seconds
Test Case '-[NovelWriterTests.ExportImportPerfTests testExportAndImportBigBook]' passed (37.180 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 37.180 (37.180) seconds
Test Case '-[NovelWriterTests.ImportSpeedupTests testFirstCharPrefilterIsExact]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.ImportSpeedupTests testSplitLinesMatchesEnumerateLines]' passed (0.025 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.025 (0.025) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.298 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.037 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.045 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.035 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.246 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.660 (6.661) seconds
Test Case '-[NovelWriterTests.InvariantTests testChapterFilesExportImportRoundTrip]' passed (0.146 seconds).
Test Case '-[NovelWriterTests.InvariantTests testChineseNumberRoundTrip]' passed (5.281 seconds).
Test Case '-[NovelWriterTests.InvariantTests testDocxExportImportRoundTrip]' passed (0.139 seconds).
Test Case '-[NovelWriterTests.InvariantTests testEncodingDetectionRoundTrip]' passed (0.073 seconds).
Test Case '-[NovelWriterTests.InvariantTests testExportedXMLIsWellFormedForAnyText]' passed (2.250 seconds).
Test Case '-[NovelWriterTests.InvariantTests testFolderImportUsesNaturalOrder]' passed (0.120 seconds).
Test Case '-[NovelWriterTests.InvariantTests testHashParagraphInTxtIsKept]' passed (0.021 seconds).
Test Case '-[NovelWriterTests.InvariantTests testPlainTextExportImportRoundTrip]' passed (0.046 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWebTextExportImportRoundTrip]' passed (0.046 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWhitespaceTableMatchesFoundationExhaustive]' passed (0.014 seconds).
Test Case '-[NovelWriterTests.InvariantTests testWordCountStringAndNSStringAgreeAndAreAdditive]' passed (0.039 seconds).
Test Case '-[NovelWriterTests.InvariantTests testZipWriterReaderRoundTrip]' passed (0.033 seconds).
	 Executed 12 tests, with 0 failures (0 unexpected) in 8.208 (8.209) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.295 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.424 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.133 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (8.042 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.661 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.244 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 9.800 (9.800) seconds
Test Case '-[NovelWriterTests.PDFOutlineTests testComputedPagesMatchTextSearch]' passed (0.836 seconds).
	 Executed 1 test, with 0 failures (0 unexpected) in 0.836 (0.837) seconds
Test Case '-[NovelWriterTests.PeopleDetectorTests testDialogueNamesWithoutSurname]' passed (0.002 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testFindsNamesInSample]' passed (0.000 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testIncrementalUpdate]' passed (0.116 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testOldNotesStillDecode]' passed (0.002 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPendingSkipsKnownAndIgnored]' passed (0.001 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testPerformanceHalfMillion]' passed (0.299 seconds).
Test Case '-[NovelWriterTests.PeopleDetectorTests testTestBookNames]' passed (0.002 seconds).
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.422 (0.422) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.103 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.189 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.325 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.353 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.100 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.087 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.104 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (0.972 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (6.522 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 14.755 (14.756) seconds
Test Case '-[NovelWriterTests.SidebarTests testCountsRefreshAfterSave]' passed (0.279 seconds).
Test Case '-[NovelWriterTests.SidebarTests testDragMovesChapter]' passed (0.332 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSelectionSyncsBothWays]' passed (0.261 seconds).
Test Case '-[NovelWriterTests.SidebarTests testShowsVolumesAndChaptersInOrder]' passed (0.169 seconds).
Test Case '-[NovelWriterTests.SidebarTests testStructureChangesReloadList]' passed (0.661 seconds).
Test Case '-[NovelWriterTests.SidebarTests testSwitchCost]' passed (0.475 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 2.177 (2.178) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.049 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.050 (0.050) seconds
	 Executed 75 tests, with 0 failures (0 unexpected) in 90.723 (90.731) seconds
	 Executed 75 tests, with 0 failures (0 unexpected) in 90.723 (90.733) seconds
```
