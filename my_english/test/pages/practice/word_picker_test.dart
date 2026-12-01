// flutter_test 提供 test、expect 等测试 API。
import 'package:flutter_test/flutter_test.dart';
// 引入单词与释义模型。
import 'package:my_english/models/meaning.dart';
import 'package:my_english/models/word.dart';
// 引入被测试的选词引擎与统计表。
import 'package:my_english/pages/practice/services/practice_stats.dart';
import 'package:my_english/pages/practice/services/word_picker.dart';

///
/// 验证默写模式的选词规则：三套池子的门槛、四拍轮换与兜底。
///
/// 这些规则是练习页唯一的业务逻辑（其余都在界面上），所以单独守住：
/// 一旦「久词 / 难词 / 错词」的门槛或轮换顺序被改动，这里会立刻报出来。
void main() {
  ///
  /// 造一个单词；难度与编号直接给定，便于断言排序。
  Word word(
    int id,
    String spelling, {
    int difficulty = 0,
    List<String> definitions = const <String>['释义'],
  }) => Word(
    id: id,
    spelling: spelling,
    difficulty: difficulty,
    meanings: <Meaning>[
      for (final definition in definitions)
        Meaning(pos: 'n.', definition: definition),
    ],
  );

  group('选词轮换', () {
    test('四拍顺序是久词 → 难词 → 久词 → 错词', () {
      // 一个词既是最久没练、难度又高、净错数也大于零，四拍都会选中它。
      final words = <Word>[word(1, 'alpha', difficulty: 3)];
      final stats = PracticeStats.fromJson(null);
      stats.record(1, correct: false, now: 1000);
      final picker = WordPicker(allWords: words, stats: stats);

      // 依次走四拍，检查每一拍用到的规则。
      expect(picker.pick(0)?.kind, PickKind.stale);
      expect(picker.pick(1)?.kind, PickKind.hard);
      expect(picker.pick(2)?.kind, PickKind.stale);
      expect(picker.pick(3)?.kind, PickKind.wrong);
      // 第五拍回到久词，形成循环。
      expect(picker.pick(4)?.kind, PickKind.stale);
    });

    test('难度为 0 的词不占难词槽，会退回久词', () {
      // 只有一个词且难度为 0：难词池是空的。
      final picker = WordPicker(
        allWords: <Word>[word(1, 'alpha')],
        stats: PracticeStats.fromJson(null),
      );
      // 第二拍本该是难词，池空后退回久词，并把 fallback 标出来。
      final picked = picker.pick(1);
      expect(picked?.kind, PickKind.stale);
      expect(picked?.fallback, isTrue);
    });

    test('净错数清零的词从错词池毕业', () {
      final stats = PracticeStats.fromJson(null);
      // 先错一次，净错数为 1，仍在错词池。
      stats.record(1, correct: false, now: 1000);
      expect(stats.netWrongOf(1), 1);
      // 再对一次，净错数回到 0，错词池应当取不到它。
      stats.record(1, correct: true, now: 2000);
      expect(stats.netWrongOf(1), 0);
      final picker = WordPicker(
        allWords: <Word>[word(1, 'alpha')],
        stats: stats,
      );
      // 第四拍本该是错词，池空后退回久词。
      expect(picker.pick(3)?.fallback, isTrue);
    });

    test('排除表里的词不会重复被选中', () {
      final picker = WordPicker(
        allWords: <Word>[word(1, 'alpha'), word(2, 'beta')],
        stats: PracticeStats.fromJson(null),
      );
      // 排除第一个词后，久词拍应当挑到第二个。
      final picked = picker.pick(0, exclude: <int>{1});
      expect(picked?.word.id, 2);
    });

    test('词库为空时返回 null', () {
      final picker = WordPicker(
        allWords: const <Word>[],
        stats: PracticeStats.fromJson(null),
      );
      expect(picker.isEmpty, isTrue);
      expect(picker.pick(0), isNull);
    });
  });

  group('统计表', () {
    test('记录对错并保留最近历史', () {
      final stats = PracticeStats.fromJson(null);
      stats.record(1, correct: true, now: 1000);
      stats.record(1, correct: false, now: 2000);
      expect(stats.of(1).correct, 1);
      expect(stats.of(1).wrong, 1);
      expect(stats.of(1).recent, <bool>[true, false]);
      expect(stats.reviewedAtOf(1), 2000);
    });

    test('序列化后再读回，内容保持一致', () {
      final stats = PracticeStats.fromJson(null);
      stats.record(7, correct: true, now: 5000);
      stats.record(7, correct: true, now: 6000);
      // 走一遍真实的存盘 / 读盘路径。
      final restored = PracticeStats.fromJson(stats.toJson());
      expect(restored.of(7).correct, 2);
      expect(restored.reviewedAtOf(7), 6000);
      expect(restored.recentOf(7), <bool>[true, true]);
    });

    test('清理已删除单词的统计行', () {
      final stats = PracticeStats.fromJson(null);
      stats.record(1, correct: true, now: 1000);
      stats.record(2, correct: false, now: 2000);
      expect(stats.wordCount, 2);
      // 只留 1 号词，2 号词的账应当被丢掉。
      final changed = stats.retainOnly(<int>{1});
      expect(changed, isTrue);
      expect(stats.wordCount, 1);
      expect(stats.of(2).correct, 0);
      expect(stats.of(2).wrong, 0);
      // 再清一次没有变化，返回 false，调用方不必重复落盘。
      expect(stats.retainOnly(<int>{1}), isFalse);
    });

    test('坏数据不会让统计表崩溃', () {
      // 顶层不是对象、历史里混入非法字符，都按「还没练过」处理。
      expect(PracticeStats.fromJson('[]').wordCount, 0);
      expect(PracticeStats.fromJson('{').wordCount, 0);
      final stats = PracticeStats.fromJson('{"1":{"c":2,"w":0,"r":1000,"h":"1x0"}}');
      // 非法字符被丢掉，只留 1 和 0。
      expect(stats.recentOf(1), <bool>[true, false]);
    });
  });

  group('释义分组与分隔符', () {
    test('同词性多条释义用全角分号拼接', () {
      final sample = Word(
        id: 1,
        spelling: 'hello',
        meanings: const <Meaning>[
          Meaning(pos: 'n.', definition: '你好'),
          Meaning(pos: 'n.', definition: '招呼'),
        ],
      );
      final group = sample.meaningGroups.single;
      expect(group.joinedDefinitions(kDefinitionSeparator), '你好；招呼');
    });
  });
}
