import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';
import '../update.dart';
import 'chat.dart';
import 'pager.dart';
import 'profile.dart';
import 'review.dart';
import 'settings.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store});

  final Store store;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _page = 0;
  bool _busy = false;

  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    _lookForUpdate();
  }

  Future<void> _lookForUpdate() async {
    final update = await checkForUpdate();
    if (update != null && mounted) await showUpdatePopup(context, update);
  }

  Future<void> _capture(ImageSource source) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final photo = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2000,
        imageQuality: 85,
      );
      if (photo == null) return;
      setState(() => _busy = true);
      final path = await store.keepPhoto(photo.path);
      final entry = await SheetApi(store).scan(path);
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => ReviewScreen(store: store, entry: entry),
        ),
      );
    } on SheetException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not open the photo. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
        // Fades between Scan, History, Chat and the reading spinner.
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(
            key: ValueKey(_busy ? -1 : _page),
            child: _busy
                ? const _Reading()
                : _page == 0
                ? _scanPage()
                : _page == 1
                ? _HistoryPage(entries: store.history)
                : ChatPage(store: store),
          ),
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
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            label: 'Chat',
          ),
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
            'Hello, ${store.name}',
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
                onTap: () => _capture(ImageSource.camera),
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
                          'Take photo of the chart',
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
                          'Keep the whole page flat and in good light',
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
            onPressed: () => _capture(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose from gallery'),
          ),
        ],
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading();

  @override
  Widget build(BuildContext context) => const Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text(
          'Reading the chart…',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}

/// Saved entries, as many as fit, with Previous and Next instead of scrolling.
class _HistoryPage extends StatefulWidget {
  const _HistoryPage({required this.entries});

  final List<SheetEntry> entries;

  @override
  State<_HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<_HistoryPage> {
  static const _rowHeight = 80.0;

  Future<void> _share(SheetEntry e) async {
    final path = e.photoPath;
    if (path == null || !File(path).existsSync()) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        text: 'Room ${e.room}, ${shortDate(e.date)}',
      ),
    );
  }

  Widget _tile(SheetEntry e) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: _rowHeight,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: colors.primaryContainer,
          child: Text(
            e.room,
            style: TextStyle(fontSize: 13, color: colors.onPrimaryContainer),
          ),
        ),
        title: Text(
          'Room ${e.room} · ${shortDate(e.date)}'
          '${e.sample ? ' · practice' : ''}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${e.count(Mark.complete)} complete · '
          '${e.count(Mark.incomplete)} incomplete · '
          "${e.count(Mark.doctorSign)} doctor's sign",
        ),
        trailing: IconButton(
          tooltip: 'Share photo',
          icon: const Icon(Icons.share_outlined),
          onPressed: () => _share(e),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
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
