// dart:async 提供 unawaited：启动异步任务时不阻塞、也不丢失错误处理。
import 'dart:async';
// convert 提供 jsonDecode / JsonEncoder：设置抽屉的数据导入导出要走它。
import 'dart:convert';

// material.dart 提供页面、脚手架、加载指示器等基础组件。
import 'package:flutter/material.dart';
// services.dart 提供系统导航条颜色与剪贴板：底部键盘染色、复制邮箱都要用。
import 'package:flutter/services.dart';
// url_launcher 用来从设置抽屉打开项目仓库。
import 'package:url_launcher/url_launcher.dart';

// 引入全局设计令牌与 Toast。
import '../../common/theme.dart';
import '../../common/toast.dart';
// 引入单词模型、含义分隔符常量与发音服务。
import '../../models/meaning.dart';
import '../../models/word.dart';
import '../../services/word_audio.dart';
import '../../services/word_audio_cache.dart';
import '../../services/file_io.dart';
import '../../services/app_log.dart';
import '../../store/settings.dart';
// 引入单词 Store（读整本词库）。
import '../../store/word.dart';
// 公共二次确认框与首页设置抽屉、添加单词表单。
import '../../widgets/app_confirm_dialog.dart';
import '../home/widgets/home_drawer.dart';
import '../home/widgets/word_form_sheet.dart';
// 引入本页的服务层与子组件。
import 'services/practice_stats.dart';
import 'services/word_picker.dart';
import 'widgets/difficulty_bar.dart';
import 'widgets/practice_header.dart';
import 'widgets/dictation_view.dart';
import 'widgets/reading_view.dart';
import 'widgets/practice_library_drawer.dart';

///
/// 朗读模式每个词读几遍。
///
/// 3.0 之后朗读不提供设置项：随身听已经下线，朗读是固定节奏的跟读。
/// 写在这里而不是散在 build 里，是为了让「这个数字是刻意的产品决定」
/// 这件事有个落脚点。
const int kReadingRepeat = 3;

///
/// 朗读模式两遍之间停几秒。
const int kReadingIntervalSeconds = 2;

///
/// 练习主页：App 打开后看到的第一个页面。
///
/// 界面骨架：顶栏两行（应用名 + 模式 · 时长⌄）+ 词库难度分布条 + 一张大卡片。
/// 顶栏下拉切「默写 / 朗读」两种玩法：
/// - 默写：按久/难/错轮换选词，听音拼写、逐条选释义，答完后由「下一题」推进。
/// - 朗读：按列表顺序循环，每词读固定几遍、间隔固定秒数，再读几条中文释义。
///
/// 词库与设置不在这里重做：左上按钮滑出词库抽屉，右上按钮滑出设置抽屉，
/// 两者都在当前页内展开，不新开页面。
class PracticePage extends StatefulWidget {
  ///
  /// 依赖都可以注入，方便测试；正式 App 全部使用默认值。
  const PracticePage({
    this.store,
    this.settings,
    this.audioPlayer,
    this.storage,
    this.fileIo,
    super.key,
  });

  /// 单词 Store。
  final WordStore? store;

  /// 全局设置（口音、释义分隔符）。
  final SettingsStore? settings;

  /// 发音服务。
  final WordAudioPlayer? audioPlayer;

  /// 练习统计与续播位置的存储口子。
  final PracticeStorage? storage;

  /// 系统文件读写口子，设置抽屉的导入导出与日志导出共用。
  final LocalFileIo? fileIo;

