import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';
import 'crop.dart';
import 'pager.dart';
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
        // Decode only as large as it is shown, which keeps screens smooth.
        ? ResizeImage(FileImage(File(path)), width: (radius * 6).round())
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
  Store get store => widget.store;

  Future<void> _edit() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => EditProfileScreen(store: store)));
    setState(() {});
  }

  Widget _detail(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Icon(icon, size: 18, color: AppColors.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  );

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
                  if (store.jobTitle.isNotEmpty)
                    _detail(Icons.work_outline, store.jobTitle),
                  if (store.workplace.isNotEmpty)
                    _detail(Icons.local_hospital_outlined, store.workplace),
                  if (store.bio.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        store.bio,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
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
        final free = box.maxHeight - Pager.barHeight;
        final rows = (free ~/ (tile + 2)).clamp(0, 20);
        // On a very short screen, show one row of smaller pictures.
        final size = rows == 0 ? (free - 2).clamp(24.0, tile) : tile;
        return Pager(
          itemCount: photos.length,
          perPage: (rows == 0 ? 1 : rows) * 3,
          pageBuilder: (context, start, end) => SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 2,
              runSpacing: 2,
              children: [
                for (final e in photos.sublist(start, end))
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
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 90,
        );
        if (photo == null || !mounted) return;
        final cropped = await Navigator.of(context).push<Uint8List>(
          MaterialPageRoute(builder: (_) => CropScreen(path: photo.path)),
        );
        if (cropped == null) return;
        await store.setPhoto(await store.saveProfilePhoto(cropped));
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
    String label,
    TextEditingController controller, {
    required String hint,
    IconData? icon,
    int lines = 1,
    int? max,
    TextCapitalization capitals = TextCapitalization.words,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        TextField(
          key: Key(label),
          controller: controller,
          maxLines: lines,
          maxLength: max,
          textCapitalization: capitals,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: AppColors.muted),
            prefixIcon: icon == null ? null : Icon(icon),
            counterText: lines == 1 ? '' : null,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Edit profile')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            // Scrolls only when the keyboard or a small screen needs it.
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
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
                  _field(
                    'Name',
                    _name,
                    hint: 'Your full name',
                    icon: Icons.person_outline,
                  ),
                  _field(
                    'Username',
                    _username,
                    hint: 'For example priya.k',
                    icon: Icons.alternate_email,
                    max: 30,
                    capitals: TextCapitalization.none,
                  ),
                  _field(
                    'Job title',
                    _jobTitle,
                    hint: 'For example Ward assistant',
                    icon: Icons.work_outline,
                  ),
                  _field(
                    'Hospital name',
                    _workplace,
                    hint: 'Where you work',
                    icon: Icons.local_hospital_outlined,
                  ),
                  _field(
                    'Bio',
                    _bio,
                    hint: 'A few words about you',
                    lines: 3,
                    max: 150,
                    capitals: TextCapitalization.sentences,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
    ),
  );
}
