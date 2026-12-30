// From jejezz/application-release-templates common/ (conventions/title-bar.md)
// 제목 표시줄 색 계산.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aw_flasher/theme.dart';
import 'package:aw_flasher/window/title_bar_style.dart';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
}

void main() {
  for (final theme in [AppTheme.light(), AppTheme.dark()]) {
    test('${theme.brightness.name}: 앱 바와 같은 색이고 글자가 잘 보인다', () {
      final colors = titleBarColorsFor(titleBarTheme(theme));
      expect(colors.caption, theme.scaffoldBackgroundColor); // 공용 테마의 앱 바는 투명하다
      expect(_contrast(colors.caption, colors.activeText), greaterThanOrEqualTo(4.5));
      expect(_contrast(colors.caption, colors.inactiveText), greaterThanOrEqualTo(4.5));
    });

    test('${theme.brightness.name}: 테두리는 불투명하고 면과 구분된다', () {
      final colors = titleBarColorsFor(titleBarTheme(theme));
      expect(colors.border.a, 1);
      expect(colors.border, isNot(isSameColorAs(colors.caption)));
    });
  }

  test('앱 바에 배경색을 따로 주면 그 색을 쓴다', () {
    expect(titleBarColorsFor(ThemeData(), background: Colors.teal).caption, isSameColorAs(Colors.teal));
  });

  test('테두리는 구분선 색을 면 위에 섞은 색이다', () {
    int border(Color stroke, Color surface) =>
        titleBarColorsFor(ThemeData(), background: surface, stroke: stroke).border.toARGB32();
    expect(border(const Color(0x33FFFFFF), const Color(0xFF151D27)), 0xFF444A52); // 다크
    expect(border(const Color(0x24000000), const Color(0xFFFFFFFF)), 0xFFDBDBDB); // 라이트
  });
}
