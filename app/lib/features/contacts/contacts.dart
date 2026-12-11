import 'dart:io';

import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/db.dart';
import '../../core/speech.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class Contact {
  final int? id;
  final String name;
  final String phone;
  final String? photoPath;
  final bool isEmergency;
  final int sort;

  const Contact({this.id, required this.name, required this.phone, this.photoPath, this.isEmergency = true, this.sort = 0});

  factory Contact.fromRow(Map<String, Object?> r) => Contact(
        id: r['id'] as int,
        name: r['name'] as String,
        phone: r['phone'] as String,
        photoPath: r['photo_path'] as String?,
        isEmergency: (r['is_emergency'] as int) == 1,
        sort: r['sort'] as int,
      );

  Map<String, Object?> toRow() => {
        'name': name,
        'phone': phone,
        'photo_path': photoPath,
        'is_emergency': isEmergency ? 1 : 0,
        'sort': sort,
      };
}

class ContactsRepo {
  static Future<List<Contact>> all() async {
    final db = await AppDb.get();
    return (await db.query('contacts', orderBy: 'sort, id')).map(Contact.fromRow).toList();
  }

  static Future<List<Contact>> emergency() async => (await all()).where((c) => c.isEmergency).toList();

  static Future<void> save(Contact c) async {
    final db = await AppDb.get();
    if (c.id == null) {
      final r = await db.rawQuery('SELECT COALESCE(MAX(sort), 0) + 1 AS n FROM contacts');
      await db.insert('contacts', {...c.toRow(), 'sort': r.first['n']});
    } else {
      await db.update('contacts', c.toRow(), where: 'id = ?', whereArgs: [c.id]);
    }
  }

  static Future<void> delete(int id) async {
    final db = await AppDb.get();
    await db.delete('contacts', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> moveUp(Contact c, List<Contact> list) async {
    final i = list.indexWhere((x) => x.id == c.id);
    if (i <= 0) return;
    final db = await AppDb.get();
    final reordered = [...list]..removeAt(i)..insert(i - 1, c);
    for (var k = 0; k < reordered.length; k++) {
      await db.update('contacts', {'sort': k}, where: 'id = ?', whereArgs: [reordered[k].id]);
    }
  }
}

/// Keeps only digits and a leading +. Accepts 10-digit Indian numbers.
String? cleanPhone(String input) {
  final s = input.replaceAll(RegExp(r'[^\d+]'), '');
  final digits = s.replaceAll('+', '');
  if (digits.length < 10 || digits.length > 13) return null;
  return s;
}

/// Calls directly (CALL_PHONE). If permission is missing, opens the dialer instead.
Future<void> callNumber(String number) async {
  final status = await Permission.phone.request();
  if (status.isGranted) {
    final ok = await FlutterPhoneDirectCaller.callNumber(number);
    if (ok == true) return;
  }
  await launchUrl(Uri(scheme: 'tel', path: number));
}

final contactsVersion = NotifierProvider<_CV, int>(_CV.new);

class _CV extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final contactsProvider = FutureProvider.autoDispose((ref) {
  ref.watch(contactsVersion);
  return ContactsRepo.all();
});

Widget contactAvatar(Contact c, double size) {
  final photo = c.photoPath != null && File(c.photoPath!).existsSync() ? FileImage(File(c.photoPath!)) : null;
  return CircleAvatar(
    radius: size / 2,
    backgroundColor: SaathiColors.warmLight,
    backgroundImage: photo,
    child: photo == null
        ? Text(c.name.isEmpty ? '?' : c.name.characters.first.toUpperCase(),
            style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w800, color: SaathiColors.warm))
        : null,
  );
}

/// Grid of big photo tiles: tap once to call.
class CallFamilyScreen extends ConsumerWidget {
  const CallFamilyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(contactsProvider);
    return SaathiPage(
      title: tr('call_family_title'),
      body: contacts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(child: Text(tr('something_wrong'))),
        data: (list) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (list.isEmpty) Padding(padding: const EdgeInsets.all(16), child: SpeakableText(tr('no_contacts'))),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 0.82,
              children: [
                for (final c in list)
                  Semantics(
                    button: true,
                    label: tr('calling', {'name': c.name}),
                    child: Material(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(28),
                      elevation: 2,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(28),
                        onTap: () async {
                          await Voice.say(tr('calling', {'name': c.name}));
                          await callNumber(c.phone);
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              contactAvatar(c, 110),
                              const SizedBox(height: 10),
                              Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 4),
                              const Icon(Icons.call_rounded, color: SaathiColors.good, size: 34),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => openPage(context, const ManageContactsScreen()),
              icon: const Icon(Icons.edit_rounded, size: 30),
              label: Text(tr('edit_contacts')),
            ),
          ],
        ),
      ),
    );
  }
}

