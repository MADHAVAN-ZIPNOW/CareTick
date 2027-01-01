import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models.dart';
import '../services.dart';
import 'photo.dart';

/// The profile picture, or the first letter of the name when there is none.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.store, this.radius = 18});

  final Store store;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final path = store.photoPath;
    final image = path.isNotEmpty && File(path).existsSync()
        ? FileImage(File(path))
        : null;
    final colors = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: radius,
      backgroundColor: colors.primaryContainer,
      backgroundImage: image,
      child: image != null
          ? null
          : Text(
              store.name.isEmpty ? '?' : store.name[0].toUpperCase(),
              style: TextStyle(
                fontSize: radius * 0.85,
                fontWeight: FontWeight.w700,
                color: colors.onPrimaryContainer,
              ),
            ),
    );
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.store});

  final Store store;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _page = 0;

  Store get store => widget.store;

  Future<void> _edit() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => EditProfileScreen(store: store)));
    setState(() {});
  }

  Widget _stat(int value, String label) => Expanded(
    child: Column(
      children: [
        Text(
          '$value',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final entries = store.history;
    final photos = [
      for (final e in entries)
        if (e.photoPath != null && File(e.photoPath!).existsSync()) e,
    ];
    final weekAgo = DateTime.now().subtract(const Duration(days: 7));
    final about = [
      store.jobTitle,
      store.workplace,
    ].where((s) => s.isNotEmpty).join(' · ');
    return Scaffold(
      appBar: AppBar(
        title: Text(
          store.username,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Avatar(store: store, radius: 42),
                  const SizedBox(width: 12),
                  _stat(entries.length, 'Sheets'),
                  _stat(
                    entries.where((e) => e.savedAt.isAfter(weekAgo)).length,
                    'This week',
                  ),
                  _stat(photos.length, 'Photos'),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    store.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (about.isNotEmpty)
                    Text(about, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (store.bio.isNotEmpty)
                    Text(
                      store.bio,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: _edit,
                      child: const Text('Edit profile'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            Expanded(child: _grid(photos)),
          ],
        ),
      ),
    );
  }

  /// Chart photos, three in a row, paged so that nothing scrolls.
  Widget _grid(List<SheetEntry> photos) {
    if (photos.isEmpty) {
      return const Center(child: Text('Saved chart photos appear here.'));
    }
    return LayoutBuilder(
      builder: (context, box) {
        final tile = (box.maxWidth - 4) / 3;
        final rows = ((box.maxHeight - 64) ~/ (tile + 2)).clamp(0, 20);
        // On a very short screen, show one row of smaller pictures.
        final size = rows == 0 ? (box.maxHeight - 66).clamp(24.0, tile) : tile;
        final perPage = (rows == 0 ? 1 : rows) * 3;
        final pages = (photos.length / perPage).ceil();
        final page = _page.clamp(0, pages - 1);
        return Column(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: Wrap(
                spacing: 2,
                runSpacing: 2,
                children: [
                  for (final e in photos.skip(page * perPage).take(perPage))
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PhotoScreen(
                            path: e.photoPath!,
                            title: 'Room ${e.room} · ${shortDate(e.date)}',
                          ),
                        ),
                      ),
                      child: Image.file(
                        File(e.photoPath!),
                        width: size,
                        height: size,
                        fit: BoxFit.cover,
                        cacheWidth: 400,
                      ),
                    ),
                ],
              ),
            ),
            const Spacer(),
            if (pages > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: page > 0
                            ? () => setState(() => _page = page - 1)
                            : null,
                        child: const Text('Previous'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text('${page + 1} / $pages'),
                    ),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: page < pages - 1
                            ? () => setState(() => _page = page + 1)
                            : null,
                        child: const Text('Next'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.store});

  final Store store;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final _name = TextEditingController(text: widget.store.name);
  late final _username = TextEditingController(text: widget.store.username);
  late final _jobTitle = TextEditingController(text: widget.store.jobTitle);
  late final _workplace = TextEditingController(text: widget.store.workplace);
  late final _bio = TextEditingController(text: widget.store.bio);

  Store get store => widget.store;

  @override
  void dispose() {
    for (final c in [_name, _username, _jobTitle, _workplace, _bio]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _changePhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(context, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            if (store.photoPath.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remove photo'),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    try {
      if (choice == 'remove') {
        await store.setPhoto('');
      } else {
        final photo = await ImagePicker().pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 800,
          imageQuality: 85,
        );
        if (photo == null) return;
        await store.setPhoto(
          await store.keepPhoto(photo.path, prefix: 'profile'),
        );
      }
      if (mounted) setState(() {});
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not use that photo. Please try again.'),
        ),
      );
    }
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Enter your name.')));
      return;
    }
    await store.saveProfile(
      name: _name.text,
      username: _username.text,
      jobTitle: _jobTitle.text,
      workplace: _workplace.text,
      bio: _bio.text,
    );
    navigator.pop();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int lines = 1,
    int? max,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      maxLines: lines,
      maxLength: max,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Edit profile'),
      actions: [TextButton(onPressed: _save, child: const Text('Save'))],
    ),
    body: SafeArea(
      // Scrolls only when the keyboard or a small screen needs it.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          children: [
            GestureDetector(
              onTap: _changePhoto,
              child: Avatar(store: store, radius: 44),
            ),
            TextButton(
              onPressed: _changePhoto,
              child: const Text('Change photo'),
            ),
            _field(_name, 'Name'),
            _field(_username, 'Username', max: 30),
            _field(_jobTitle, 'Job'),
            _field(_workplace, 'Hospital'),
            _field(_bio, 'Bio', lines: 3, max: 150),
          ],
        ),
      ),
    ),
  );
}
