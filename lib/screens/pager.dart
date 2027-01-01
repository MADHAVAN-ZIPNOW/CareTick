import 'package:flutter/material.dart';

/// Pages that slide with a swipe or with the Previous and Next buttons, so
/// that nothing ever needs scrolling.
class Pager extends StatefulWidget {
  const Pager({
    super.key,
    required this.itemCount,
    required this.perPage,
    required this.pageBuilder,
    this.controller,
    this.initialPage = 0,
    this.lastButton,
  });

  /// Height of the buttons, to leave free when working out [perPage].
  static const barHeight = 72.0;

  final int itemCount;
  final int perPage;

  /// Builds the items from [start] up to, not including, [end].
  final Widget Function(BuildContext context, int start, int end) pageBuilder;
  final PageController? controller;

  /// Must match the controller's initial page.
  final int initialPage;

  /// Takes the place of Next on the last page.
  final Widget? lastButton;

  @override
  State<Pager> createState() => _PagerState();
}

class _PagerState extends State<Pager> {
  late final _controller = widget.controller ?? PageController();
  late int _page = widget.initialPage;

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _go(int page) => _controller.animateToPage(
    page,
    duration: const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    final pages = (widget.itemCount / widget.perPage).ceil();
    final page = _page.clamp(0, pages - 1);
    final last = page == pages - 1;
    final action = widget.lastButton;
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _controller,
            itemCount: pages,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => Align(
              alignment: Alignment.topCenter,
              child: widget.pageBuilder(
                context,
                i * widget.perPage,
                ((i + 1) * widget.perPage).clamp(0, widget.itemCount),
              ),
            ),
          ),
        ),
        if (pages > 1 || action != null)
          SizedBox(
            height: Pager.barHeight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: page > 0 ? () => _go(page - 1) : null,
                      child: const Text('Previous'),
                    ),
                  ),
                  if (action == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text('${page + 1} / $pages'),
                    )
                  else
                    const SizedBox(width: 12),
                  Expanded(
                    child: last && action != null
                        ? action
                        : action != null
                        ? FilledButton(
                            onPressed: () => _go(page + 1),
                            child: const Text('Next'),
                          )
                        : OutlinedButton(
                            onPressed: last ? null : () => _go(page + 1),
                            child: const Text('Next'),
                          ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
