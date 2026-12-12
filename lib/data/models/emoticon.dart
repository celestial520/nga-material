class Emoticon {
  const Emoticon({
    required this.content,
    required this.url,
    required this.height,
    required this.descent,
  });

  final String content;
  final String url;
  final double height;
  final double descent;
}

class EmoticonGroup {
  const EmoticonGroup(this.name, this.expressionList);

  final String name;
  final List<Emoticon> expressionList;
}
