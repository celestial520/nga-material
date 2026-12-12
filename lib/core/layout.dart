import 'package:material_ui/material_ui.dart';

const double kCompactBreakpoint = 600.0;
const double kExpandedBreakpoint = 840.0;
const double kLargeBreakpoint = 1200.0;

enum WindowSizeClass {
  compact,
  medium,
  expanded,
  large;

  static WindowSizeClass fromWidth(double width) {
    if (width >= kLargeBreakpoint) return WindowSizeClass.large;
    if (width >= kExpandedBreakpoint) return WindowSizeClass.expanded;
    if (width >= kCompactBreakpoint) return WindowSizeClass.medium;
    return WindowSizeClass.compact;
  }

  static WindowSizeClass of(BuildContext context) =>
      fromWidth(MediaQuery.sizeOf(context).width);

  bool get isCompact => this == WindowSizeClass.compact;
  bool get isMediumOrLarger => index >= WindowSizeClass.medium.index;
  bool get isExpandedOrLarger => index >= WindowSizeClass.expanded.index;
}

typedef SelectedTopic = ({int tid, int? fid, String? subject, int? authorId});

/// Adaptive Master-Detail layout for Phone (single pane) and Tablet (split view).
class MasterDetailLayout extends StatelessWidget {
  const MasterDetailLayout({
    super.key,
    required this.masterBuilder,
    required this.detailBuilder,
    this.breakpoint = kExpandedBreakpoint,
  });

  final Widget Function(BuildContext context, bool isTwoPane) masterBuilder;
  final WidgetBuilder detailBuilder;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isTwoPane = constraints.maxWidth >= breakpoint;
        if (!isTwoPane) {
          return masterBuilder(context, false);
        }
        final masterWidth = (constraints.maxWidth * 0.40).clamp(340.0, 440.0);
        return Row(
          children: [
            SizedBox(
              width: masterWidth,
              child: masterBuilder(context, true),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            Expanded(child: detailBuilder(context)),
          ],
        );
      },
    );
  }
}

class MasterDetailEmptyPlaceholder extends StatelessWidget {
  const MasterDetailEmptyPlaceholder({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(icon, size: 36, color: scheme.primary),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 8),
                Text(
                  subtitle!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
