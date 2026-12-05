## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 131 ms |
| 打开书：首次（逐章统计字数） | 17.1 ms |
| 打开书：平时 | 11.4 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 7.44 ms · p95 16.58 ms · 最慢 19.98 ms（60 次） |
| 切到 10 万字的超长章 | 10.4 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 1.19 ms · p95 2.09 ms · 最慢 113.32 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.73 ms · p95 2.08 ms · 最慢 5.58 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.81 ms · p95 1.91 ms · 最慢 7.05 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.24 ms · p95 0.92 ms · 最慢 1.94 ms（200 次） |
| 10 万字章跳到末尾 | 5.2 ms |
| 10 万字章跳回开头 | 0.4 ms |
| 全书搜索·词（1404 处） | 27.1 ms |
| 全书搜索·无结果（扫完全书） | 15.6 ms |
| 全书搜索·高频字（上限 2000 处） | 6.1 ms |
| 全书搜索·正则（2000 处） | 12.8 ms |
| 全书数字数（新算法 / 旧算法） | 2.5 ms / 45.7 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.86 ms · p95 1.24 ms · 最慢 1.44 ms（20 次） |
| 自动保存·后台写盘剩余 | 15.4 ms |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 29.42 ms · p95 36.58 ms · 最慢 104.07 ms（40 次） |
| 字数变化时界面刷新 | 平均 0.10 ms · p95 0.08 ms · 最慢 1.80 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.850 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.240 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.366 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.162 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.314 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.932 (7.937) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.164 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.491 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.538 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.476 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.084 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.073 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.102 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (1.730 seconds).
	 Executed 8 tests, with 0 failures (0 unexpected) in 9.657 (9.658) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.034 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.034 (0.034) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 17.623 (17.629) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 17.623 (17.632) seconds
```