  @override
  State<PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<PracticePage> {
  /// 控制左右抽屉：左词库、右设置都直接从当前页面滑出。
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// 实际使用的 Store。
  late final WordStore _store;

  /// 实际使用的设置。
  late final SettingsStore _settings;

  /// 实际使用的发音服务。
  late final WordAudioPlayer _audioPlayer;

  /// 统计存储口子。
  late final PracticeStorage _storage;

  /// 设置抽屉里的导入、导出和日志导出共用的文件服务。
  late final LocalFileIo _fileIo;

  /// 整本词库。
  List<Word> _words = const <Word>[];

  /// 默写统计表。
  late PracticeStats _stats;

  /// 选词引擎（词库或统计变化后重建）。
  WordPicker? _picker;

  /// 当前模式，默认默写。
  PracticeMode _mode = PracticeMode.dictation;

  /// 默写：已经出过几个词（轮换节拍）。
  int _dictationTurn = 0;

  /// 默写：当前这个词。
  Word? _dictationWord;

  /// 默写：当前词是第几次换的，用来重建拼写框（Key 变化 = 全新一题）。
  int _dictationSerial = 0;

  /// 当前题刚答完时暂存的结算结果。
  ///
  /// 这里不写统计、不改难度；只有点「下一题」才拿它真正结算。
  /// 点「再试一次」把它丢掉，库和圆点都保持原样。
  ({int wordId, bool correct, int elapsedMs})? _pendingDictationResult;

  /// 今日默写表：当天已经默写过的词编号，下一个词要排除它们。
  Set<int> _todayDictated = <int>{};

  /// 今日默写答对、答错的题数；顶栏那串「✓ 1 ✕ 0」读的是这两个数。
  /// 只在结算时更新，跨天归零，和统计表里的累计对错数不是一回事。
  int _todayCorrect = 0;
  int _todayWrong = 0;

  /// 发音请求序号：快速连点时只有最后一次播放有权关闭喇叭动画，
  /// 否则先被中断的旧播放会把新播放的波纹提前关掉。
  int _playGeneration = 0;

  /// 页面级横向滑动累计位移，只有往右滑（正值）才用来打开左抽屉。
  double _pageDragDistance = 0;

  /// 今日在默写/朗读各自停留的秒数，顶栏只显示当前模式的那一格。
  Map<String, int> _moduleSeconds = <String, int>{'dictation': 0, 'reading': 0};

  /// 每秒给当前模式累加停留时长的计时器。
  Timer? _timeTimer;

  /// 距上次把时长写进 settings 过了多少秒，攒够 10 秒落一次盘。
  int _timeSaveTick = 0;

  /// 今日日期键；检测到跨天时把两张时间表清零重新计。
  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  String _timeDate = '';

  /// 当前模式已停留的秒数；顶栏那一格数字直接监听它。
  ///
  /// 用 ValueNotifier 而不是 setState：计时器每秒都会变一次，
  /// 但变的是同一个数字，没必要让整页跟着重建。
  final ValueNotifier<int> _elapsedSeconds = ValueNotifier<int>(0);

  /// 当前模式在存储表里对应的键。
  String get _modeKey =>
      _mode == PracticeMode.dictation ? 'dictation' : 'reading';

  /// 朗读：当前下标。
  int _readIndex = 0;

  /// 发音中的词（喇叭波纹状态）。
  bool _isPlaying = false;

  /// 数据是否还在加载。
  bool _loading = true;

  /// 加载是否失败及原因。
  String? _loadError;

  ///
  /// 默写有词可练时，底部安全区交给题卡自己处理：
  /// 键盘段要连系统手势区一起铺成面板色，候选区也不再叠一层底部留白。
  /// 加载中、出错、空词库和朗读模式仍由页面统一避开底部安全区。
  bool get _dictationOwnsBottom =>
      !_loading &&
      _loadError == null &&
      _words.isNotEmpty &&
      _mode == PracticeMode.dictation &&
      _dictationWord != null;

  ///
  /// 词库抽屉首帧该滚到哪——当前词确定时就算好，不等抽屉打开。
  ///
  /// 为什么必须提前算：抽屉关闭时 Flutter 不会构建里面的列表，所以
  /// 「打开后再定位」只能发生在滑入动画途中，用户会看到内容先停在第 0 行、
  /// 再跳到中间。把「算偏移」这一步提前到这里（纯计算，不碰渲染），
  /// 抽屉第一次构建就能直接落在正确位置，滑入过程中完全不动。
  ///
  /// 返回 null 时抽屉退回老路径（打开后自己定位）。
  double? get _libraryInitialOffset {
    final currentId = _currentLibraryWordId;
    if (currentId == null || _words.isEmpty) return null;
    // 分组口径必须和抽屉里完全一致：按难度降序，难度小于 0 并到 0。
    final grouped = <int, List<Word>>{};
    for (final word in _words) {
      final level = word.difficulty < 0 ? 0 : word.difficulty;
      grouped.putIfAbsent(level, () => <Word>[]).add(word);
    }
    final groups = grouped.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    // 可视区高度按屏幕高度减去搜索框那一块估算；抽屉默认全部展开。
    final viewport = PracticeLibraryLayout.viewportHeightOf(
      MediaQuery.sizeOf(context).height,
    );
    final raw = PracticeLibraryLayout.wordOffsetOf(
      groups: groups,
      wordId: currentId,
      collapsedLevels: const <int>{},
      viewportHeight: viewport,
    );
    // 负数表示这个词本来就在第一屏里，不需要滚动。
    return raw == null || raw <= 0 ? 0 : raw;
  }

  /// 当前正在练习的词编号，词库抽屉据此定位并标记绿色圆点。
  /// 默写看当前题，朗读看播放下标；词库为空或下标越界时返回 null。
  int? get _currentLibraryWordId {
    if (_mode == PracticeMode.reading) {
      if (_readIndex < 0 || _readIndex >= _words.length) return null;
      return _words[_readIndex].id;
    }
    return _dictationWord?.id;
  }

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? LocalWordStore.instance;
    // 设置必须由 App 根部注入（启动时已从数据库读过）。
    // 这里不再回退到 inMemory：那样一旦调用方漏传，所有设置改动都只改内存、
    // 不落盘，而且界面上完全看不出来。
    final injected = widget.settings;
    if (injected == null) {
      throw StateError('PracticePage 必须传入已加载的 SettingsStore');
    }
    _settings = injected;
    _audioPlayer = widget.audioPlayer ?? LocalWordAudioPlayer();
    _storage = widget.storage ?? const PracticeStorage();
    _fileIo = widget.fileIo ?? const LocalFileIo();
    _stats = PracticeStats.fromJson(null);
    // 设置抽屉就在本页，口音等改动要立刻反映到顶栏与发音。
    _settings.addListener(_handleSettingsChanged);
    // 每秒给当前模式累加停留时长；每 10 秒落一次盘，避免频繁写设置表。
    //
    // 这里刻意不调 setState：顶栏只显示一个 HH:MM:SS，每秒重建整页会让
    // 难度条、题卡、词库抽屉全部跟着重算一遍。改成只刷新那一格数字。
    _timeDate = _todayKey();
    _timeTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final today = _todayKey();
      if (today != _timeDate) {
        // 跨天了：今天的时长从零开始，昨天的数字不再留在顶栏。
        _timeDate = today;
        _moduleSeconds = <String, int>{'dictation': 0, 'reading': 0};
        _todayDictated = <int>{};
        _todayCorrect = 0;
        _todayWrong = 0;
        _elapsedSeconds.value = 0;
        unawaited(_storage.saveModuleTime(_moduleSeconds));
        unawaited(_storage.saveTodayDictated(_todayDictated));
        unawaited(_storage.saveTodayOutcome(_todayCorrect, _todayWrong));
      }
      final next = (_moduleSeconds[_modeKey] ?? 0) + 1;
      _moduleSeconds[_modeKey] = next;
      _elapsedSeconds.value = next;
      _timeSaveTick += 1;
      if (_timeSaveTick >= 10) {
        _timeSaveTick = 0;
        unawaited(_storage.saveModuleTime(_moduleSeconds));
      }
    });
    unawaited(_load());
  }

  /// 设置抽屉改了口音等设置后刷新本页。
  void _handleSettingsChanged() {
    if (mounted) setState(() {});
  }

  ///
  /// 一次性加载词库与练习数据。
  ///
  /// 只发两个请求：一个读词库，一个读 settings（练习数据全在那张表里，
  /// 由 [PracticeStorage.readSnapshot] 一次取回）。原来的写法是六个方法
  /// 各查一次 getSettings，启动时等于把同一张表读了六遍。
  Future<void> _load() async {
    try {
      final results = await Future.wait<Object?>(<Future<Object?>>[
        _store.getAll(),
        _storage.readSnapshot(),
      ]);
      final words = results[0] as List<Word>;
      final snapshot = results[1] as PracticeSnapshot;
      if (!mounted) return;

      // 统计表里可能还留着已经被删掉的单词，顺手清一遍再落盘，
      // 免得那段 JSON 只增不减、越存越大。
      final liveIds = <int>{
        for (final word in words)
          if (word.id != null) word.id!,
      };
      final stats = snapshot.stats;
      if (stats.retainOnly(liveIds)) {
        unawaited(_storage.saveStats(stats));
      }

      _words = words;
      _stats = stats;
      _todayDictated = snapshot.todayDictated;
      _moduleSeconds = snapshot.moduleTime;
      _elapsedSeconds.value = snapshot.moduleTime[_modeKey] ?? 0;
      _todayCorrect = snapshot.todayOutcome.correct;
      _todayWrong = snapshot.todayOutcome.wrong;
      final readIndex = snapshot.readingIndex;
      final tempWordId = snapshot.tempWordId;
      _picker = WordPicker(allWords: words, stats: stats);
      // 把当前词表交给离线语音缓存服务，否则抽屉里的「离线语音」
      // 拿不到词表，点击后什么也不会发生。
      unawaited(
        WordAudioCache.instance.setWordList(
          words.map((word) => word.spelling).toList(),
        ),
      );
      // 朗读下标钳制到词库范围内。
      _readIndex = words.isEmpty
          ? 0
          : (readIndex < 0 ? 0 : readIndex % words.length);

      // 默写首词：临时单词优先，否则按轮换规则取第一个。
      //
      // 这里有一处曾经出过问题的细节：临时单词（长按词库按钮或点词库行选中的
      // 那个词）原本是「不受今日已默写表限制」的。结果是——练完 heart、
      // 结算后 heart 进了今日表，但只要 _load() 再跑一次（改词、删词、导入
      // 备份都会触发），它又会把 heart 当首词放回来，于是同一个词一天练两遍。
      //
      // 现在的规则是：**临时单词也要让位于今日已默写表**。用户明确指定的词
      // 在当天练过之后就不再自动回到题卡上；真想再练，重新点一次即可
      // （点选属于用户主动行为，那时会把它的统计和今日表一起重置）。
      Word? first;
      if (tempWordId != null && !_todayDictated.contains(tempWordId)) {
        for (final word in words) {
          if (word.id == tempWordId) {
            first = word;
            break;
          }
        }
      }
      // 兜底按轮换规则取第一个，同样排除今日已默写过的词。
      //
      // 这里把节拍一并归零：_load() 意味着词库或统计发生了变化（改词、
      // 删词、导入备份），此时旧节拍已经对不上新的池子，继续沿用会让
      // 接下来的几拍都落在不合适的类别上。
      _dictationTurn = 0;
      first ??= _picker?.pick(0, exclude: _todayDictated)?.word;
      _dictationWord = first;
      // 留一条选词痕迹：出问题时能直接从日志里看出「为什么挑到了它」，
      // 不用再靠猜。只在加载（含改词、删词、导入后的重载）时写一次。
      AppLog.i(
        'practice',
        '加载选词 首词=${first?.spelling ?? "无"} '
            '临时词=${tempWordId ?? "无"} '
            '今日已练=${_todayDictated.length} 词库=${words.length}',
      );
      // 数据被抽屉改动后重新加载，题卡必须整体重建，不能保留上一题的完成态。
      _dictationSerial += 1;
      _pendingDictationResult = null;

      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '$error';
      });
    }
  }

  ///
  /// 统计词库里各难度的数量，交给难度条显示。
  /// null 难度并进 0（无难度），和词库列表的口径一致。
  Map<int, int> get _difficultyCounts {
    final counts = <int, int>{};
    for (final word in _words) {
      final level = word.difficulty < 0 ? 0 : word.difficulty;
      counts[level] = (counts[level] ?? 0) + 1;
    }
    return counts;
  }

  ///
  /// 切换默写/朗读模式；切走时停掉正在播放的声音。
  void _onModeChanged(PracticeMode mode) {
    if (mode == _mode) return;
    // 让正在进行的播放失效：切模式后它的收尾不能再改喇叭状态。
    _playGeneration += 1;
    unawaited(_audioPlayer.stop());
    // 切换前先把当前累计落盘，避免不足 10 秒的部分丢失。
    unawaited(_storage.saveModuleTime(_moduleSeconds));
    setState(() {
      _mode = mode;
      _isPlaying = false;
      // 切模式时丢掉未结算的默写结果，避免回来后误结算旧题。
      _pendingDictationResult = null;
    });
    // 顶栏显示的是「当前模式」的累计时长，切模式要立刻换成另一格。
    _elapsedSeconds.value = _moduleSeconds[_modeKey] ?? 0;
  }

  ///
  /// 默写：点喇叭播放当前词发音，播放状态由 Future 的完成来收尾。
  Future<void> _playDictationAudio() async {
    final word = _dictationWord;
    if (word == null) return;
    // 每次点击都领一个新的序号。点得快时，上一段播放会被新播放打断，
    // 它的 finally 若照常把状态关掉，新播放就没有波纹了；
    // 只有序号仍是最新那一次，才允许收尾关动画。
    final generation = ++_playGeneration;
    setState(() => _isPlaying = true);
    try {
      await _audioPlayer.playRandomChannel(word.spelling, _settings.accent);
    } catch (_) {
      // 播放失败不打断默写；喇叭动画照常收尾。
    } finally {
      if (mounted && generation == _playGeneration) {
        setState(() => _isPlaying = false);
      }
    }
  }

  ///
  /// 默写完成：只暂存结果，不写统计。
  ///
  /// 全部释义答完后题卡停在完成态；左上角圆点会在题卡内部预览这一笔，
  /// 但统计、难度和复习时间都不动。只有点击「下一题」才调用结算。
  void _onDictationCompleted(bool correct, int elapsedMs) {
    final word = _dictationWord;
    if (word == null) return;
    // 先单独取出编号，Dart 才能确认这里已经是 int，而不是 int?。
    final wordId = word.id;
    if (wordId == null) return;
    _pendingDictationResult = (
      wordId: wordId,
      correct: correct,
      elapsedMs: elapsedMs < 0 ? 0 : elapsedMs,
    );
  }

  ///
  /// 完成态点「再试一次」：丢掉暂存结果。
  ///
  /// 统计表从完成前到现在一笔都没写，所以不需要回滚；题卡内部重置后，
  /// 左上角圆点自然回到原来的 5 条历史记录。
  void _onDictationRetry() {
    _pendingDictationResult = null;
  }

  ///
  /// 点击「下一题」时真正结算当前词，再按轮换规则换词。
  ///
  /// 规则照 memory/开发者想法.md：答错难度 +1；答对时看最近 N 次是否全对，
  /// 达到「连对变易」阈值且难度大于 0 才 -1。N 取设置里的阈值。
  Future<void> _onDictationNext() async {
    if (_mode != PracticeMode.dictation) return;
    final settled = await _settlePendingDictation();
    if (!mounted || _mode != PracticeMode.dictation) return;

    final word = _dictationWord;
    if (word == null) return;

    // 结算结果先并回词库和选词引擎，下一题才会按新的难度/复习时间挑。
    // _words 可能是 Store 返回的只读列表，不能直接改下标；
    // 先复制一份可修改的列表，再整体替换，避免 UnsupportedError。
    if (settled != null) {
      final nextWords = List<Word>.of(_words);
      final index = nextWords.indexWhere((item) => item.id == settled.id);
      if (index >= 0) nextWords[index] = settled;
      _words = nextWords;
      _picker = WordPicker(allWords: _words, stats: _stats);
    }

    // 排除今日已默写过的词，再把当前词也并进去，避免立刻重复。
    final exclude = <int>{..._todayDictated};
    final currentId = settled?.id ?? word.id;
    if (currentId != null) exclude.add(currentId);
    final next = _picker?.pick(_dictationTurn + 1, exclude: exclude);

    if (!mounted) return;
    setState(() {
      // 走了兜底就把节拍重置：下一次仍从久词开始（pick 的参数是 _dictationTurn + 1，
      // 所以这里置 3 会让下一拍落在 4，4 % 4 == 0 即久词）。
      _dictationTurn = next?.fallback == true ? 3 : _dictationTurn + 1;
      _dictationWord = next?.word;
      _dictationSerial += 1;
    });
    // 和听音辨义换题一样，新词自动发音一次。
    unawaited(_playDictationAudio());
  }

  ///
  /// 按开发者想法里的「单词结算」写一笔真实结果。
  ///
  /// 返回的单词已经按新难度和新复习时间复制好，调用方负责并回 [_words]。
  Future<Word?> _settlePendingDictation() async {
    final pending = _pendingDictationResult;
    if (pending == null) return null;
    _pendingDictationResult = null;

    final current = _dictationWord;
    if (current == null) {
      // 结算前当前词被清空（词库被导入或清空），这一笔没有可写入的对象。
      AppLog.i('practice', '默写结算跳过：当前词已不存在 wordId=${pending.wordId}');
      return null;
    }
    // 可空判断要写完整，Dart 才会把 current 提升为非空 Word。
    if (current.id != pending.wordId) {
      // 结算 await 期间当前词被换掉（词库抽屉里改词或删词都会触发重载），
      // 此时不能把结果记到另一个词头上，只能丢弃并留下痕迹。
      AppLog.i(
        'practice',
        '默写结算跳过：当前词已换成 ${current.id}，待结算的是 ${pending.wordId}',
      );
      return null;
    }
    final Word word = current;

    final now = DateTime.now();
    final threshold = _settings.streakToEasier < 1
        ? 1
        : _settings.streakToEasier;
    final history = _stats.of(pending.wordId).recent;
    final withCurrent = <bool>[...history, pending.correct];
    final tail = withCurrent.length > threshold
        ? withCurrent.sublist(withCurrent.length - threshold)
        : withCurrent;
    final shouldEasier =
        pending.correct &&
        tail.length >= threshold &&
        tail.every((ok) => ok) &&
        word.difficulty > 0;
    final difficulty = pending.correct
        ? (shouldEasier ? word.difficulty - 1 : word.difficulty)
        : word.difficulty + 1;
    final settled = word.copyWith(difficulty: difficulty, reviewedAt: now);

    try {
      // 只改难度与复习时间：释义不动，含义主键也不会跟着变号。
      await _store.updateProgress(
        pending.wordId,
        difficulty: difficulty,
        reviewedAt: now,
      );
      _stats.record(
        pending.wordId,
        correct: pending.correct,
        now: now.millisecondsSinceEpoch,
      );
      await _storage.saveStats(_stats);
      _todayDictated.add(pending.wordId);
      unawaited(_storage.saveTodayDictated(_todayDictated));
      // 顶栏统计只认今天：结算一次加一次，跟累计对错数分开存。
      if (pending.correct) {
        _todayCorrect += 1;
      } else {
        _todayWrong += 1;
      }
      unawaited(_storage.saveTodayOutcome(_todayCorrect, _todayWrong));
      AppLog.i(
        'practice',
        '默写结算 ${settled.spelling} correct=${pending.correct} '
            'difficulty=${word.difficulty}->$difficulty',
      );
      return settled;
    } catch (error) {
      AppLog.e('practice', '默写结算失败 ${settled.spelling}: $error');
      return null;
    }
  }

  ///
  /// 朗读：换词时把新下标写进设置，退出后能接着读。
  void _onReadIndexChanged(int index) {
    setState(() => _readIndex = index);
    unawaited(_storage.saveReadingIndex(index));
  }

  ///
  /// 左上按钮：直接在当前页左侧滑出词库抽屉。
  void _openLibraryDrawer() => _scaffoldKey.currentState?.openDrawer();

  ///
  /// 屏幕从左往右滑：划得够远就等同于点左上角词库按钮。
  ///
  /// 只认手指往右推（累计位移为正）：左侧抽屉本来就从屏幕左边滑出来，
  /// 往左划不打开它，避免误触。纵向滚动和点按也不受影响。
  void _handlePageHorizontalDrag(DragEndDetails details) {
    if (_pageDragDistance < 60) return;
    _openLibraryDrawer();
  }

  ///
  /// 右上按钮：直接在当前页右侧滑出首页同款设置抽屉。
  void _openSettingsDrawer() => _scaffoldKey.currentState?.openEndDrawer();

  ///
  /// 把选中的词设为临时单词并立刻切到它。
  ///
  /// 左侧词库抽屉和长按词库按钮的搜索面板都走这一条路径，
  /// 保证「临时单词只有一个、选完马上练」的行为完全一致。
  Future<void> _setTempWord(Word chosen) async {
    final chosenId = chosen.id;
    await _storage.saveTempWord(chosenId);
    if (!mounted) return;
    // 用户主动点名要练某个词，就把它从今日已默写表里摘出来。
    //
    // 为什么要这一步：今日表的作用是「轮换时不要再挑到它」，而不是
    // 「今天绝对不许再练」。用户明确点了这个词，说明他就是要现在练；
    // 如果只把它设成临时单词却不摘表，下一次 _load() 就会因为它已在表里
    // 而把它换掉，用户会觉得「我刚点的词怎么没了」。
    //
    // 反过来，摘表也保证了「练过 → 进表 → 不再自动出现」这条主线索完整：
    // 只有用户主动点选才能让一个词重新回到题卡上。
    final removed = chosenId != null && _todayDictated.remove(chosenId);
    if (removed) {
      unawaited(_storage.saveTodayDictated(_todayDictated));
    }
    setState(() {
      _mode = PracticeMode.dictation;
      _dictationTurn = 0;
      _dictationWord = chosen;
      _dictationSerial += 1;
      _pendingDictationResult = null;
    });
    unawaited(_playDictationAudio());
  }

  ///
  /// 长按左上按钮：沿用原来的搜索面板选临时单词。
  Future<void> _pickTempWord() async {
    if (_words.isEmpty) {
      Toast.show(context, '词库里还没有单词');
      return;
    }
    final chosen = await showModalBottomSheet<Word>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _TempWordPicker(words: _words),
    );
    if (chosen == null || !mounted) return;
    await _setTempWord(chosen);
  }

  /// Toast 只在页面还挂着时弹，避免抽屉关闭后的异步回调拿失效 context。
  void _showDrawerToast(String message) {
    if (mounted) Toast.show(context, message);
  }

  /// 把原生异常转成用户能看懂的一句话。
  String _describeDrawerError(Object error) {
    if (error is TimeoutException) {
      return error.message ?? '数据还在准备，请稍候。';
    }
    final details = error.toString().trim();
    return details.isEmpty ? error.runtimeType.toString() : details;
  }

  ///
  /// 设置抽屉：添加单词。关闭抽屉后复用首页同一个表单与 Store。
  Future<void> _drawerAddWord() async {
    _scaffoldKey.currentState?.closeEndDrawer();
    if (!mounted) return;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    await showWordFormSheet(
      context,
      onSubmit: (result) async {
        try {
          await _store.create(
            Word(spelling: result.spelling, meanings: result.meanings),
          );
          if (mounted) unawaited(_load());
        } catch (error) {
          _showDrawerToast('保存单词失败：${_describeDrawerError(error)}');
        }
      },
    );
  }

  ///
  /// 词库抽屉：编辑单词。沿用首页同一个表单和 Store 更新流程，
  /// 但不关闭抽屉——表单收起后仍停在词库界面。
  Future<void> _editWordFromDrawer(Word word) async {
    await showWordFormSheet(
      context,
      editing: word,
      onSubmit: (result) async {
        try {
          await _store.update(
            word.edited(spelling: result.spelling, meanings: result.meanings),
          );
          if (mounted) unawaited(_load());
        } catch (error) {
          _showDrawerToast('保存单词失败：${_describeDrawerError(error)}');
        }
      },
    );
  }

  ///
  /// 词库抽屉：删除单词。沿用首页的二次确认对话框和软删除流程。
  Future<void> _deleteWordFromDrawer(Word word) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      AppConfirmDialog(
        title: '删除单词',
        message: '确定要删除「${word.spelling}」吗？此操作无法撤销。',
        cancelKey: const Key('delete-cancel'),
        confirmKey: const Key('delete-confirm'),
        confirmLabel: '删除',
        confirmColor: AppTokens.danger,
      ),
    );
    if (!confirmed) return;
    final id = word.id;
    if (id == null) {
      _showDrawerToast('删除失败：该单词缺少编号');
      return;
    }
    try {
      await _store.delete(id);
      if (mounted) unawaited(_load());
    } catch (error) {
      _showDrawerToast('删除失败：${_describeDrawerError(error)}');
    }
  }

  ///
  /// 设置抽屉：导入 version=3 的完整备份。
  Future<void> _drawerImportData() async {
    // 关抽屉后再弹系统文件选择器，避免路由栈冲突。
    _scaffoldKey.currentState?.closeEndDrawer();
    if (!mounted) return;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    var imported = false;
    try {
      final jsonText = await _fileIo.pickJsonText();
      if (jsonText == null || jsonText.isEmpty) return;
      final decoded = jsonDecode(jsonText);
      if (decoded is! Map ||
          decoded['version'] != 3 ||
          decoded['words'] is! List) {
        throw const FormatException('请选择 version=3 的完整备份，旧数据需先转换为新格式');
      }
      final payload = Map<String, Object?>.from(decoded);
      await _store.importData(payload);
      imported = true;
      final importedCount = (payload['words'] as List)
          .where((row) => row is Map && row['deleted_at'] == null)
          .length;
      await _settings.reload();
      if (!mounted) return;
      // 整库已被替换，练习页自己的今日记录也要清掉，否则还按旧的排除表选词。
      setState(() {
        _todayDictated = <int>{};
        _todayCorrect = 0;
        _todayWrong = 0;
        _dictationTurn = 0;
        _pendingDictationResult = null;
      });
      unawaited(_storage.saveTodayDictated(_todayDictated));
      unawaited(_storage.saveTodayOutcome(_todayCorrect, _todayWrong));
      await _load();
      AppLog.i('data', '练习页导入完整备份 words=$importedCount');
      _showDrawerToast('已恢复 $importedCount 个单词及全部设置');
    } on FormatException catch (error) {
      _showDrawerToast(
        imported
            ? '备份已导入，但界面刷新失败，请重新打开应用：${error.message}'
            : '导入失败：${error.message}',
      );
    } catch (error) {
      _showDrawerToast(
        imported
            ? '备份已导入，但界面刷新失败，请重新打开应用：${_describeDrawerError(error)}'
            : '导入失败：${_describeDrawerError(error)}',
      );
    }
  }

  ///
  /// 设置抽屉：导出完整备份。
  Future<void> _drawerExportData() async {
    _scaffoldKey.currentState?.closeEndDrawer();
    if (!mounted) return;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    try {
      final payload = await _store.exportData();
      final jsonText = const JsonEncoder.withIndent('  ').convert(payload);
      final date = DateTime.now().toIso8601String().substring(0, 10);
      final saved = await _fileIo.writeExportJson(
        fileName: '死记硬背-$date.json',
        jsonText: jsonText,
      );
      if (saved == null) return;
      AppLog.i('data', '练习页导出完整备份：$saved');
      _showDrawerToast('已导出全部数据');
    } catch (error) {
      _showDrawerToast('导出失败：${_describeDrawerError(error)}');
    }
  }

  ///
  /// 设置抽屉：清空所有本地数据，二次确认后执行。
  Future<void> _drawerClearData() async {
    // 用 Scaffold 自己的方法关抽屉，不走 Navigator.pop，避免动到路由栈。
    _scaffoldKey.currentState?.closeEndDrawer();
    // 抽屉退出动画期间弹窗容易和路由栈打架，等一帧再弹确认框。
    if (!mounted) return;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final confirmed = await AppConfirmDialog.show(
      context,
      const AppConfirmDialog(
        title: '清空数据',
        message: '将删除全部单词（含释义）、所有设置与已下载的离线语音音频，此操作不可恢复。',
        cancelKey: Key('clear-cancel'),
        confirmKey: Key('clear-confirm'),
        confirmLabel: '确认清空',
      ),
    );
    if (!confirmed || !mounted) {
      AppLog.i('data', '清空数据已取消');
      return;
    }
    try {
      await _store.clearAll();
      await _settings.clearAll();
      await WordAudioCache.instance.clearCacheFiles();
      if (!mounted) return;
      // settings 已被清空，练习页自己的今日记录与计时也要归零。
      setState(() {
        _todayDictated = <int>{};
        _todayCorrect = 0;
        _todayWrong = 0;
        _dictationTurn = 0;
        _pendingDictationResult = null;
        _moduleSeconds = <String, int>{'dictation': 0, 'reading': 0};
      });
      unawaited(_storage.saveTodayDictated(_todayDictated));
      unawaited(_storage.saveTodayOutcome(_todayCorrect, _todayWrong));
      unawaited(_storage.saveModuleTime(_moduleSeconds));
      unawaited(_load());
      AppLog.i('data', '练习页清空全部本地数据');
      _showDrawerToast('已清空全部本地数据');
    } catch (error) {
      _showDrawerToast('清空失败：${_describeDrawerError(error)}');
    }
  }

  ///
  /// 设置抽屉：用系统浏览器打开项目仓库。
  Future<void> _drawerOpenGithub() async {
    _scaffoldKey.currentState?.closeEndDrawer();
    final uri = Uri.parse('https://github.com/iguoji/MyEnglish');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      debugPrint('无法打开浏览器：$uri');
    }
  }

  ///
  /// 设置抽屉：复制作者邮箱。
  Future<void> _drawerCopyEmail() async {
    const email = 'asgeg@qq.com';
    await Clipboard.setData(const ClipboardData(text: email));
    _scaffoldKey.currentState?.closeEndDrawer();
    _showDrawerToast('已复制作者邮箱：$email');
  }

  ///
  /// 设置抽屉：导出当天运行日志。
  Future<void> _drawerExportLog() async {
    _scaffoldKey.currentState?.closeEndDrawer();
    if (!mounted) return;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    try {
      final date = DateTime.now().toIso8601String().substring(0, 10);
      final saved = await _fileIo.exportLogFile(fileName: '死记硬背-日志-$date.txt');
      if (saved == null) return;
      AppLog.i('file', '练习页导出运行日志：$saved');
      _showDrawerToast('日志已导出');
    } catch (error) {
      _showDrawerToast('日志导出失败：${_describeDrawerError(error)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 默认让系统导航区跟着页面底色；默写键盘那一段由题卡自己覆盖成面板色。
    final systemUiStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: tokens.page,
      systemNavigationBarDividerColor: tokens.page,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemUiStyle,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: tokens.page,
        // 左侧是练习页专用的词库抽屉，右侧直接复用首页设置抽屉。
        drawer: PracticeLibraryDrawer(
          words: _words,
          stats: _stats,
          // 打开抽屉时定位到当前词，朗读自动换词时列表跟着可见滚动。
          currentWordId: _currentLibraryWordId,
          // 首帧偏移：当前词一确定就算好，抽屉打开时直接就位，
          // 不必等它滑出来再跳一下。
          initialScrollOffset: _libraryInitialOffset,
          onPick: (word) => unawaited(_setTempWord(word)),
          onEdit: _editWordFromDrawer,
          onDelete: _deleteWordFromDrawer,
        ),
        endDrawer: HomeDrawer(
          onAddWord: _drawerAddWord,
          settings: _settings,
          cache: WordAudioCache.instance,
          onImport: _drawerImportData,
          onExport: _drawerExportData,
          onClearData: _drawerClearData,
          onOpenGithub: _drawerOpenGithub,
          onCopyEmail: _drawerCopyEmail,
          onExportLog: _drawerExportLog,
        ),
        body: GestureDetector(
          // 屏幕从左往右滑也能滑出左侧词库抽屉。
          onHorizontalDragStart: (_) => _pageDragDistance = 0,
          onHorizontalDragUpdate: (details) =>
              _pageDragDistance += details.delta.dx,
          onHorizontalDragEnd: _handlePageHorizontalDrag,
          child: SafeArea(
            // 默写题卡自己处理底部安全区，才能把键盘色铺到屏幕最底边。
            bottom: !_dictationOwnsBottom,
            child: Column(
              children: [
                PracticeHeader(
                  mode: _mode,
                  elapsedSeconds: _elapsedSeconds,
                  todayCorrect: _todayCorrect,
                  todayWrong: _todayWrong,
                  onModeChanged: _onModeChanged,
                  onLibraryTap: _openLibraryDrawer,
                  onLibraryLongPress: _pickTempWord,
                  onSettingsTap: _openSettingsDrawer,
                ),
                DifficultyBar(counts: _difficultyCounts),
                const SizedBox(height: AppSpace.p2),
                // 正文区：加载中 / 出错 / 两种玩法。
                Expanded(child: _buildBody(tokens)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  ///
  /// 按当前状态渲染正文。
  Widget _buildBody(AppTokens tokens) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.p3),
          child: Text(
            '词库加载失败：$_loadError',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.fs5.copyWith(color: AppTokens.danger),
          ),
        ),
      );
    }
    if (_words.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.p3),
          child: Text(
            '还没有单词，点左上角词库按钮添加或导入',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.fs5.copyWith(color: tokens.textSecondary),
          ),
        ),
      );
    }

    if (_mode == PracticeMode.reading) {
      // 朗读下标理论上始终在范围内，这里再夹一次，避免词库被抽屉改小后越界。
      final readingIndex = _readIndex < 0 || _readIndex >= _words.length
          ? 0
          : _readIndex;
      final readingWord = _words[readingIndex];
      final readingId = readingWord.id;
      return ReadingView(
        key: const ValueKey<String>('reading'),
        words: _words,
        index: readingIndex,
        // 朗读是固定的跟读节奏，不提供设置项：
        // 每词 3 遍、每遍间隔 2 秒，和随身听当年的默认值一致。
        repeat: kReadingRepeat,
        intervalSeconds: kReadingIntervalSeconds,
        accent: _settings.accent,
        // 释义连接符是全站统一常量，两处读出来的句子才一致。
        definitionSeparator: kDefinitionSeparator,
        audioPlayer: _audioPlayer,
        onIndexChanged: _onReadIndexChanged,
        // 卡片左上角的历史圆点和上次默写时间。
        recentResults: readingId == null
            ? const <bool>[]
            : _stats.recentOf(readingId),
        lastReviewedAt: readingId == null
            ? null
            : _stats.reviewedAtOf(readingId),
      );
    }

    final word = _dictationWord;
    if (word == null) {
      return Center(
        child: Text(
          '没有可默写的单词',
          style: Theme.of(
            context,
          ).textTheme.fs5.copyWith(color: tokens.textSecondary),
        ),
      );
    }
    final wordId = word.id;
    return DictationView(
      // Key 带流水号：换词时强制重建，清空上一题的输入与计时。
      key: ValueKey<int>(_dictationSerial),
      word: word,
      // 含义选择阶段要从整本词库挑干扰项，口音与分隔符来自用户设置。
      allWords: _words,
      accentLabel: _settings.accent.label,
      definitionSeparator: kDefinitionSeparator,
      isPlaying: _isPlaying,
      onPlayTap: _playDictationAudio,
      onCompleted: _onDictationCompleted,
      onRetry: _onDictationRetry,
      onNext: _onDictationNext,
      // 卡片左上角的历史圆点和上次默写时间。
      recentResults: wordId == null ? const <bool>[] : _stats.recentOf(wordId),
      lastReviewedAt: wordId == null ? null : _stats.reviewedAtOf(wordId),
    );
  }

  @override
  void dispose() {
    _timeTimer?.cancel();
    // 退出前把最后不足 10 秒的累计也落盘。
    unawaited(_storage.saveModuleTime(_moduleSeconds));
    _settings.removeListener(_handleSettingsChanged);
    _elapsedSeconds.dispose();
    super.dispose();
  }
}

