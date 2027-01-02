import 'package:flutter/material.dart';

import '../chat_pdf.dart';
import '../models.dart';
import '../services.dart';
import '../theme.dart';
import 'pager.dart';

/// The side panel of past chats: new, search, date range, pin and delete.
class ChatDrawer extends StatefulWidget {
  const ChatDrawer({super.key, required this.store, required this.onChanged});

  final Store store;

  /// Called when the chat on screen must be shown again.
  final VoidCallback onChanged;

  @override
  State<ChatDrawer> createState() => _ChatDrawerState();
}

class _ChatDrawerState extends State<ChatDrawer> {
  static const _rowHeight = 68.0;

  String _search = '';
  DateTimeRange? _range;

  Store get store => widget.store;

  Future<void> _open(String id) async {
    final scaffold = Scaffold.of(context);
    await store.openChat(id);
    scaffold.closeDrawer();
    widget.onChanged();
  }

  /// Quick choices from the bottom of the screen, or one day from a calendar.
  Future<void> _pickRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime back(int days) =>
        DateTime(today.year, today.month, today.day - days);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Show chats from',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            for (final (icon, label) in const [
              (Icons.today_outlined, 'Today'),
              (Icons.history, 'Yesterday'),
              (Icons.date_range_outlined, 'Last 7 days'),
              (Icons.calendar_month_outlined, 'Last 30 days'),
              (Icons.edit_calendar_outlined, 'Pick a day'),
              (Icons.all_inclusive, 'All time'),
            ])
              ListTile(
                dense: true,
                leading: Icon(icon, color: AppColors.teal),
                title: Text(label),
                onTap: () => Navigator.pop(context, label),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    DateTimeRange? picked;
    if (choice == 'Pick a day') {
      final day = await showDatePicker(
        context: context,
        initialDate: _range?.start ?? today,
        firstDate: DateTime(2025),
        lastDate: today,
      );
      if (day == null) return;
      picked = DateTimeRange(start: day, end: day);
    } else if (choice != 'All time') {
      picked = switch (choice) {
        'Today' => DateTimeRange(start: today, end: today),
        'Yesterday' => DateTimeRange(start: back(1), end: back(1)),
        'Last 7 days' => DateTimeRange(start: back(6), end: today),
        _ => DateTimeRange(start: back(29), end: today),
      };
    }
    if (mounted) setState(() => _range = picked);
  }

  Future<void> _delete(Conversation chat) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this chat?'),
        content: Text(chat.title, maxLines: 3, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    final onScreen = store.chatId == chat.id;
    await store.deleteChat(chat.id);
    if (!mounted) return;
    setState(() {});
    if (onScreen) widget.onChanged();
  }

  Widget _tile(Conversation chat) => SizedBox(
    height: _rowHeight,
    child: ListTile(
      selected: chat.id == store.chatId,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      onTap: () => _open(chat.id),
      title: Text(chat.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Row(
        children: [
          if (chat.pinned)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: Icon(Icons.push_pin, size: 14, color: AppColors.teal),
            ),
          Expanded(
            child: Text(
              uploadedAt(chat.updatedAt),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
      trailing: PopupMenuButton<String>(
        tooltip: 'Pin, share or delete',
        onSelected: (choice) async {
          if (choice == 'delete') return _delete(chat);
          if (choice == 'share') return shareChat(context, chat.turns);
          await store.pinChat(chat.id, !chat.pinned);
          if (mounted) setState(() {});
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'pin',
            child: Text(chat.pinned ? 'Unpin' : 'Pin'),
          ),
          const PopupMenuItem(value: 'share', child: Text('Share as PDF')),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final range = _range;
    final chats = [
      for (final c in store.chats)
        if (c.matches(_search) &&
            (range == null || c.within(range.start, range.end)))
          c,
    ];
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(
                onChanged: (v) => setState(() => _search = v),
                decoration: const InputDecoration(
                  hintText: 'Search chats',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: _pickRange,
                      icon: const Icon(Icons.date_range_outlined),
                      label: Text(
                        range == null
                            ? 'Filter by date'
                            : range.start == range.end
                            ? shortDate(range.start)
                            : '${shortDate(range.start)} to '
                                  '${shortDate(range.end)}',
                      ),
                    ),
                  ),
                  if (range != null)
                    IconButton(
                      tooltip: 'Clear dates',
                      onPressed: () => setState(() => _range = null),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: chats.isEmpty
                  ? const Center(
                      child: Text(
                        'No chats found.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, box) => Pager(
                        // Starts at page one again when the list changes.
                        key: ValueKey((_search, _range, chats.length)),
                        itemCount: chats.length,
                        perPage:
                            ((box.maxHeight - Pager.barHeight) ~/ _rowHeight)
                                .clamp(1, 30),
                        pageBuilder: (context, start, end) => Column(
                          children: [
                            for (final c in chats.sublist(start, end)) _tile(c),
                          ],
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _open(''),
                  icon: const Icon(Icons.add),
                  label: const Text('New chat'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
