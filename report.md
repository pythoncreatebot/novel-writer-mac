## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 79.3 ms |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 51 ms |
| 打开书：首次（逐章统计字数） | 15.3 ms |
| 打开书：平时 | 6.4 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 2.88 ms · p95 4.78 ms · 最慢 8.55 ms（60 次） |
| 切到 10 万字的超长章 | 9.5 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.75 ms · p95 1.64 ms · 最慢 24.88 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.88 ms · p95 2.09 ms · 最慢 20.44 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 1.00 ms · p95 2.73 ms · 最慢 5.40 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.28 ms · p95 1.22 ms · 最慢 2.72 ms（200 次） |
| 10 万字章跳到末尾 | 4.5 ms |
| 10 万字章跳回开头 | 0.4 ms |
| 全书搜索·词（1404 处） | 25.4 ms |
| 全书搜索·无结果（扫完全书） | 15.4 ms |
| 全书搜索·高频字（上限 2000 处） | 6.2 ms |
| 全书搜索·正则（2000 处） | 13.1 ms |
| 全书数字数（新算法 / 旧算法） | 1.7 ms / 54.5 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.64 ms · p95 0.83 ms · 最慢 0.90 ms（20 次） |
| 自动保存·后台写盘剩余 | 13.2 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 31.14 ms · p95 57.71 ms · 最慢 71.84 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 23.72 ms · p95 61.35 ms · 最慢 75.27 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 44.49 ms · p95 99.79 ms · 最慢 130.83 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 42.55 ms · p95 62.99 ms · 最慢 67.27 ms（40 次） |
| 调用栈采样 | 307 次切章，见 profile-switch.txt |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (0.981 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.152 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.133 (1.133) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.260 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (4.927 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.058 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.060 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.297 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.602 (6.603) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.076 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.206 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.474 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.441 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.099 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.070 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.114 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (4.741 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (27.840 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 40.062 (40.062) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.034 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.034 (0.035) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 47.831 (47.833) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 47.831 (47.840) seconds
```
