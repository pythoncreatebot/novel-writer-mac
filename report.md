## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 120 ms |
| 打开书：首次（逐章统计字数） | 27.3 ms |
| 打开书：平时 | 5.9 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 6.97 ms · p95 16.56 ms · 最慢 23.60 ms（60 次） |
| 切到 10 万字的超长章 | 5.5 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 1.11 ms · p95 0.98 ms · 最慢 147.91 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 1.03 ms · p95 2.44 ms · 最慢 13.85 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 1.23 ms · p95 2.78 ms · 最慢 25.91 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.47 ms · p95 1.83 ms · 最慢 6.70 ms（200 次） |
| 10 万字章跳到末尾 | 7.6 ms |
| 10 万字章跳回开头 | 0.5 ms |
| 全书搜索·词（1404 处） | 27.8 ms |
| 全书搜索·无结果（扫完全书） | 17.0 ms |
| 全书搜索·高频字（上限 2000 处） | 7.4 ms |
| 全书搜索·正则（2000 处） | 34.9 ms |
| 全书数字数（新算法 / 旧算法） | 2.0 ms / 64.3 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.86 ms · p95 1.48 ms · 最慢 2.10 ms（20 次） |
| 自动保存·后台写盘剩余 | 48.5 ms |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 38.10 ms · p95 54.20 ms · 最慢 143.86 ms（40 次） |
| 字数变化时界面刷新 | 平均 0.27 ms · p95 0.42 ms · 最慢 4.06 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.951 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.117 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.070 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.046 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.271 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.454 (7.455) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.160 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.473 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.809 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.555 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.144 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.109 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.197 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (2.366 seconds).
	 Executed 8 tests, with 0 failures (0 unexpected) in 10.813 (10.814) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.040 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.040 (0.040) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 18.307 (18.309) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 18.307 (18.311) seconds
```
