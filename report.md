## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 39.6 ms |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 45 ms |
| 打开书：首次（逐章统计字数） | 13.2 ms |
| 打开书：平时 | 8.1 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 2.26 ms · p95 4.57 ms · 最慢 12.74 ms（60 次） |
| 切到 10 万字的超长章 | 11.4 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.87 ms · p95 2.29 ms · 最慢 20.62 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.94 ms · p95 2.32 ms · 最慢 13.23 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 1.06 ms · p95 2.45 ms · 最慢 20.82 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.24 ms · p95 0.92 ms · 最慢 1.62 ms（200 次） |
| 10 万字章跳到末尾 | 4.7 ms |
| 10 万字章跳回开头 | 0.3 ms |
| 全书搜索·词（1404 处） | 22.7 ms |
| 全书搜索·无结果（扫完全书） | 17.8 ms |
| 全书搜索·高频字（上限 2000 处） | 12.3 ms |
| 全书搜索·正则（2000 处） | 15.9 ms |
| 全书数字数（新算法 / 旧算法） | 4.4 ms / 67.2 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.66 ms · p95 0.86 ms · 最慢 1.01 ms（20 次） |
| 自动保存·后台写盘剩余 | 13.0 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 41.61 ms · p95 84.43 ms · 最慢 121.79 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 32.94 ms · p95 93.68 ms · 最慢 120.05 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 68.62 ms · p95 147.45 ms · 最慢 172.50 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 69.31 ms · p95 130.73 ms · 最慢 166.75 ms（40 次） |
| 调用栈采样 | 212 次切章，见 profile-switch.txt |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (0.955 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.105 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.060 (1.060) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.174 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.017 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.113 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.051 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.296 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.651 (6.651) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.069 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.167 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.605 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.474 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.085 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.079 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.119 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (6.682 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (28.132 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 42.412 (42.413) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.064 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.001 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.064 (0.065) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 50.187 (50.189) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 50.187 (50.191) seconds
```
