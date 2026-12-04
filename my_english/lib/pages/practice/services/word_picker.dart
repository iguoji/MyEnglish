// 引入单词模型与上面写好的统计表。
import '../../../models/word.dart';
import 'practice_stats.dart';

///
/// 默写模式的选词引擎：把「久词 / 难词 / 错词」三套池子与轮换规则收在一处。
///
/// 规则逐条照抄 `memory/开发者想法.md`，没有自行发挥：
/// - 久词：全体词，复习时间升序 → 含义数量升序 → 含义字数升序 → 难度升序 → 净错数升序 → 字母升序 → 编号升序
/// - 难词：只收难度 > 0 的词，难度降序 → 净错数降序 → 含义数量降序 → 含义字数降序 → 复习时间升序 → 字母升序 → 编号升序
/// - 错词：只收净错数 > 0 的词，复习时间升序 → 净错数降序 → 含义数量升序 → 含义字数升序 → 难度升序 → 字母升序 → 编号升序
/// - 轮换顺序：1 久词 → 1 难词 → 1 久词 → 1 错词，如此反复。
///
/// 「净错数」= 累计错误次数 - 累计正确次数。答对一次就减一，降到 0 的词
/// 自动从错词池毕业，所以错词池能轮换、也不会只进不出。
///
/// 生活化理解：久词是「好久没碰的、该回头看看的」，难词是「最费劲的」，
/// 错词是「还没把账还平的」。一次练习不总是挑同一类，四类轮着来，
/// 这样既不忘旧词、又啃硬骨头、还盯得住反复出错的词。
enum PickKind {
  /// 很久没复习的词。
  stale,

  /// 当前难度最高的词。
  hard,

  /// 净错数还没清零的词。
  wrong,
}

///
/// 一次候选结果：词本身、它是按哪一类规则挑出来的、以及是不是走了兜底。
///
/// 带上类别是为了在下拉/调试时能看到「这个词为什么出现」；
/// 兜底标记告诉外层把轮换节拍重置成久词，与开发者想法里的伪代码一致。
typedef PickedWord = ({Word word, PickKind kind, bool fallback});

///
/// 选词引擎：输入整本词库 + 统计表，按轮换规则给出下一个词。
///
/// 它不保存游标，游标由使用方持有并在换词时自增，
/// 这样切页重进可以从头开始，也可以按需要恢复。
class WordPicker {
  ///
  /// 创建引擎：[allWords] 是全部有效词，[stats] 提供对错与复习时间。
  WordPicker({required List<Word> allWords, required this._stats})
    : _all = List<Word>.unmodifiable(allWords);

  ///
  /// 不可变的词库快照；排序只产生新列表，绝不改动原顺序。
  final List<Word> _all;

  ///
  /// 统计表：选词时会反复查每个词的「净错数 / 复习时间」。
  final PracticeStats _stats;

  /// 一份词缓存：换词时不必每次重新排整本词库（1122 个词，排一次够用很久）。
  final Map<PickKind, List<Word>> _cache = <PickKind, List<Word>>{};

  ///
  /// 轮换节拍：0→久词，1→难词，2→久词，3→错词，然后回到 0。
  static const List<PickKind> _rhythm = <PickKind>[
    PickKind.stale,
    PickKind.hard,
    PickKind.stale,
    PickKind.wrong,
  ];

  ///
  /// 词库为空时直接返回 null，页面据此显示「还没有单词」。
  bool get isEmpty => _all.isEmpty;

  ///
  /// 按第 [turn] 拍挑一个词；[exclude] 里的词主键会被跳过，避免连着重复。
  ///
  /// 轮次对 4 取余后查 [_rhythm]，自然形成「久-难-久-错」的循环。
  /// 这一拍的池子取不到词（池空或全被排除），就退回久词并把 [fallback]
  /// 置为 true，外层据此把节拍重置为久词。
  PickedWord? pick(int turn, {Set<int> exclude = const <int>{}}) {
    if (_all.isEmpty) return null;
    final kind = _rhythm[turn % _rhythm.length];
    for (final word in _sorted(kind)) {
      if (exclude.contains(word.id)) continue;
      return (word: word, kind: kind, fallback: false);
    }
    // 本拍没得选：按开发者想法退回久词，并把下一拍重置到久词。
    for (final word in _sorted(PickKind.stale)) {
      if (exclude.contains(word.id)) continue;
      return (word: word, kind: PickKind.stale, fallback: true);
    }
    return null;
  }

