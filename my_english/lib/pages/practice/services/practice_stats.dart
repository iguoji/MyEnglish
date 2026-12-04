// dart:convert 提供 jsonEncode / jsonDecode：把统计表整体存成 settings 里的一段 JSON。
import 'dart:convert';

// services.dart 提供 MethodChannel：统计写进已有的设置通道，不新增数据表。
import 'package:flutter/services.dart';

import '../../../models/word.dart';

///
/// 默写统计：每个单词的对错次数与最近复习时间。
///
/// 界面使用的统计快照。正式结算由原生数据库事务更新，界面只接收已提交的结果。
///
class PracticeStats {
  ///
  /// 从一段 JSON 恢复统计表；空字符串或坏数据都当作「还没练过」。
  PracticeStats.fromJson(String? source) {
    if (source == null || source.isEmpty) return;
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final id = int.tryParse(entry.key.toString());
        final row = entry.value;
        if (id == null || row is! Map) continue;
        _rows[id] = (
          correct: (row['c'] as num?)?.toInt() ?? 0,
          wrong: (row['w'] as num?)?.toInt() ?? 0,
          reviewedAt: (row['r'] as num?)?.toInt(),
          recent: _decodeRecent(row['h']),
        );
        final streak = row['s'];
        _streaks[id] = streak is num && streak >= 0
            ? streak.toInt()
            : _trailingCorrect(_rows[id]!.recent);
        if (row['a'] is String) _attempts[id] = row['a'] as String;
      }
    } catch (_) {
      // 统计读坏了最多是「错词榜从头算」，绝不能让练习页起不来。
      // 这里不挑异常类型：JSON 语法错误、类型不符、极端嵌套都可能出现，
      // 任何一种都不值得让整页白屏。
      _rows.clear();
      _streaks.clear();
      _attempts.clear();
    }
  }

  ///
  /// JSON 里最多保留的默写历史条数。
  ///
  /// 历史用于展示；连续正确次数单独保存，不受历史长度限制。
  static const int _maxHistory = 100;

  final Map<int, int> _streaks = <int, int>{};
  final Map<int, String> _attempts = <int, String>{};

  static int _trailingCorrect(List<bool> recent) {
    var streak = 0;
    for (final correct in recent.reversed) {
      if (!correct) break;
      streak += 1;
    }
    return streak;
  }

  ///
  /// 把 JSON 里的对错历史解码成列表：'1' 是对、'0' 是错。
  /// 读坏的字符直接丢掉，历史读不出来不影响对错次数和排序。
  static List<bool> _decodeRecent(Object? value) {
    final recent = <bool>[
      for (final char in (value?.toString() ?? '').split(''))
        if (char == '0' || char == '1') char == '1',
    ];
    return recent.length > _maxHistory
        ? recent.sublist(recent.length - _maxHistory)
        : recent;
  }

  ///
  /// 一行统计：正确次数、错误次数、最近一次默写的毫秒时间戳、最近若干次对错。
  ///
  /// reviewedAt 为 null 表示这个词从没被默写过；recent 按从旧到新排列。
  final Map<int, ({int correct, int wrong, int? reviewedAt, List<bool> recent})>
  _rows =
      <int, ({int correct, int wrong, int? reviewedAt, List<bool> recent})>{};

  ///
  /// 当前统计里一共有多少个单词的行。
  int get wordCount => _rows.length;

  ///
  /// 取某个词的统计；没有记录时返回「没练过」的一组零值。
  ({int correct, int wrong, int? reviewedAt, List<bool> recent}) of(
    int wordId,
  ) =>
      _rows[wordId] ??
      (correct: 0, wrong: 0, reviewedAt: null, recent: const <bool>[]);

  ///
  /// 最近 5 次默写结果，从旧到新；没练过返回空列表，由界面补空心圆点。
  ///
  /// 这里只给界面看，结算算「连对变易」时直接用 [of] 里的完整历史。
  List<bool> recentOf(int wordId) {
    final recent = of(wordId).recent;
    return recent.length > 5 ? recent.sublist(recent.length - 5) : recent;
  }

  ///
  /// 错误次数：错词排序的第一依据。
  int wrongOf(int wordId) => of(wordId).wrong;

  ///
  /// 净错数 = 累计错误次数 - 累计正确次数。
  ///
  /// 开发者想法里错词池和难词排序都用它：答对一次就减一，降到 0 就从
  /// 错词池毕业。一次 Map 查询就算完，不需要另外存一份。
  int netWrongOf(int wordId) {
    final row = of(wordId);
    return row.wrong - row.correct;
  }

  ///
  /// 复习时间：久词排序的第一依据。没练过当成「最久没练」，排在最前。
  int? reviewedAtOf(int wordId) => of(wordId).reviewedAt;

  ///
  /// 记录一次默写结果：答对加正确次数，答错加错误次数，并刷新复习时间。
  ///
  /// [now] 由调用方传入毫秒时间戳，便于测试断言，也让一次结算共用同一时刻。
  void record(int wordId, {required bool correct, required int now}) {
    final old = of(wordId);
    final recent = <bool>[...old.recent, correct];
    _streaks[wordId] = correct
        ? (_streaks[wordId] ?? _trailingCorrect(old.recent)) + 1
        : 0;
    _attempts.remove(wordId);
    _rows[wordId] = (
      correct: old.correct + (correct ? 1 : 0),
      wrong: old.wrong + (correct ? 0 : 1),
      reviewedAt: now,
      // 多留一些历史给「连对变易」用；圆点只展示其中最近 5 条。
      recent: recent.length > _maxHistory
          ? recent.sublist(recent.length - _maxHistory)
          : recent,
    );
  }

  ///
  /// 只留下 [existing] 里还在的单词，其余统计行丢掉。
  ///
  /// 生活化解释：统计表是「按单词编号记账」的，单词被删掉之后那些账
  /// 永远没人再翻，却会一直跟着整张 JSON 写进磁盘、越积越大。
  /// 所以每次词库变动后顺手清一次。
  ///
  /// 返回是否真的删掉了东西，调用方据此决定要不要重新落盘。
  bool retainOnly(Set<int> existing) {
    if (_rows.isEmpty) return false;
    final removed = _rows.keys.where((id) => !existing.contains(id)).toList();
    if (removed.isEmpty) return false;
    for (final id in removed) {
      _rows.remove(id);
      _streaks.remove(id);
      _attempts.remove(id);
    }
    return true;
  }

  ///
  /// 整张表序列化成 JSON，写回 settings。
  String toJson() => jsonEncode(<String, Object?>{
    for (final entry in _rows.entries)
      entry.key.toString(): <String, Object?>{
        'c': entry.value.correct,
        'w': entry.value.wrong,
        'r': entry.value.reviewedAt,
        // 对错历史用 1/0 串存，比数组省地方；读的时候再还原成 true/false。
        'h': entry.value.recent.map((ok) => ok ? '1' : '0').join(),
        's': _streaks[entry.key] ?? _trailingCorrect(entry.value.recent),
        'a': ?_attempts[entry.key],
      },
  });
}

