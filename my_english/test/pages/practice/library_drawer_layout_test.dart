// material.dart 提供 Widget、Scaffold 等构建测试界面所需的最小件。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// flutter_test 提供 Widget 测试环境、断言与坐标测量。
import 'package:flutter_test/flutter_test.dart';
// 引入被测量的两个抽屉，以及它们需要的依赖。
import 'package:my_english/common/design/spaces.dart';
import 'package:my_english/models/meaning.dart';
import 'package:my_english/models/word.dart';
import 'package:my_english/pages/home/widgets/home_drawer.dart';
import 'package:my_english/pages/practice/services/practice_stats.dart';
import 'package:my_english/pages/practice/widgets/practice_library_drawer.dart';
import 'package:my_english/services/word_audio_cache.dart';
import 'package:my_english/store/settings.dart';

///
/// 守住词库抽屉与设置抽屉之间的纵向对齐关系。
///
/// 这件事「肉眼一比才发现不对」，静态分析完全看不出来，所以这里不靠
/// 算式的估算，而是**把两个抽屉真的渲染出来、量真实坐标**：
///
/// - 设置抽屉：logo 下面那条分割线的纵坐标；
/// - 词库抽屉：滚动区上边框的纵坐标。
///
/// 两条线必须严格相等。用户左右滑开时会来回对比，差几个像素就很明显。
///
/// 为什么不能只写一个算式断言：设置抽屉顶部那一块是「logo」与
/// 「应用名 + 版本号」两行并排，它的实际高度取决于字体行高与徽章内边距，
/// 靠 16 + 42 + 16 这种估算法算出来是 74，而实测是 84。只有真量才准。
///
void main() {
  testWidgets('滚动区上边框与设置抽屉分割线同高', (tester) async {
    // 固定一块 400×800 的画布，避免测试环境默认尺寸影响测量。
    Future<void> mount(Widget child) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 400, height: 800, child: child),
        ),
      ),
    );

    // 先量设置抽屉：第一条分割线就是 logo 下面那条。
    await mount(
      HomeDrawer(
        onAddWord: () {},
        settings: SettingsStore.inMemory(),
        cache: WordAudioCache.forTesting(
          channel: const MethodChannel('test/audio'),
          progressEvents: const Stream<dynamic>.empty(),
        ),
        onImport: () {},
        onExport: () {},
        onClearData: () {},
        onOpenGithub: () {},
        onCopyEmail: () {},
        onExportLog: () {},
      ),
    );
    final dividerTop = tester.getTopLeft(find.byType(Divider).first).dy;

    // 再量词库抽屉：滚动区上边框。词库里放一个词，让列表真的建起来。
    await mount(
      PracticeLibraryDrawer(
        words: <Word>[
          Word(
            id: 1,
            spelling: 'alpha',
            meanings: const <Meaning>[Meaning(pos: 'n.', definition: '甲')],
          ),
        ],
        stats: PracticeStats.fromJson(null),
        onPick: (_) {},
        onEdit: (_) {},
        onDelete: (_) {},
      ),
    );
    final scrollTop = tester
        .getRect(find.byKey(const Key('practice-library-list')))
        .top;

    // 两条线必须严格相等，差一个像素都算没对齐。
    expect(scrollTop, dividerTop);
  });

  group('搜索框与列表的间距', () {
    test('为对齐而多出的差值平均分到搜索框上下两侧', () {
      // 设置抽屉顶部那块比 40 高的搜索框更高，差值按上下各一半补进
      // 搜索框的外边距里。这里不写死具体像素——差值会随字号体系调整而变，
      // 真正要守住的是「两边补得一样多」，以及「两条线确实齐平」
      // （由上一条用例实测坐标保证）。
      expect(PracticeLibraryLayout.searchFieldTopGap,
          AppSpace.pBase + PracticeLibraryLayout.alignNudge);
      expect(PracticeLibraryLayout.searchFieldBottomGap,
          AppSpace.p3 + PracticeLibraryLayout.alignNudge);
    });

    test('搜索图标左右留白是同一个常量', () {
      // 两侧都用 searchIconGap，所以必然相等；这里守住的是
      // 「不要有人单独给某一边加一个别的值」。
      expect(PracticeLibraryLayout.searchIconGap, AppSpace.p3);
    });
  });

  group('词库列表行高', () {
    test('单词行比分组头高，但差距克制在 4 像素以内', () {
      expect(
        PracticeLibraryLayout.wordRowHeight,
        greaterThan(PracticeLibraryLayout.sectionHeight),
      );
      expect(
        PracticeLibraryLayout.wordRowHeight -
            PracticeLibraryLayout.sectionHeight,
        lessThanOrEqualTo(4),
      );
    });

    test('单词行是 36', () {
      // 36 是设计定下的那一档，改它要连注释一起改。
      expect(PracticeLibraryLayout.wordRowHeight, 36);
    });
  });

  group('抽屉首帧定位', () {
    ///
    /// 这条守住「提前定位」这个优化本身：当前词一确定就算好偏移，
    /// 抽屉第一次布局就落在正确位置，滑入过程中不会有可见的跳动。
    ///
    /// 早先是等抽屉打开、列表建好之后再 jumpTo，那一刻抽屉还在滑入，
    /// 用户会看到内容先停在第 0 行、随后突然跳到中间。
    ///
    testWidgets('传入预计算偏移后，首帧滚动位置就已经就位', (tester) async {
      // 造 60 个词、分三个难度组，确保目标词在很深的位置。
      final words = <Word>[
        for (var i = 1; i <= 60; i += 1)
          Word(
            id: i,
            spelling: 'word$i',
            difficulty: i % 3,
            meanings: const <Meaning>[
              Meaning(pos: 'n.', definition: '释义'),
            ],
          ),
      ];
      // 按抽屉内部同样的口径分组，算出目标词的偏移。
      final grouped = <int, List<Word>>{};
      for (final word in words) {
        final level = word.difficulty < 0 ? 0 : word.difficulty;
        grouped.putIfAbsent(level, () => <Word>[]).add(word);
      }
      final groups = grouped.entries.toList()
        ..sort((a, b) => b.key.compareTo(a.key));
      final offset = PracticeLibraryLayout.wordOffsetOf(
        groups: groups,
        wordId: 40,
        collapsedLevels: const <int>{},
        viewportHeight: PracticeLibraryLayout.viewportHeightOf(800),
      );
      // 这个词确实需要滚动，否则这条用例守不住任何东西。
      expect(offset, isNotNull);
      expect(offset! > 0, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 800,
              child: PracticeLibraryDrawer(
                words: words,
                stats: PracticeStats.fromJson(null),
                currentWordId: 40,
                initialScrollOffset: offset,
                onPick: (_) {},
                onEdit: (_) {},
                onDelete: (_) {},
              ),
            ),
          ),
        ),
      );
      // 只泵一帧：此时抽屉还没滑出来，但列表已经应该在正确位置。
      await tester.pump();
      final list = tester.widget<CustomScrollView>(
        find.byKey(const Key('practice-library-list')),
      );
      // 首帧的实际滚动位置必须等于预计算值，误差不超过半行。
      expect(
        (list.controller!.position.pixels - offset).abs(),
        lessThan(PracticeLibraryLayout.wordRowHeight / 2),
      );
    });
  });
}
