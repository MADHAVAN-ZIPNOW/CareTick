import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../background.dart';
import '../jobs.dart';
import '../models.dart';
import '../chat_pdf.dart';
import '../services.dart';
import '../share.dart';
import '../theme.dart';
import '../update.dart';
import 'capture.dart';
import 'chat.dart';
import 'chat_drawer.dart';
import 'forms.dart';
import 'pager.dart';
import 'profile.dart';
import 'settings.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store});

  final Store store;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _page = 0;

  /// Goes up when another chat is picked, so the chat screen starts afresh.
  int _chat = 0;

  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FlutterForegroundTask.addTaskDataCallback(_onSending);
    _resume();
    _lookForUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FlutterForegroundTask.removeTaskDataCallback(_onSending);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _resume();
  }

  /// What the background sending is doing. Empty when nothing is waiting.
  String _sending = '';

  Future<void> _onSending(Object text) async {
    await store.reload();
    if (mounted) setState(() => _sending = '$text');
    await _tell();
  }

  /// Says once that a patient was already in the sheet.
  Future<void> _tell() async {
    final notice = store.notice;
    if (notice.isEmpty || !mounted) return;
    await store.setNotice('');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Already in the sheet'),
        content: Text(notice),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Carries on with anything left from last time.
  Future<void> _resume() async {
    // Corrections not sent yet are tried again; they stay if this fails too.
    unawaited(sendEdits(store, SheetApi(store)).catchError((Object _) {}));
    var waiting = false;
    try {
      await store.reload();
      waiting = Job.pending(await jobsFolder()).isNotEmpty;
      if (waiting) {
        await startSending();
      } else {
        _sending = '';
        unawaited(cleanPhotos());
      }
    } catch (_) {
      if (waiting) _sending = 'Not sent yet. Tap Retry.';
    }
    if (mounted) setState(() {});
    await _tell();
  }

  Future<void> _lookForUpdate() async {
    final update = await checkForUpdate();
    if (update != null && mounted) await showUpdatePopup(context, update);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _resume();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: _page == 1
          ? ChatDrawer(store: store, onChanged: () => setState(() => _chat++))
          : null,
      drawerEnableOpenDragGesture: false,
      appBar: AppBar(
        title: const Row(
          children: [
            Logo(size: 30),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'CareTick',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          if (_page == 1)
            IconButton(
              tooltip: 'Share this chat as PDF',
              onPressed: () => shareChat(context, store.chat),
              icon: const Icon(Icons.ios_share),
            ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => _open(SettingsScreen(store: store)),
            icon: const Icon(Icons.settings_outlined),
          ),
          IconButton(
            tooltip: 'Profile',
            onPressed: () => _open(ProfileScreen(store: store)),
            icon: Avatar(store: store, radius: 16),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_sending.isNotEmpty)
              Material(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.cloud_upload_outlined),
                  title: Text(
                    _sending,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _sending.startsWith('Not sent')
                      ? TextButton(
                          onPressed: _resume,
                          child: const Text('Retry'),
                        )
                      : null,
                ),
              ),
            // Fades between Scan, Chat and History.
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(
                  key: ValueKey((_page, _chat)),
                  child: _page == 0
                      ? _scanPage()
                      : _page == 1
                      ? ChatPage(store: store)
                      : _HistoryPage(entries: store.history, store: store),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _page,
        onDestinationSelected: (i) => setState(() => _page = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.document_scanner_outlined),
            label: 'Scan',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            label: 'Chat',
          ),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }

  Widget _scanPage() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            greeting(store.name),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            store.connected
                ? 'Your sheet is connected.'
                : 'Practice mode: no sheet connected yet.',
            style: TextStyle(
              color: store.connected ? AppColors.green : AppColors.amber,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Material(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(24),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => _open(CaptureScreen(store: store)),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const CircleAvatar(
                          radius: 44,
                          backgroundColor: AppColors.teal,
                          child: Icon(
                            Icons.photo_camera,
                            size: 40,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Photograph the patient file',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'All the forms, one page after another',
                          style: TextStyle(color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () =>
                _open(CaptureScreen(store: store, fromGallery: true)),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose from gallery'),
          ),
        ],
      ),
    );
  }
}

/// Saved entries, as many as fit, with Previous and Next instead of scrolling.
class _HistoryPage extends StatefulWidget {
  const _HistoryPage({required this.entries, required this.store});

  final Store store;

  final List<SheetEntry> entries;

  @override
  State<_HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<_HistoryPage> {
  static const _rowHeight = 108.0;

  /// The room number, or the patient's initials when there is no room.
  String _badge(SheetEntry e) {
    if (RegExp(r'^[0-9A-Za-z-]{1,4}$').hasMatch(e.room)) return e.room;
    final words = [
      for (final w in e.patient.split(RegExp(r'[\s.]+')))
        if (w.isNotEmpty &&
            !const ['mr', 'mrs', 'ms', 'baby'].contains(w.toLowerCase()))
          w,
    ];
    if (words.isEmpty) return '?';
    return words.take(2).map((w) => w.characters.first.toUpperCase()).join();
  }

  Widget _count(IconData icon, Color color, int value) => Padding(
    padding: const EdgeInsets.only(right: 14),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 3),
        Text(
          '$value',
          style: TextStyle(color: color, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );

  Future<void> _delete(SheetEntry e) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete from history?'),
        content: Text(
          '${e.patient.isEmpty ? 'Room ${e.room}' : e.patient}\n\n'
          'Its photos are deleted from this phone. '
          'The sheet is not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.red)),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await widget.store.deleteHistory(e);
    unawaited(cleanPhotos());
    if (mounted) setState(() {});
  }

  Widget _tile(SheetEntry e) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: _rowHeight,
      child: Card(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child: InkWell(
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => FormsScreen(entry: e, store: widget.store),
              ),
            );
            if (mounted) setState(() {});
          },
          child: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: colors.primaryContainer,
                  child: Text(
                    _badge(e),
                    maxLines: 1,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  // Shrinks on a phone set to very large text.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${e.patient.isEmpty ? 'Name not read' : e.patient}'
                          '${e.sample ? ' · practice' : ''}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          uploadedAt(e.savedAt),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            _count(
                              Icons.check_circle,
                              AppColors.green,
                              e.count(Mark.complete),
                            ),
                            _count(
                              Icons.cancel,
                              AppColors.red,
                              e.count(Mark.incomplete),
                            ),
                            _count(
                              Icons.draw,
                              AppColors.blue,
                              e.count(Mark.doctorSign),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Share or delete',
                  onSelected: (choice) =>
                      choice == 'delete' ? _delete(e) : shareEntry(context, e),
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'share', child: Text('Share as ZIP')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Read afresh, as an entry may have been changed or deleted.
    final entries = widget.store.history;
    if (entries.isEmpty) {
      return const Center(
        child: Text(
          'No sheets saved yet.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => Pager(
        itemCount: entries.length,
        perPage: ((box.maxHeight - Pager.barHeight) ~/ _rowHeight).clamp(1, 20),
        pageBuilder: (context, start, end) => Column(
          children: [for (final e in entries.sublist(start, end)) _tile(e)],
        ),
      ),
    );
  }
}