class ManageContactsScreen extends ConsumerWidget {
  const ManageContactsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(contactsProvider);
    return SaathiPage(
      title: tr('emergency_contacts'),
      body: contacts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(child: Text(tr('something_wrong'))),
        data: (list) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              onPressed: () => openPage(context, const EditContactScreen()),
              icon: const Icon(Icons.person_add_rounded, size: 32),
              label: Text(tr('add_contact')),
            ),
            const SizedBox(height: 12),
            Text(tr('emergency_order'), style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            for (final c in list)
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(12),
                  leading: contactAvatar(c, 56),
                  title: Text(c.name),
                  subtitle: Text('${c.phone}${c.isEmergency ? '  •  SOS' : ''}'),
                  onTap: () => openPage(context, EditContactScreen(existing: c)),
                  trailing: list.first.id == c.id
                      ? null
                      : LabeledIconButton(
                          icon: Icons.arrow_upward_rounded,
                          label: tr('move_up'),
                          onTap: () async {
                            await ContactsRepo.moveUp(c, list);
                            ref.read(contactsVersion.notifier).bump();
                          },
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class EditContactScreen extends ConsumerStatefulWidget {
  final Contact? existing;
  const EditContactScreen({super.key, this.existing});
  @override
  ConsumerState<EditContactScreen> createState() => _EditContactScreenState();
}

class _EditContactScreenState extends ConsumerState<EditContactScreen> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _phone = TextEditingController(text: widget.existing?.phone ?? '');
  late bool _emergency = widget.existing?.isEmergency ?? true;
  late String? _photo = widget.existing?.photoPath;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source, maxWidth: 512, imageQuality: 80);
    if (file == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final dest = p.join(dir.path, 'contact_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await File(file.path).copy(dest);
    setState(() => _photo = dest);
  }

  Future<void> _save() async {
    final phone = cleanPhone(_phone.text);
    if (_name.text.trim().isEmpty || phone == null) {
      tellUser(context, tr('need_name_phone'));
      return;
    }
    await ContactsRepo.save(Contact(
      id: widget.existing?.id,
      name: _name.text.trim(),
      phone: phone,
      photoPath: _photo,
      isEmergency: _emergency,
      sort: widget.existing?.sort ?? 0,
    ));
    ref.read(contactsVersion.notifier).bump();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final draft = Contact(name: _name.text, phone: '', photoPath: _photo);
    return SaathiPage(
      title: widget.existing == null ? tr('add_contact') : widget.existing!.name,
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(child: contactAvatar(draft, 120)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _pickPhoto(ImageSource.camera), icon: const Icon(Icons.photo_camera_rounded), label: Text(tr('take_photo')))),
              const SizedBox(width: 12),
              Expanded(child: OutlinedButton.icon(onPressed: () => _pickPhoto(ImageSource.gallery), icon: const Icon(Icons.photo_rounded), label: Text(tr('add_photo')))),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            style: Theme.of(context).textTheme.bodyLarge,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: tr('contact_name')),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _phone,
            style: Theme.of(context).textTheme.bodyLarge,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: tr('contact_phone'), prefixIcon: const Icon(Icons.phone_rounded)),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            value: _emergency,
            onChanged: (v) => setState(() => _emergency = v),
            title: Text(tr('emergency_contact')),
            secondary: const Icon(Icons.sos_rounded, color: SaathiColors.sos, size: 36),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded, size: 32), label: Text(tr('save'))),
          if (widget.existing != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () async {
                if (!await confirmDialog(context, '${tr('delete')}: ${widget.existing!.name}?')) return;
                await ContactsRepo.delete(widget.existing!.id!);
                ref.read(contactsVersion.notifier).bump();
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.delete_rounded, color: SaathiColors.sos),
              label: Text(tr('delete'), style: const TextStyle(color: SaathiColors.sos)),
            ),
          ],
        ],
      ),
    );
  }
}
