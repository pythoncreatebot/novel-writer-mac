## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 66 ms |
| 打开书：首次（逐章统计字数） | 15.5 ms |
| 打开书：平时 | 8.5 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 2.58 ms · p95 4.22 ms · 最慢 7.97 ms（60 次） |
| 切到 10 万字的超长章 | 6.4 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.72 ms · p95 1.71 ms · 最慢 28.33 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 1.45 ms · p95 4.01 ms · 最慢 32.03 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.97 ms · p95 2.76 ms · 最慢 5.74 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.25 ms · p95 0.93 ms · 最慢 1.69 ms（200 次） |
| 10 万字章跳到末尾 | 5.3 ms |
| 10 万字章跳回开头 | 0.4 ms |
| 全书搜索·词（1404 处） | 22.4 ms |
| 全书搜索·无结果（扫完全书） | 16.6 ms |
| 全书搜索·高频字（上限 2000 处） | 6.1 ms |
| 全书搜索·正则（2000 处） | 16.9 ms |
| 全书数字数（新算法 / 旧算法） | 1.6 ms / 47.5 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.69 ms · p95 1.02 ms · 最慢 1.10 ms（20 次） |
| 自动保存·后台写盘剩余 | 14.8 ms |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 39.95 ms · p95 58.13 ms · 最慢 97.07 ms（40 次） |
| 字数变化时界面刷新 | 平均 0.12 ms · p95 0.26 ms · 最慢 1.67 ms（40 次） |

## 测试结果
```
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.979 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.107 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.162 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.041 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.288 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.577 (7.578) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.093 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.189 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.675 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.432 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.081 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.074 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.097 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (2.204 seconds).
	 Executed 8 tests, with 0 failures (0 unexpected) in 9.845 (9.846) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.050 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.050 (0.050) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 17.473 (17.475) seconds
	 Executed 15 tests, with 0 failures (0 unexpected) in 17.473 (17.477) seconds
```
