// flutter_test 提供测试与断言。
import 'package:flutter_test/flutter_test.dart';
// 引入两个抽屉的尺寸表与全局间距令牌。
import 'package:my_english/common/design/spaces.dart';
import 'package:my_english/pages/home/widgets/drawer_layout.dart';
import 'package:my_english/pages/practice/widgets/practice_library_drawer.dart';

///
/// 守住词库抽屉与设置抽屉之间的纵向对齐关系。
///
/// 这两件事都是「肉眼一比才发现不对」的排版问题，静态分析看不出来：
///
/// 1. **两个抽屉的分段线必须在同一条水平线上。** 设置抽屉里是 logo 下面
///    那条分割线，词库抽屉里是滚动区的上边框。用户左右滑开时会来回对比，
///    差几个像素就很明显。
/// 2. **单词行不能比分组头还厚。** 早先单词行是 40、分组头是 34，
///    列表看起来像两种不同规格的控件拼在一起。
///
void main() {
  group('两个抽屉的纵向节奏', () {
    test('滚动区上边框与设置抽屉分割线同高', () {
      // 设置抽屉：logo 上留白 + logo 本身 + 下留白 = 分割线位置。
      const dividerTop =
          AppSpace.p3 + HomeDrawerLayout.logoSize + AppSpace.p3;
      // 词库抽屉：搜索框上留白 + 输入框 + 下留白 = 滚动区上边框。
      const scrollTop = PracticeLibraryLayout.searchBlockHeight;
      expect(scrollTop, dividerTop);
    });

    test('logo 底到分割线、搜索框底到滚动区，两段距离相等', () {
      // 设置抽屉那一段：logo 底部之后到分割线。
      const logoToDivider = AppSpace.p3;
      // 词库抽屉那一段：搜索框底部之后到滚动区。
      const fieldToScroll = PracticeLibraryLayout.searchFieldBottomGap;
      expect(fieldToScroll, logoToDivider);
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
}
