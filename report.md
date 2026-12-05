## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 37.2 ms |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 628 ms |
| 打开书：首次（逐章统计字数） | 30.2 ms |
| 打开书：平时 | 11.0 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 7.71 ms · p95 16.63 ms · 最慢 17.79 ms（60 次） |
| 切到 10 万字的超长章 | 13.4 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.94 ms · p95 2.21 ms · 最慢 20.25 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 1.44 ms · p95 3.64 ms · 最慢 20.39 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.94 ms · p95 2.43 ms · 最慢 5.75 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.31 ms · p95 1.47 ms · 最慢 4.80 ms（200 次） |
| 10 万字章跳到末尾 | 8.3 ms |
| 10 万字章跳回开头 | 0.7 ms |
| 全书搜索·词（1404 处） | 25.7 ms |
| 全书搜索·无结果（扫完全书） | 16.0 ms |
| 全书搜索·高频字（上限 2000 处） | 6.5 ms |
| 全书搜索·正则（2000 处） | 15.1 ms |
| 全书数字数（新算法 / 旧算法） | 2.1 ms / 65.8 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.73 ms · p95 1.01 ms · 最慢 1.17 ms（20 次） |
| 自动保存·后台写盘剩余 | 8.3 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 37.51 ms · p95 75.77 ms · 最慢 93.59 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 31.57 ms · p95 81.62 ms · 最慢 95.14 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 64.38 ms · p95 136.18 ms · 最慢 143.29 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 55.76 ms · p95 86.98 ms · 最慢 130.75 ms（40 次） |
| 调用栈采样 | 253 次切章，见 profile-switch.txt |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (1.325 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.112 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.437 (1.438) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.242 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.107 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.158 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.231 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.367 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.106 (7.106) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.673 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.530 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.870 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.462 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.119 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.074 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.114 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (6.226 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (34.797 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 49.865 (49.866) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.052 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.052 (0.052) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 58.460 (58.462) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 58.460 (58.466) seconds
```
