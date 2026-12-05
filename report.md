## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 83 ms |
| 打开书：首次（逐章统计字数） | 21.8 ms |
| 打开书：平时 | 6.4 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 2.87 ms · p95 6.73 ms · 最慢 10.94 ms（60 次） |
| 切到 10 万字的超长章 | 5.5 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.98 ms · p95 2.37 ms · 最慢 32.99 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 1.21 ms · p95 3.08 ms · 最慢 8.23 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.89 ms · p95 2.43 ms · 最慢 11.13 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.35 ms · p95 1.27 ms · 最慢 4.43 ms（200 次） |
| 10 万字章跳到末尾 | 7.1 ms |
| 10 万字章跳回开头 | 0.6 ms |
| 全书搜索·词（1404 处） | 26.1 ms |
| 全书搜索·无结果（扫完全书） | 26.7 ms |
| 全书搜索·高频字（上限 2000 处） | 6.3 ms |
| 全书搜索·正则（2000 处） | 13.3 ms |
| 全书数字数（新算法 / 旧算法） | 1.6 ms / 59.0 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 1.35 ms · p95 2.08 ms · 最慢 2.16 ms（20 次） |
| 自动保存·后台写盘剩余 | 12.6 ms |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 50.82 ms · p95 63.32 ms · 最慢 77.06 ms（40 次） |
| 字数变化时界面刷新 | 平均 0.49 ms · p95 1.09 ms · 最慢 3.90 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (1.243 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (4.839 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.067 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.045 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.240 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.434 (7.435) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.115 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.202 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.710 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.414 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.106 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.086 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.129 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (2.994 seconds).
	 Executed 8 tests, with 0 failures (0 unexpected) in 10.756 (10.758) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.057 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.057 (0.057) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 18.247 (18.250) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 18.247 (18.253) seconds
```
