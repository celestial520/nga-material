import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories/emoticon_repository.dart';

class EmoticonPickerSheet extends StatelessWidget {
  const EmoticonPickerSheet({super.key, required this.onSelected});

  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final groups = EmoticonRepository.groups;
    return DefaultTabController(
      length: groups.length,
      child: SizedBox(
        height: 300,
        child: Column(
          children: [
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [for (final g in groups) Tab(text: g.name)],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  for (final g in groups)
                    GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 64,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                          ),
                      itemCount: g.expressionList.length,
                      itemBuilder: (context, index) {
                        final emo = g.expressionList[index];
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onSelected(emo.content),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: CachedNetworkImage(
                              imageUrl: emo.url,
                              fit: BoxFit.contain,
                              errorWidget: (_, _, _) => Center(
                                child: Text(
                                  emo.content,
                                  style: const TextStyle(fontSize: 10),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