///
/// 练习数据的存储口子：统计表、朗读续播位置等全部走原有的 settings 通道。
///
/// 单独抽一层是为了让 UI 不碰 MethodChannel：页面只管调用 [readSnapshot]、
/// [saveStats] 这类语义清楚的方法，通道细节收在这一处。
///
/// 关键设计：**一次读取，全部分发**。这些数据都住在 settings 表里，
/// 启动时如果每个方法各查一次全表，就是六次一模一样的查询。
/// [readSnapshot] 一次性读回来，再由各字段从同一份结果里取。
class PracticeStorage {
  ///
  /// 创建存储口子；正式 App 用默认通道，测试可以注入假通道。
  const PracticeStorage({MethodChannel? channel})
    : _channel = channel ?? _defaultChannel;

  ///
  /// 与原生一致的通道名。
  static const MethodChannel _defaultChannel = MethodChannel(
    'my_english/settings',
  );

  ///
  /// 统计表在 settings 表里的键名。
  static const String statsKey = 'practiceStats';

  ///
  /// 朗读续播位置在 settings 表里的键名。
  static const String readingIndexKey = 'practiceReadingIndex';

  static const String readingWordIdKey = 'practiceReadingWordId';

  ///
  /// 临时单词编号在 settings 表里的键名（词库里点一下设为「这次就练它」）。
  static const String tempWordKey = 'practiceTempWord';

