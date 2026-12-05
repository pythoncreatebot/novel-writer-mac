## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 102 ms |
| 打开书：首次（逐章统计字数） | 17.1 ms |
| 打开书：平时 | 6.2 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 3.41 ms · p95 6.50 ms · 最慢 17.18 ms（60 次） |
| 切到 10 万字的超长章 | 7.6 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.95 ms · p95 2.23 ms · 最慢 40.68 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.91 ms · p95 2.22 ms · 最慢 12.78 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.67 ms · p95 1.08 ms · 最慢 2.73 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.26 ms · p95 0.96 ms · 最慢 1.85 ms（200 次） |
| 10 万字章跳到末尾 | 5.3 ms |
| 10 万字章跳回开头 | 0.4 ms |
| 全书搜索·词（1404 处） | 23.1 ms |
| 全书搜索·无结果（扫完全书） | 16.2 ms |
| 全书搜索·高频字（上限 2000 处） | 6.0 ms |
| 全书搜索·正则（2000 处） | 12.0 ms |
| 全书数字数（新算法 / 旧算法） | 1.7 ms / 57.9 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.77 ms · p95 0.93 ms · 最慢 0.94 ms（20 次） |
| 自动保存·后台写盘剩余 | 13.4 ms |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 28.84 ms · p95 37.50 ms · 最慢 48.57 ms（40 次） |
| 字数变化时界面刷新 | 平均 0.12 ms · p95 0.10 ms · 最慢 1.69 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.770 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.033 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.066 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.039 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.230 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.138 (7.139) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.129 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.237 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.665 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.387 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.101 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.067 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.107 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (1.613 seconds).
	 Executed 8 tests, with 0 failures (0 unexpected) in 9.306 (9.307) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.040 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.041 (0.041) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 16.485 (16.487) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 16.485 (16.488) seconds
```
