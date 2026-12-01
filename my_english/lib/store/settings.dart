// material.dart 提供 ChangeNotifier 和 ThemeMode，管理全局设置通知与主题模式。
import 'package:flutter/material.dart';
// services.dart 提供 MethodChannel，让 Dart 读写原生 settings 表。
import 'package:flutter/services.dart';

///
/// 单词发音口音；枚举比到处传递字符串更不容易写错。
///
enum PronunciationAccent {
  ///
  /// 美式发音，也是第一次安装时的默认值。
  american,

  ///
  /// 英式发音。
  british,
}

///
/// 为口音枚举补充存储值和界面文字。
///
extension PronunciationAccentDetails on PronunciationAccent {
  ///
  /// settings 表中保存的稳定字符串。
  String get storageValue => switch (this) {
    PronunciationAccent.american => 'american',
    PronunciationAccent.british => 'british',
  };

  ///
  /// 设置面板显示的简短名称。
  String get label => switch (this) {
    PronunciationAccent.american => '美式',
    PronunciationAccent.british => '英式',
  };
}

///
/// 用户选择的主题；当前只开放 Light 与 Dark。
///
enum AppThemePreference {
  ///
  /// 浅色主题，也是第一次安装时的默认值。
  light,

  ///
  /// 深色主题。
  dark,
}

///
/// 为主题枚举补充持久化值、界面文字和 Flutter ThemeMode。
///
extension AppThemePreferenceDetails on AppThemePreference {
  ///
  /// settings 表中使用的稳定字符串。
  String get storageValue => switch (this) {
    AppThemePreference.light => 'light',
    AppThemePreference.dark => 'dark',
  };

  ///
  /// 设置面板显示的名称。
  String get label => switch (this) {
    AppThemePreference.light => 'Light',
    AppThemePreference.dark => 'Dark',
  };

  ///
  /// MaterialApp 真正需要的主题模式。
  ThemeMode get themeMode => switch (this) {
    AppThemePreference.light => ThemeMode.light,
    AppThemePreference.dark => ThemeMode.dark,
  };
}

///
/// 全站统一的文字放大上下限。
///
/// App 内不再提供「标准 / 大 / 特大」档位——3.0 之后界面只剩练习页，字号
/// 一律跟随手机系统的「字体大小」。但系统可以调到很大，而顶栏、候选卡这类
/// 写死高度的地方经不起无限放大，所以在 App 最外层统一封顶。
///
/// 上限 1.3 是做过耐压测试的那一档：超过它之后顶栏与候选按钮会开始裁字。
/// 下限取 1.0：字号表里最小的一档只有 12 像素，再往下缩就没法读了。
///
abstract final class AppTextScale {
  ///
  /// 放大倍数下限：不跟着系统往小缩。
  static const double min = 1.0;

  ///
  /// 放大倍数上限：系统调到两倍时，App 里最多只放大到这一档。
  static const double max = 1.3;
}

///
/// 全局设置 Store：内存状态 + settings 表持久化。
///
/// settings 表就是一个可持久化的 Redis：一行一个 key，value 永远是文本，
/// 由 type 列声明它真正是什么类型。所以这里读写时要显式给出类型，
/// 让原生能在写入时就把「int 的 key 塞进了一段文本」这类错误拦下来。
///
class SettingsStore extends ChangeNotifier {
  ///
  /// 私有构造器确保生产环境必须先通过 [load] 读取持久化值。
  ///
  /// 参数用位置形式：命名参数不能以下划线开头，而这两个字段必须是私有的。
  SettingsStore._(this._channel, this._values);

  ///
  /// 原生通道名必须与 MainActivity 注册值保持一致。
  static const MethodChannel _defaultChannel = MethodChannel(
    'my_english/settings',
  );

  ///
  /// null 表示测试使用纯内存模式，不访问 Android。
  final MethodChannel? _channel;

  ///
  /// 当前全部设置值；只允许通过下面的 setter 修改。
  _Values _values;