  /// 今日默写表在 settings 表里的键名。
  ///
  /// 值形如 2026-11-30|12,34,56：竖线前是日期，后面是当天已默写的词编号。
  /// 日期对不上就当作空表，第二天自动从头开始，不需要手动清理。
  static const String todayDictatedKey = 'practiceTodayDictated';

  /// 今日各模式停留时长在 settings 表里的键名。
  static const String moduleTimeKey = 'practiceModuleTime';

  /// 今日默写对错统计在 settings 表里的键名。
  ///
  /// 值形如 {"date":"2026-12-01","correct":2,"wrong":1}，
  /// 日期不是今天就把两项都归零。顶栏那串对错数字读的就是它。
  static const String todayOutcomeKey = 'practiceTodayOutcome';

  final MethodChannel _channel;

  ///
  /// 一次读出练习页需要的全部数据。
  ///
  /// 只查一次 settings 全表，然后就地解析成六个字段。原来的写法是六个方法
  /// 各自 invoke 一次 getSettings，启动时等于把同一张表读了六遍。
  Future<PracticeSnapshot> readSnapshot() async {
    final rows = await _channel.invokeMapMethod<String, Object?>(
      'getPracticeSettings',
    );
    return _snapshotFromRows(rows ?? const <String, Object?>{});
  }

  PracticeSnapshot _snapshotFromRows(Map<Object?, Object?> rows) {
    final today = _todayKey();
    String? text(String key) {
      final row = rows[key];
      if (row is! Map) return null;
      return row['value']?.toString();
    }

    return PracticeSnapshot(
      stats: PracticeStats.fromJson(text(statsKey)),
      readingIndex: int.tryParse(text(readingIndexKey) ?? '') ?? 0,
      readingWordId: int.tryParse(text(readingWordIdKey) ?? ''),
      tempWordId: int.tryParse(text(tempWordKey) ?? ''),
      todayDictated: _parseTodayDictated(text(todayDictatedKey), today),
      moduleTime: _parseModuleTime(text(moduleTimeKey), today),
      todayOutcome: _parseTodayOutcome(text(todayOutcomeKey), today),
      date: today,
    );
  }

  /// 一次事务保存整笔成绩；相同 attemptId 重试不会重复记账。
  Future<PracticeSettlement> settleDictation({
    required int wordId,
    required bool correct,
    required int threshold,
    required DateTime now,
    required String attemptId,
  }) async {
    final result = await _channel
        .invokeMapMethod<Object?, Object?>('settleDictation', <String, Object?>{
          'id': wordId,
          'correct': correct,
          'threshold': threshold,
          'reviewed_at': now.millisecondsSinceEpoch,
          'date': _dateKey(now),
          'attempt_id': attemptId,
        });
    final word = result?['word'];
    final settings = result?['settings'];
    if (word is! Map || settings is! Map) {
      throw StateError('数据库未返回完整的结算结果');
    }
    return PracticeSettlement(
      word: Word.fromMap(Map<Object?, Object?>.from(word)),
      snapshot: _snapshotFromRows(Map<Object?, Object?>.from(settings)),
    );
  }

  ///
  /// 写一个字符串类型的设置值（统计表、索引、临时单词编号共用）。
  Future<void> _writeString(String key, String value) =>
      _channel.invokeMethod<void>('setSetting', <String, Object?>{
        'key': key,
        'value': value,
        'type': 'string',
      });

  ///
  /// 保存整张统计表。
  Future<void> saveStats(PracticeStats stats) =>
      _writeString(statsKey, stats.toJson());

  ///
  /// 保存朗读续播到的下标。
  Future<void> saveReadingIndex(int index) =>
      _writeString(readingIndexKey, index.toString());

  Future<void> saveReadingPosition(int index, int? wordId) async {
    // 编号优先；词库增删导致下标移动时仍能找到原来的词。
    await _writeString(readingWordIdKey, wordId?.toString() ?? '');
    await saveReadingIndex(index);
  }

  ///
  /// 保存临时单词编号；传 null 表示清除。
  Future<void> saveTempWord(int? wordId) =>
      _writeString(tempWordKey, wordId?.toString() ?? '');

