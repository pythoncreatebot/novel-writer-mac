## 性能（50 万字测试书，macOS runner）
| 项目 | 结果 |
|---|---|
| 切回 10 万字章并回到末尾附近的位置 | 53.6 ms |
| 内存·打开并滚完 15 万字章 | 108 MB → 109 MB（+1 MB） |
| 全书替换（3094 处，含每章留历史版本） | 238.1 ms |
| 全书替换回来 | 269.1 ms |
| 15 万字章·全选 | 11.1 ms |
| 15 万字章·复制全文 | 10.7 ms |
| 15 万字章·粘贴 15 万字 | 21.2 ms |
| 撤销这次大粘贴 | 8.0 ms |
| 启动·第一次加载正文字体 | 0.0 ms |
| 启动·主窗口分段 | 建视图 20 ms，放进窗口 779 ms，主循环 417 ms，布局 1 ms，绘制 0 ms |
| 启动·第二次开主窗口（框架已加载） | 555.6 ms |
| 启动·读书稿（AppModel） | 7.6 ms |
| 启动·主窗口第一次画出来 | 1218.5 ms |
| 打字机滚动·15 万字章打字（每键） | 平均 1.97 ms · p95 2.27 ms · 最慢 26.73 ms（200 次） |
| 打字机滚动·上下移动光标（每次） | 平均 0.28 ms · p95 0.46 ms · 最慢 2.28 ms（120 次） |
| 15 万字章·撤销（每步） | 平均 1.80 ms · p95 1.98 ms · 最慢 2.09 ms（18 次） |
| 15 万字章·重做（每步） | 平均 1.79 ms · p95 2.10 ms · 最慢 2.14 ms（18 次） |
| 测试书 | 200 章 / 10 卷 / 611410 字（第一章 100000 字），生成用 52 ms |
| 打开书：首次（逐章统计字数） | 11.2 ms |
| 打开书：平时 | 5.5 ms |
| 切章（2500 字的章，含排版和绘制） | 平均 1.86 ms · p95 2.56 ms · 最慢 4.53 ms（60 次） |
| 切到 10 万字的超长章 | 5.7 ms |
| 打字·普通章（每键：插入+排版+绘制） | 平均 0.51 ms · p95 0.74 ms · 最慢 1.48 ms（300 次） |
| 打字·10 万字章（每键：插入+排版+绘制） | 平均 0.68 ms · p95 1.33 ms · 最慢 2.86 ms（300 次） |
| 拼音输入·10 万字章（每次按键） | 平均 1.03 ms · p95 2.69 ms · 最慢 34.36 ms（390 次） |
| 滚动·10 万字章（每翻一屏） | 平均 0.33 ms · p95 1.58 ms · 最慢 3.62 ms（200 次） |
| 10 万字章跳到末尾 | 10.1 ms |
| 10 万字章跳回开头 | 0.4 ms |
| 全书搜索·词（1404 处） | 29.9 ms |
| 全书搜索·无结果（扫完全书） | 29.7 ms |
| 全书搜索·高频字（上限 2000 处） | 6.1 ms |
| 全书搜索·正则（2000 处） | 13.1 ms |
| 全书数字数（新算法 / 旧算法） | 1.6 ms / 64.0 ms |
| 10 万字章数字数（编辑器里，不复制正文） | 0.1 ms |
| 自动保存·10 万字章（主线程占用） | 平均 0.88 ms · p95 1.64 ms · 最慢 2.02 ms（20 次） |
| 自动保存·后台写盘剩余 | 10.0 ms |
| 切章时界面刷新·章节列表（200 章） | 平均 31.98 ms · p95 72.11 ms · 最慢 76.77 ms（40 次） |
| 切章时界面刷新·资料栏 | 平均 32.88 ms · p95 92.14 ms · 最慢 131.22 ms（40 次） |
| 切章时界面刷新（章节列表 200 章 + 资料栏） | 平均 70.49 ms · p95 138.55 ms · 最慢 205.78 ms（40 次） |
| 切章·整个主窗口（列表+编辑器+资料栏+工具栏） | 平均 68.83 ms · p95 116.81 ms · 最慢 150.44 ms（40 次） |
| 调用栈采样 | 41 次切章，见 profile-switch.txt |

## 测试结果
```
Test Case '-[NovelWriterTests.EditorBehaviorTests testChapterPositionIsRestored]' passed (0.913 seconds).
Test Case '-[NovelWriterTests.EditorBehaviorTests testRestorePositionInLongChapterIsFast]' passed (0.152 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 1.065 (1.065) seconds
Test Case '-[NovelWriterTests.InputMethodTests testComposingSurvivesAutosaveAndCount]' passed (0.265 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testLetterByLetterComposingWithRealTimers]' passed (4.917 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testReplaceElsewhereDoesNotReloadCurrent]' passed (0.043 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testSwitchChapterWhileComposing]' passed (0.035 seconds).
Test Case '-[NovelWriterTests.InputMethodTests testUndoSurvivesAutosave]' passed (1.223 seconds).
	 Executed 5 tests, with 0 failures (0 unexpected) in 6.483 (6.483) seconds
Test Case '-[NovelWriterTests.LongChapterTests testMemoryOfLongChapter]' passed (0.250 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testReplaceAllInBigBook]' passed (0.521 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testSelectAllCopyAndPasteInLongChapter]' passed (0.100 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testStartupWithBigBook]' passed (36.860 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testTypewriterModeInLongChapter]' passed (0.694 seconds).
Test Case '-[NovelWriterTests.LongChapterTests testUndoRedoInLongChapter]' passed (0.154 seconds).
	 Executed 6 tests, with 0 failures (0 unexpected) in 38.579 (38.579) seconds
Test Case '-[NovelWriterTests.PerformanceTests test1_OpenBook]' passed (0.072 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test2_SwitchChapters]' passed (0.135 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test3_Typing]' passed (4.171 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test4_TypingWithInputMethod]' passed (2.418 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test5_Scrolling]' passed (0.107 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test6_Search]' passed (0.090 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test7_CountAndSave]' passed (0.129 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test8_SidebarAndInspectorOnSwitch]' passed (6.063 seconds).
Test Case '-[NovelWriterTests.PerformanceTests test9_FullWindowSwitch]' passed (8.681 seconds).
	 Executed 9 tests, with 0 failures (0 unexpected) in 21.867 (21.868) seconds
Test Case '-[NovelWriterTests.WordCounterTests testMatchesCharacterSet]' passed (0.060 seconds).
Test Case '-[NovelWriterTests.WordCounterTests testRangeCount]' passed (0.001 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.061 (0.061) seconds
	 Executed 24 tests, with 0 failures (0 unexpected) in 68.054 (68.058) seconds
	 Executed 24 tests, with 0 failures (0 unexpected) in 68.054 (68.063) seconds
```