  // ---- settings 表里的键名；改这里等于改数据库，务必谨慎 ----------------

  /// 发音口音。
  static const String keyAccent = 'accent';

  /// 界面主题。
  static const String keyTheme = 'theme';

  /// 连对变易：连续答对多少轮后单词难度 -1（默认 5）。
  static const String keyStreakToEasier = 'streakToEasier';

  ///
  /// App 启动时调用：先读取 settings 表，再创建可供页面监听的 Store。
  static Future<SettingsStore> load({
    MethodChannel channel = _defaultChannel,
  }) async {
    try {
      // 原生返回 { key: {value, type} }；一次读全部，启动只查一次库。
      final rows = await channel.invokeMapMethod<String, Object?>(
        'getSettings',
      );
      return SettingsStore._(
        channel,
        _Values.fromRows(rows ?? const <String, Object?>{}),
      );
    } on MissingPluginException catch (error, stackTrace) {
      // Hot Restart 只更新 Dart；旧 APK 没有重新编译 Kotlin 时会暂时找不到新通道。
      debugPrint('原生设置通道尚未注册，将临时使用内存默认值：' + error.toString());
      // 输出堆栈，便于确认是否需要停止 App 后完整重新构建。
      debugPrintStack(stackTrace: stackTrace);
      // channel=null 让本次旧原生壳中的后续修改只更新内存，不再重复抛异常。
      return SettingsStore._(null, const _Values());
    } on PlatformException catch (error, stackTrace) {
      // 设置读取失败不应让 App 白屏；控制台保留原因并使用明确默认值启动。
      debugPrint('本地设置读取失败，将使用默认值：' + error.toString());
      debugPrintStack(stackTrace: stackTrace);
      // 仍保留 channel，让用户后续修改设置时可以再次尝试持久化。
      return SettingsStore._(channel, const _Values());
    }
  }

  ///
  /// Widget 测试使用的纯内存 Store，不要求初始化 Android 插件。
  factory SettingsStore.inMemory({
    PronunciationAccent accent = PronunciationAccent.american,
    AppThemePreference theme = AppThemePreference.light,
    int streakToEasier = 5,
  }) {
    // channel=null 时 setter 只更新内存并通知页面。
    return SettingsStore._(
      null,
      _Values(
        accent: accent,
        theme: theme,
        // 负数钳制为 0（下限 1 由 setter 保证，这里仅兜底）。
        streakToEasier: streakToEasier < 0 ? 0 : streakToEasier,
      ),
    );
  }

  // ---- 只读访问 ---------------------------------------------------------

  /// 当前发音口音。
  PronunciationAccent get accent => _values.accent;

  /// 当前主题偏好。
  AppThemePreference get theme => _values.theme;

  /// MaterialApp 直接读取的主题模式。
  ThemeMode get themeMode => _values.theme.themeMode;

  /// 连对变易阈值：连续答对多少轮后单词难度 -1（默认 5）。
  int get streakToEasier => _values.streakToEasier;

  // ---- 修改 -------------------------------------------------------------

  ///
  /// 修改并持久化发音口音。
  Future<void> setAccent(PronunciationAccent value) async {
    // 重复选择当前值时不做磁盘写入，也不触发无意义重建。
    if (_values.accent == value) return;
    await _write(keyAccent, value.storageValue, 'string');
    _values = _values.copyWith(accent: value);
    notifyListeners();
  }

  ///
  /// 修改并持久化主题；通知后 MaterialApp 会立即切换 light/dark。
  Future<void> setTheme(AppThemePreference value) async {
    if (_values.theme == value) return;
    await _write(keyTheme, value.storageValue, 'string');
    _values = _values.copyWith(theme: value);
    notifyListeners();
  }

  ///
  /// 修改并持久化连对变易阈值；至少 1 次。
  ///
  /// 达到阈值后，每次继续答对都建议难度减一；建议由练习页根据已落实的
  /// 历史成绩生成，这里只保存偏好。
  Future<void> setStreakToEasier(int value) async {
    final normalized = value < 1 ? 1 : value;
    if (_values.streakToEasier == normalized) return;
    await _write(keyStreakToEasier, normalized.toString(), 'int');
    _values = _values.copyWith(streakToEasier: normalized);
    notifyListeners();
  }

