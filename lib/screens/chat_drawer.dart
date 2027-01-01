import 'package:flutter/material.dart';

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

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      firstDate: DateTime(2025),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) setState(() => _range = picked);
  }

  Future<void> _delete(Conversation chat) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this chat?'),
        content: Text(
          chat.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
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
        tooltip: 'Pin or delete',
        onSelected: (choice) async {
          if (choice == 'delete') return _delete(chat);
          await store.pinChat(chat.id, !chat.pinned);
          if (mounted) setState(() {});
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'pin',
            child: Text(chat.pinned ? 'Unpin' : 'Pin'),
          ),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: FilledButton.icon(
                onPressed: () => _open(''),
                icon: const Icon(Icons.add),
                label: const Text('New chat'),
              ),
            ),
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
                            ? 'Date range'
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
          ],
        ),
      ),
    );
  }
}