  /// 保存今日默写表；覆盖写入，日期用保存当天的日期。
  Future<void> saveTodayDictated(Set<int> ids, {String? date}) =>
      _writeString(todayDictatedKey, '${date ?? _todayKey()}|${ids.join(",")}');

  /// 保存今天默写答对、答错的次数，日期跟着保存当天走。
  Future<void> saveTodayOutcome(int correct, int wrong) => _writeString(
    todayOutcomeKey,
    jsonEncode(<String, Object?>{
      'date': _todayKey(),
      'correct': correct < 0 ? 0 : correct,
      'wrong': wrong < 0 ? 0 : wrong,
    }),
  );

  /// 保存今日各模式的累计停留秒数。
  Future<void> saveModuleTime(Map<String, int> seconds, {String? date}) =>
      _writeString(
        moduleTimeKey,
        jsonEncode(<String, Object?>{
          'date': date ?? _todayKey(),
          'dictation': seconds['dictation'] ?? 0,
          'reading': seconds['reading'] ?? 0,
        }),
      );

  // ---- 解析：把 settings 表里那几个键还原成强类型 ------------------------

  /// 解析今日默写表；日期对不上或格式不对都当作空表。
  Set<int> _parseTodayDictated(String? raw, String today) {
    if (raw == null || raw.isEmpty) return <int>{};
    final parts = raw.split('|');
    // 格式不对或不是今天存的，直接当空表重新开始。
    if (parts.length != 2 || parts[0] != today) return <int>{};
    final ids = <int>{};
    for (final piece in parts[1].split(',')) {
      final id = int.tryParse(piece);
      if (id != null) ids.add(id);
    }
    return ids;
  }

  /// 解析今日对错次数；日期不是今天就归零。
  ({int correct, int wrong}) _parseTodayOutcome(String? raw, String today) {
    if (raw == null || raw.isEmpty) return (correct: 0, wrong: 0);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['date'] != today) {
        return (correct: 0, wrong: 0);
      }
      final correct = (decoded['correct'] as num?)?.toInt() ?? 0;
      final wrong = (decoded['wrong'] as num?)?.toInt() ?? 0;
      return (correct: correct < 0 ? 0 : correct, wrong: wrong < 0 ? 0 : wrong);
    } catch (_) {
      return (correct: 0, wrong: 0);
    }
  }

  /// 解析今日各模式停留秒数；日期不是今天就归零。
  Map<String, int> _parseModuleTime(String? raw, String today) {
    final fresh = <String, int>{'dictation': 0, 'reading': 0};
    if (raw == null || raw.isEmpty) return fresh;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['date'] != today) return fresh;
      return <String, int>{
        'dictation': (decoded['dictation'] as num?)?.toInt() ?? 0,
        'reading': (decoded['reading'] as num?)?.toInt() ?? 0,
      };
    } catch (_) {
      return fresh;
    }
  }

  /// 当天的日期键，形如 2026-11-30，用来区分是不是昨天的记录。
  String _todayKey() {
    return _dateKey(DateTime.now());
  }

  static String _dateKey(DateTime now) {
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year}-$month-$day';
  }
}

///
/// 练习页启动时需要的一份数据快照。
///
/// 六个字段来自同一张 settings 表，所以放在一个对象里一次性返回，
/// 页面只要 await 一次就够，不必再各自查库。
class PracticeSnapshot {
  const PracticeSnapshot({
    required this.stats,
    required this.readingIndex,
    required this.tempWordId,
    required this.todayDictated,
    required this.moduleTime,
    required this.todayOutcome,
    this.readingWordId,
    this.date = '',
  });

  /// 默写统计表。
  final PracticeStats stats;

  /// 朗读续播到的下标。
  final int readingIndex;

  final int? readingWordId;

  final String date;

  /// 临时单词编号；没有就是 null。
  final int? tempWordId;

  /// 今日已默写过的词编号。
  final Set<int> todayDictated;

  /// 今日在默写 / 朗读各自停留的秒数。
  final Map<String, int> moduleTime;

  /// 今日默写答对、答错的次数。
  final ({int correct, int wrong}) todayOutcome;
}

class PracticeSettlement {
  const PracticeSettlement({required this.word, required this.snapshot});

  final Word word;
  final PracticeSnapshot snapshot;
}
