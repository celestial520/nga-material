import 'package:flutter/services.dart';

/// 用一对 UBB 标签包裹当前选区；无选区时插入占位内容并定位光标 / 选中占位文字。
TextEditingValue wrapSelectionWithTag(
  TextEditingValue value,
  String openTag,
  String closeTag, {
  String placeholder = '',
}) {
  final text = value.text;
  final sel = value.selection;
  final rawStart = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
  final rawEnd = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
  final start = rawStart <= rawEnd ? rawStart : rawEnd;
  final end = rawStart <= rawEnd ? rawEnd : rawStart;

  if (start != end) {
    final selected = text.substring(start, end);
    final inserted = '$openTag$selected$closeTag';
    final nextText = text.replaceRange(start, end, inserted);
    return TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(
        offset: start + inserted.length,
      ),
    );
  }

  final inserted = '$openTag$placeholder$closeTag';
  final nextText = text.replaceRange(start, end, inserted);
  if (placeholder.isEmpty) {
    return TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + openTag.length),
    );
  }
  return TextEditingValue(
    text: nextText,
    selection: TextSelection(
      baseOffset: start + openTag.length,
      extentOffset: start + openTag.length + placeholder.length,
    ),
  );
}

/// 在光标处（或替换当前选区）插入一段文本，并把光标放到插入内容末尾。
TextEditingValue insertSnippetAtCursor(TextEditingValue value, String snippet) {
  final text = value.text;
  final sel = value.selection;
  final rawStart = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
  final rawEnd = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
  final start = rawStart <= rawEnd ? rawStart : rawEnd;
  final end = rawStart <= rawEnd ? rawEnd : rawStart;
  final nextText = text.replaceRange(start, end, snippet);
  return TextEditingValue(
    text: nextText,
    selection: TextSelection.collapsed(offset: start + snippet.length),
  );
}

/// 构造 NGA 超链接 UBB；无显示文字时使用 [url]...[/url] 简写。
String buildLinkBbCode(String url, {String label = ''}) {
  final trimmedUrl = url.trim();
  final trimmedLabel = label.trim();
  if (trimmedUrl.isEmpty) return '';
  if (trimmedLabel.isEmpty) return '[url]$trimmedUrl[/url]';
  return '[url=$trimmedUrl]$trimmedLabel[/url]';
}

/// 构造折叠块开标签；标题为空时输出无标题折叠标签。
String buildCollapseOpenTag(String title) {
  final sanitized = title.replaceAll(']', '').trim();
  if (sanitized.isEmpty) return '[collapse]';
  return '[collapse=$sanitized]';
}