///
/// 指定临时单词的搜索弹层：列出整本词库，输入拼写或释义过滤，点一行即选中。
class _TempWordPicker extends StatefulWidget {
  const _TempWordPicker({required this.words});

  final List<Word> words;

  @override
  State<_TempWordPicker> createState() => _TempWordPickerState();
}

class _TempWordPickerState extends State<_TempWordPicker> {
  /// 搜索框内容。
  final TextEditingController _controller = TextEditingController();

  /// 当前过滤词。
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ///
  /// 按拼写或任意中文释义过滤；两边都忽略大小写与首尾空格。
  List<Word> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.words;
    return widget.words.where((word) {
      if (word.spelling.toLowerCase().contains(q)) return true;
      return word.allMeanings.any(
        (meaning) => meaning.definition.toLowerCase().contains(q),
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final filtered = _filtered;
    return Padding(
      // 让弹层跟随键盘高度上移，搜索框始终可见。
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpace.p3),
              child: TextField(
                key: const Key('temp-word-search'),
                controller: _controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: '搜索拼写或释义',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.rounded),
                  ),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final word = filtered[index];
                  final meaning = word.allMeanings.isEmpty
                      ? ''
                      : word.allMeanings.first.definition;
                  return ListTile(
                    key: Key('temp-word-$index'),
                    title: Text(word.spelling),
                    subtitle: Text(
                      meaning,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tokens.textSecondary),
                    ),
                    onTap: () => Navigator.of(context).pop(word),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
