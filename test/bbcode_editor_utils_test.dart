import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/core/bbcode_editor_utils.dart';

void main() {
  group('wrapSelectionWithTag - 选中文字', () {
    test('正确包裹选区且光标落在闭合标签末尾', () {
      final value = TextEditingValue(
        text: 'abcdef',
        selection: const TextSelection(baseOffset: 2, extentOffset: 4),
      );
      final result = wrapSelectionWithTag(value, '[b]', '[/b]');
      expect(result.text, 'ab[b]cd[/b]ef');
      expect(result.selection.isCollapsed, isTrue);
      expect(result.selection.start, 'ab[b]cd[/b]'.length);
    });

    test('反向选区（base > extent）也能正确规范化包裹', () {
      final value = TextEditingValue(
        text: 'abcdef',
        selection: const TextSelection(baseOffset: 4, extentOffset: 2),
      );
      final result = wrapSelectionWithTag(value, '[i]', '[/i]');
      expect(result.text, 'ab[i]cd[/i]ef');
      expect(result.selection.start, 'ab[i]cd[/i]'.length);
    });
  });

  group('wrapSelectionWithTag - 未选中文字', () {
    test('无占位符时插入标签且光标落在开闭标签正中间', () {
      final value = TextEditingValue(
        text: 'abc',
        selection: const TextSelection.collapsed(offset: 3),
      );
      final result = wrapSelectionWithTag(value, '[b]', '[/b]');
      expect(result.text, 'abc[b][/b]');
      expect(result.selection.isCollapsed, isTrue);
      expect(result.selection.start, 3 + '[b]'.length);
    });

    test('有占位符时正确选中占位文字', () {
      final value = TextEditingValue(
        text: 'abc',
        selection: const TextSelection.collapsed(offset: 0),
      );
      final result = wrapSelectionWithTag(
        value,
        '[url=https://a]',
        '[/url]',
        placeholder: '链接文字',
      );
      expect(result.text, '[url=https://a]链接文字[/url]abc');
      expect(result.selection.baseOffset, '[url=https://a]'.length);
      expect(
        result.selection.extentOffset,
        '[url=https://a]'.length + '链接文字'.length,
      );
      expect(result.selection.isCollapsed, isFalse);
    });
  });

  group('wrapSelectionWithTag / insertSnippetAtCursor - 无效选区', () {
    test('无效选区（collapsed -1）自动追加到末尾不越界', () {
      final value = TextEditingValue(
        text: 'xyz',
        selection: const TextSelection.collapsed(offset: -1),
      );
      final wrapped = wrapSelectionWithTag(value, '[code]', '[/code]');
      expect(wrapped.text, 'xyz[code][/code]');
      expect(wrapped.selection.start, 'xyz[code]'.length);

      final inserted = insertSnippetAtCursor(value, '[dice]d100[/dice]');
      expect(inserted.text, 'xyz[dice]d100[/dice]');
      expect(inserted.selection.start, 'xyz[dice]d100[/dice]'.length);
    });

    test('超出文本长度的选点被 clamp 到末尾', () {
      final value = TextEditingValue(
        text: 'hi',
        selection: const TextSelection.collapsed(offset: 999),
      );
      final result = insertSnippetAtCursor(value, '!');
      expect(result.text, 'hi!');
      expect(result.selection.start, 3);
    });
  });

  group('buildLinkBbCode', () {
    test('无 label 时使用简写形式并 trim URL', () {
      expect(buildLinkBbCode('  https://nga.cn  '), '[url]https://nga.cn[/url]');
    });

    test('有 label 时使用带参数形式并 trim 两端', () {
      expect(
        buildLinkBbCode(' https://nga.cn ', label: '  论坛  '),
        '[url=https://nga.cn]论坛[/url]',
      );
    });

    test('空白 URL 返回空串', () {
      expect(buildLinkBbCode('   '), '');
      expect(buildLinkBbCode('', label: 'x'), '');
    });
  });

  group('buildCollapseOpenTag', () {
    test('有标题时输出带参数开标签并 trim', () {
      expect(buildCollapseOpenTag('  剧透  '), '[collapse=剧透]');
    });

    test('空标题时输出无参数开标签', () {
      expect(buildCollapseOpenTag('   '), '[collapse]');
      expect(buildCollapseOpenTag(''), '[collapse]');
    });
  });
}
