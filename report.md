## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 46.5 ms |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 79 ms |
| 打开书：首次（逐章统计字数） | 15.1 ms |
| 打开书：平时 | 6.1 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 2.25 ms · p95 3.74 ms · 最慢 4.91 ms（60 次） |
| 切到 10 万字的超长章 | 5.9 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.69 ms · p95 1.79 ms · 最慢 22.34 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.85 ms · p95 2.28 ms · 最慢 13.72 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 0.96 ms · p95 2.57 ms · 最慢 4.20 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.23 ms · p95 0.83 ms · 最慢 1.64 ms（200 次） |
| 10 万字章跳到末尾 | 4.4 ms |
| 10 万字章跳回开头 | 0.3 ms |
| 全书搜索·词（1404 处） | 29.5 ms |
| 全书搜索·无结果（扫完全书） | 21.4 ms |
| 全书搜索·高频字（上限 2000 处） | 6.2 ms |
| 全书搜索·正则（2000 处） | 12.9 ms |
| 全书数字数（新算法 / 旧算法） | 1.7 ms / 55.8 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.2 ms |
| 自动保存·10 万字章（主线程占用） | 平均 1.05 ms · p95 1.74 ms · 最慢 1.79 ms（20 次） |
| 自动保存·后台写盘剩余 | 23.7 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 35.24 ms · p95 72.02 ms · 最慢 81.69 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 21.83 ms · p95 51.04 ms · 最慢 64.14 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 58.15 ms · p95 99.58 ms · 最慢 112.86 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 53.12 ms · p95 89.01 ms · 最慢 100.50 ms（40 次） |
| 调用栈采样 | 340 次切章，见 profile-switch.txt |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (1.081 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.121 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.203 (1.203) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.214 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (5.020 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.040 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.056 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.277 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.606 (6.606) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.103 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.159 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.530 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.370 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.085 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.081 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.129 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (5.430 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (39.387 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 52.274 (52.275) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.056 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.000 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.057 (0.057) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 60.139 (60.141) seconds
	 Executed 18 tests, with 0 failures (0 unexpected) in 60.139 (60.143) seconds
```
