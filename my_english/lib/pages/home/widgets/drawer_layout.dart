///
/// 抽屉与单词表单共用的布局尺寸表。
///
/// 3.0 之后 App 只剩练习页，原来那张「首页什么都有」的尺寸表里，绝大部分
/// 小表已经没有使用者（问候语、搜索框、单词行、词库面板、数据面板、折线图
/// 全部随旧界面一起删除）。这里只保留还在用的两张：
///
/// | 小表 | 管哪一片 |
/// |---|---|
/// | [HomeDrawerLayout] | 右侧设置抽屉（含各类设置控件） |
/// | [WordFormLayout] | 新增 / 编辑单词表单 |
///
/// 表里有一部分数值是直接写的字面量而不是引用总表台阶，这是刻意的：按总表
/// sizes.dart 表头定下的规矩，只有**两个以上地方必须保持一致**的方寸才收进总表。
/// 比如抽屉里好几处高度都是 40，但「顶部图标」「设置行控件」只是数字撞了，
/// 并不是同一个设计决定——真并成一档，以后想把某处调大，别处会莫名跟着变。
///
/// 不收进本表的是三类东西：
/// - **动画参数**：滑入的位移比例、旋转圈数，那是运动而不是造型；
/// - **图标自绘的路径坐标**：改一个数字整个图形就变形，拆开命名反而看不懂；
/// - **交互阈值**：左滑多远才算划开、点击命中半径多大，那是手感而不是样式。
///
library;

// 引入设计令牌总表：本表只负责给首页里的元素起业务名字，
// 具体数值凡是总表有台阶的一律引用台阶（相当于页面专属 CSS 继承基础 CSS）。
import '../../../common/design/design.dart';

///
/// 左侧抽屉：应用信息、新增单词、离线语音包、各类设置。
///
abstract final class HomeDrawerLayout {
  ///
  /// 抽屉展开后的宽度。
  static const double width = 252;

  ///
  /// 抽屉顶部应用图标的边长（正方形，源图 1024×1024 缩放而来）。
  static const double logoSize = 42;

  ///
  /// 抽屉里各段之间那条分隔线所占的高度。
  ///
  /// 注意这里是 Material `Divider` 的 `height`，指**整条分隔线控件占多高**，
  /// 不是线本身多粗。给成一根线的粗细（[AppStroke.thin]）就等于说
  /// 「除了那条线本身，上下不要留任何空隙」，段与段才能紧贴。
  static const double dividerHeight = AppStroke.thin;

  ///
  /// 「新增单词」主按钮的高度。
  static const double addWordButtonHeight = 38;

  ///
  /// 离线语音包下载进度条的粗细。
  ///
  /// 明确压到 4，否则 Material 会按自己的默认值把它画得更粗。
  static const double speechCacheBarHeight = 4;

  ///
  /// 设置项右侧控件的统一宽度。
  ///
  /// 口语发音、单词分隔、每日复习、词义连连时长这几行右边的控件都用这一个宽度，
  /// 竖着看过去右边缘才是一条直线。这一档在本页内是**必须一致**的，改它会同时
  /// 影响四行——这正是想要的效果。
  static const double controlWidth = 108;

  ///
  /// 分段选择器整条轨道的高度。
  ///
  /// 由内部结构决定：上下各一档常规内边距（[AppSpace.p2] = 8）加上中间
  /// [controlSegmentHeight] 高的段钮，一共 42。
  static const double controlTrackHeight =
      AppSpace.p2 * 2 + controlSegmentHeight;

  ///
  /// 分段选择器里单个段钮、以及加减按钮的高度。
  static const double controlSegmentHeight = 26;

  ///
  /// 加减控件中间那个数值的最小宽度。
  ///
  /// 用最小宽度：数值从 5 变成 100 时能自己变宽，两侧的加减按钮不会被挤动。
  static const double stepperValueMinWidth = 34;

  ///
  /// 普通设置行的行高。
  ///
  /// 指到总表 [AppSize.settingsRow]：随身听设置面板里的每一项是同一种行，
  /// 用户会先在抽屉里改一次再进随身听改一次，行高不同会显得是两套界面。
  static const double rowHeight = AppSize.settingsRow;
}

///
/// 新增 / 编辑单词表单：从底部升起的那张面板。
///
abstract final class WordFormLayout {
  ///
  /// 右上角关闭按钮的点击方块边长。
  ///
  /// 与首页右上角的菜单按钮同指总表 [AppSize.iconHitBox]：都是「40 的方块里放
  /// 一个 20 的图标」。
  static const double closeButtonSize = AppSize.iconHitBox;

  ///
  /// 「单词」输入框的高度。
  static const double spellingFieldHeight = 44;

  ///
  /// 一条含义内部各行之间的间距。
  ///
  /// 含义块比别处密集（词性、释义、已添加的标签挤在一起），所以用比页面通用
  /// 间距更小的一档，让「同一条含义」在视觉上抱成一团。
  static const double meaningContentGap = AppSpace.p2;

  ///
  /// 词性选择行的高度，也是词性标签横向滚动区的高度。
  ///
  /// 由 34 减去上下各 2 得来：词性标签本身是普通行高，但表单里行挨得紧，
  /// 上下各收 2 才不显拥挤。
  static const double posRowHeight = 30;

  ///
  /// 删除某条含义那个小图标按钮的边长。
  static const double deleteButtonSize = posRowHeight;

  ///
  /// 释义草稿输入行的高度。
  static const double meaningInputHeight = 36;

  ///
  /// 底部「保存 / 取消」按钮的高度。
  static const double submitButtonHeight = 40;

  ///
  /// 「添加含义」那圈虚线框的圆角。
  static const double dashedBorderRadius = AppRadius.roundedLg;

  ///
  /// 虚线框每一小段实线的长度。
  ///
  /// 贴 Tabler 档之前这里是 6、步长是 10；两档并档后双双落到 8，虚线就会连成
  /// 一条实线（画 8、走 8，空白为 0）。所以实线降到最小的一档，让「画一段、
  /// 空一段」重新成立。
  static const double dashLength = AppSpace.p1;

  ///
  /// 虚线框「一段实线 + 一段空白」的完整步长。
  ///
  /// 空白长度就是步长减去实线长度（8 − 4 = 4），实线与空白正好等长。按步长而不是
  /// 按空白记，是因为画的时候是「走一步、画一段」，步长才是循环里真正用到的那个数。
  static const double dashStride = AppSpace.p2;

  ///
  /// 虚线框整体向内缩进的距离。
  ///
  /// 取线宽的一半：画笔以路径为中心线左右各画半个线宽，不内缩的话外侧那半个
  /// 线宽会落在画布外被裁掉，虚线看着就比另外三边细。
  static const double dashedBorderInset = AppStroke.thin / 2;
}