  ///
  /// 返回某一类规则排好序的词列表，结果缓存起来复用。
  ///
  /// 难词和错词不是整本词库排序，而是先按条件圈出池子再排。
  List<Word> _sorted(PickKind kind) => _cache.putIfAbsent(kind, () {
    final copy = _all.where((word) => _inPool(kind, word)).toList();
    copy.sort((a, b) => _compare(kind, a, b));
    return List<Word>.unmodifiable(copy);
  });

  ///
  /// 判断一个词是否属于这一类的池子。
  bool _inPool(PickKind kind, Word word) {
    switch (kind) {
      case PickKind.stale:
        // 久词面向整本词库，没有门槛。
        return true;
      case PickKind.hard:
        // 难度降到 0 的词不再占难词槽。
        return word.difficulty > 0;
      case PickKind.wrong:
        // 净错数清零就算毕业。
        return _stats.netWrongOf(word.id ?? 0) > 0;
    }
  }

  ///
  /// 按指定类别比较两个词：一段一段比，前一段分出胜负就不再往后比。
  ///
  /// 这正是开发者想法里「按 A → 按 B → ……」那串排序的含义：
  /// 先按第一条件排，第一条件相同的再按第二条件排，依此类推。
  int _compare(PickKind kind, Word a, Word b) {
    final aId = a.id ?? 0;
    final bId = b.id ?? 0;
    final aNet = _stats.netWrongOf(aId);
    final bNet = _stats.netWrongOf(bId);
    // 复习时间：没练过的词（null）当成最久没复习，排在最前。
    final aAt =
        _stats.reviewedAtOf(aId) ?? a.reviewedAt?.millisecondsSinceEpoch ?? 0;
    final bAt =
        _stats.reviewedAtOf(bId) ?? b.reviewedAt?.millisecondsSinceEpoch ?? 0;

    // 升降序统一用一个小工具：asc 为 true 时小的在前，否则大的在前。
    int by(num left, num right, {required bool asc}) =>
        asc ? left.compareTo(right) : right.compareTo(left);

    switch (kind) {
      case PickKind.stale:
        // 久词：复习时间升序 → 含义数量升序 → 含义字数升序 → 难度升序
        //      → 净错数升序 → 字母升序 → 编号升序
        var c = by(aAt, bAt, asc: true);
        if (c != 0) return c;
        c = by(a.meaningCount, b.meaningCount, asc: true);
        if (c != 0) return c;
        c = by(a.meaningCharacterCount, b.meaningCharacterCount, asc: true);
        if (c != 0) return c;
        c = by(a.difficulty, b.difficulty, asc: true);
        if (c != 0) return c;
        c = by(aNet, bNet, asc: true);
        if (c != 0) return c;
        c = a.spelling.toLowerCase().compareTo(b.spelling.toLowerCase());
        if (c != 0) return c;
        return aId.compareTo(bId);

      case PickKind.hard:
        // 难词：难度降序 → 净错数降序 → 含义数量降序 → 含义字数降序
        //      → 复习时间升序 → 字母升序 → 编号升序
        var c = by(a.difficulty, b.difficulty, asc: false);
        if (c != 0) return c;
        c = by(aNet, bNet, asc: false);
        if (c != 0) return c;
        c = by(a.meaningCount, b.meaningCount, asc: false);
        if (c != 0) return c;
        c = by(a.meaningCharacterCount, b.meaningCharacterCount, asc: false);
        if (c != 0) return c;
        c = by(aAt, bAt, asc: true);
        if (c != 0) return c;
        c = a.spelling.toLowerCase().compareTo(b.spelling.toLowerCase());
        if (c != 0) return c;
        return aId.compareTo(bId);

      case PickKind.wrong:
        // 错词：复习时间升序 → 净错数降序 → 含义数量升序 → 含义字数升序
        //      → 难度升序 → 字母升序 → 编号升序
        var c = by(aAt, bAt, asc: true);
        if (c != 0) return c;
        c = by(aNet, bNet, asc: false);
        if (c != 0) return c;
        c = by(a.meaningCount, b.meaningCount, asc: true);
        if (c != 0) return c;
        c = by(a.meaningCharacterCount, b.meaningCharacterCount, asc: true);
        if (c != 0) return c;
        c = by(a.difficulty, b.difficulty, asc: true);
        if (c != 0) return c;
        c = a.spelling.toLowerCase().compareTo(b.spelling.toLowerCase());
        if (c != 0) return c;
        return aId.compareTo(bId);
    }
  }
}
