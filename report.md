## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 313 ms |
| 打开书：首次（逐章统计字数） | 24.4 ms |
| 打开书：平时 | 19.9 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 6.10 ms · p95 16.54 ms · 最慢 17.27 ms（60 次） |
| 切到 10 万字的超长章 | 6.7 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 1.59 ms · p95 4.25 ms · 最慢 45.54 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 1.19 ms · p95 3.44 ms · 最慢 21.25 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 1.00 ms · p95 2.81 ms · 最慢 23.11 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.32 ms · p95 1.28 ms · 最慢 2.68 ms（200 次） |
| 10 万字章跳到末尾 | 9.4 ms |
| 10 万字章跳回开头 | 0.4 ms |
| 全书搜索·词（1404 处） | 24.7 ms |
| 全书搜索·无结果（扫完全书） | 17.0 ms |
| 全书搜索·高频字（上限 2000 处） | 7.1 ms |
| 全书搜索·正则（2000 处） | 15.8 ms |
| 全书数字数（新算法 / 旧算法） | 1.8 ms / 66.8 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.74 ms · p95 1.25 ms · 最慢 1.27 ms（20 次） |
| 自动保存·后台写盘剩余 | 12.9 ms |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 41.68 ms · p95 61.66 ms · 最慢 85.88 ms（40 次） |
| 字数变化时界面刷新 | 平均 0.15 ms · p95 0.32 ms · 最慢 1.89 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (1.199 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.139 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.329 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.175 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.331 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 8.173 (8.173) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.361 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.404 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.850 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.428 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.099 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.076 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.120 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (2.336 seconds).
	 Executed 8 tests, with 0 failures (0 unexpected) in 10.673 (10.674) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.070 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.070 (0.071) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 18.916 (18.918) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 18.916 (18.921) seconds
```
