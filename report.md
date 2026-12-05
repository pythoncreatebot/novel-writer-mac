## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 50.4 ms |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 101 ms |
| 打开书：首次（逐章统计字数） | 14.9 ms |
| 打开书：平时 | 6.7 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 2.79 ms · p95 3.80 ms · 最慢 4.88 ms（60 次） |
| 切到 10 万字的超长章 | 6.8 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.90 ms · p95 1.99 ms · 最慢 23.63 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.65 ms · p95 1.48 ms · 最慢 8.83 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.92 ms · p95 2.37 ms · 最慢 14.16 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.45 ms · p95 1.78 ms · 最慢 5.59 ms（200 次） |
| 10 万字章跳到末尾 | 7.8 ms |
| 10 万字章跳回开头 | 0.5 ms |
| 全书搜索·词（1404 处） | 36.7 ms |
| 全书搜索·无结果（扫完全书） | 19.4 ms |
| 全书搜索·高频字（上限 2000 处） | 9.1 ms |
| 全书搜索·正则（2000 处） | 18.8 ms |
| 全书数字数（新算法 / 旧算法） | 20.5 ms / 77.5 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.75 ms · p95 0.92 ms · 最慢 1.01 ms（20 次） |
| 自动保存·后台写盘剩余 | 14.1 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 29.79 ms · p95 64.19 ms · 最慢 78.02 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 25.37 ms · p95 59.87 ms · 最慢 92.11 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 51.12 ms · p95 83.13 ms · 最慢 159.41 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 44.36 ms · p95 64.73 ms · 最慢 81.08 ms（40 次） |
| 调用栈采样 | 278 次切章，见 profile-switch.txt |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (1.051 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.134 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.186 (1.186) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.209 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.033 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.036 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.034 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.233 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.545 (6.546) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.126 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.194 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.551 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.328 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.134 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.097 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.209 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (5.034 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (27.977 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 40.650 (40.651) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.062 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.062 (0.063) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 48.443 (48.446) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 48.443 (48.448) seconds
```