  ///
  /// 清空全部设置，恢复到首次安装的默认值。
  ///
  /// 原生只重置偏好，保留答题会话的内容副本。
  Future<void> clearAll() async {
    await _channel?.invokeMethod<void>('clearSettings');
    _values = const _Values();
    // 通知设置面板、首页副标题与 MaterialApp 同步刷新（主题会切回 Light）。
    notifyListeners();
  }

  ///
  /// 从数据库重新读取全部设置并覆盖内存值。
  ///
  /// 供「导入完整备份」后调用：备份里携带设置时，界面需要跟随导入后的
  /// 内容同步，而不是继续显示导入前的旧值。
  Future<void> reload() async {
    // 内存模式（测试或旧原生壳）没有通道可读，保持现状即可。
    if (_channel == null) return;
    final rows = await _channel.invokeMapMethod<String, Object?>('getSettings');
    // 调用方必须知道刷新失败，不能在仍显示旧偏好时报告“设置已全部恢复”。
    _values = _Values.fromRows(rows ?? const <String, Object?>{});
    notifyListeners();
  }

  ///
  /// 写入一个设置项；先等原生确认落盘，再更新内存值。
  ///
  /// 这个顺序保证界面显示的永远是磁盘上真实存在的值。
  Future<void> _write(String key, String value, String type) =>
      _channel?.invokeMethod<void>('setSetting', <String, Object?>{
        'key': key,
        'value': value,
        'type': type,
      }) ??
      Future<void>.value();
}

///
/// 全部设置值的不可变快照。
///
/// 单独抽一个类，是为了让「读一批 → 整体替换」比逐个字段赋值更不容易漏。
class _Values {
  ///
  /// 创建一份设置快照；每个字段的默认值就是首次安装时的值。
  const _Values({
    this.accent = PronunciationAccent.american,
    this.theme = AppThemePreference.light,
    this.streakToEasier = 5,
  });

  final PronunciationAccent accent;
  final AppThemePreference theme;
  // 连对变易阈值：连续答对多少轮后单词难度 -1（首次安装默认 5）。
  final int streakToEasier;

  ///
  /// 从原生返回的 { key: {value, type} } 组装快照。
  ///
  /// 任何一项缺失或格式不对都安全回退到默认值——设置读坏了最多是界面样式
  /// 变回默认，绝不能让 App 起不来。
  factory _Values.fromRows(Map<String, Object?> rows) {
    String? text(String key) {
      final row = rows[key];
      if (row is! Map) return null;
      return row['value']?.toString();
    }

    int number(String key, int fallback) {
      final parsed = int.tryParse(text(key) ?? '');
      // 负数和非数字都视为损坏数据，回退到产品默认值。
      return parsed != null && parsed >= 0 ? parsed : fallback;
    }

    return _Values(
      // 只有明确保存 british 才使用英式，其余值都采用默认美式。
      accent: text(SettingsStore.keyAccent) == 'british'
          ? PronunciationAccent.british
          : PronunciationAccent.american,
      // 只有明确保存 dark 才启用深色，其余值都采用默认 Light。
      theme: text(SettingsStore.keyTheme) == 'dark'
          ? AppThemePreference.dark
          : AppThemePreference.light,
      streakToEasier: number(
        SettingsStore.keyStreakToEasier,
        5,
      ).clamp(1, 1 << 31),
    );
  }

  ///
  /// 复制并替换部分字段；没传的字段保持原值。
  _Values copyWith({
    PronunciationAccent? accent,
    AppThemePreference? theme,
    int? streakToEasier,
  }) => _Values(
    accent: accent ?? this.accent,
    theme: theme ?? this.theme,
    streakToEasier: streakToEasier ?? this.streakToEasier,
  );
}
