// flutter_test 提供测试与断言。
import 'package:flutter_test/flutter_test.dart';
// 引入选词引擎与统计表。
import 'package:my_english/models/meaning.dart';
import 'package:my_english/models/word.dart';
import 'package:my_english/pages/practice/services/practice_stats.dart';
import 'package:my_english/pages/practice/services/word_picker.dart';

///
/// 守住「同一个词一天只出现一次」这条主线索。
///
/// 真机上出过这个问题：heart 在 16:59 和 17:09 各结算了一次。原因是
/// 临时单词（长按词库按钮选中的那个词）被写成了「不受今日已默写表限制」，
/// 于是只要页面重载一次（改词、删词、导入备份都会触发），它就会把已经
/// 练过的词重新放回题卡。
///
/// 这里从选词引擎这一层守住：只要词在排除表里，任何一拍都不能选到它。
///
void main() {
  /// 造一个词，难度与编号直接给定。
  Word word(int id, String spelling, {int difficulty = 0}) => Word(
    id: id,
    spelling: spelling,
    difficulty: difficulty,
    meanings: const <Meaning>[Meaning(pos: 'n.', definition: '释义')],
  );

  group('今日已默写表', () {
    test('排除表里的词，四拍都不会被选中', () {
      // heart 是今天已经练过的那个词。
      final words = <Word>[
        word(360, 'heart', difficulty: 4),
        word(361, 'guard', difficulty: 6),
        word(362, 'avenue', difficulty: 5),
      ];
      final stats = PracticeStats.fromJson(null);
      final picker = WordPicker(allWords: words, stats: stats);
      // 把 heart 放进排除表，模拟「今天已经练过」。
      const exclude = <int>{360};
      // 四拍依次检查，一拍都不能漏出 heart。
      for (var turn = 0; turn < 8; turn += 1) {
        final picked = picker.pick(turn, exclude: exclude);
        expect(
          picked?.word.id,
          isNot(360),
          reason: '第 $turn 拍选到了今日已练过的词',
        );
      }
    });

    test('整本词库都练过时返回 null，而不是重复选词', () {
      // 三个词全部进排除表，等于今天练完了。
      final words = <Word>[
        word(1, 'alpha'),
        word(2, 'beta'),
        word(3, 'gamma'),
      ];
      final picker = WordPicker(
        allWords: words,
        stats: PracticeStats.fromJson(null),
      );
      const exclude = <int>{1, 2, 3};
      // 宁可返回 null 让页面显示「没有可默写的单词」，
      // 也不能把练过的词再放一遍。
      expect(picker.pick(0, exclude: exclude), isNull);
    });

    test('排除一个词后，其余词照常参与轮换', () {
      final words = <Word>[
        word(1, 'alpha', difficulty: 3),
        word(2, 'beta', difficulty: 5),
      ];
      final picker = WordPicker(
        allWords: words,
        stats: PracticeStats.fromJson(null),
      );
      // 排除 alpha 后，任何一拍都只能拿到 beta。
      for (var turn = 0; turn < 4; turn += 1) {
        expect(picker.pick(turn, exclude: const <int>{1})?.word.id, 2);
      }
    });
  });
}
