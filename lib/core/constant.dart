import 'dart:ui';

const String kLoginUrlPath = 'nuke.php?__lib=login&__act=account&login';

const int kTopicMaskFontColorDefault = 0;
const int kTopicMaskFontColorRed = 1;
const int kTopicMaskFontColorBlue = 2;
const int kTopicMaskFontColorGreen = 4;
const int kTopicMaskFontColorOrange = 8;
const int kTopicMaskFontColorSilver = 16;

const int kTopicMaskFontStyleBold = 32;
const int kTopicMaskFontStyleItalic = 64;
const int kTopicMaskFontStyleUnderline = 128;

const int kTopicMaskTypeLock = 1024;
const int kTopicMaskTypeAttachment = 8192;
const int kTopicMaskTypeAssemble = 32768;

const Map<String, Color> kTextColorMap = {
  'skyblue': Color(0xFF87CEEB),
  'royalblue': Color(0xFF4169E1),
  'blue': Color(0xFF0000FF),
  'darkblue': Color(0xFF00008B),
  'orange': Color(0xFFFFA500),
  'orangered': Color(0xFFFF4500),
  'crimson': Color(0xFFDC143C),
  'red': Color(0xFFFF0000),
  'firebrick': Color(0xFFB22222),
  'darkred': Color(0xFF8B0000),
  'green': Color(0xFF008000),
  'limegreen': Color(0xFF32CD32),
  'seagreen': Color(0xFF2E8B57),
  'teal': Color(0xFF008080),
  'deeppink': Color(0xFFFF1493),
  'tomato': Color(0xFFFF6347),
  'coral': Color(0xFFFF7F50),
  'purple': Color(0xFF800080),
  'indigo': Color(0xFF4B0082),
  'burlywood': Color(0xFFDEB887),
  'sandybrown': Color(0xFFF4A460),
  'chocolate': Color(0xFFD2691E),
  'sienna': Color(0xFFA0522D),
  'silver': Color(0xFFC0C0C0),
};
