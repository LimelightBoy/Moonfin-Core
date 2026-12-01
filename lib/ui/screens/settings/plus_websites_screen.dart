import '../../widgets/plus/plus_tv_field.dart';
import 'package:flutter/material.dart';

import '../../../data/services/plus_websites.dart';
import '../../widgets/plus/plus_phone_add_dialog.dart';
import '../plus/plus_web_screen.dart';

/// Settings > Lenny > Websites: sites shown as tiles on Home. Add them from a
/// phone, then rename, move or delete them here.
class PlusWebsitesScreen extends StatefulWidget {
  const PlusWebsitesScreen({super.key});

  @override
  State<PlusWebsitesScreen> createState() => _PlusWebsitesScreenState();
}

class _PlusWebsitesScreenState extends State<PlusWebsitesScreen> {
  List<PlusWebsite> _sites = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sites = await PlusWebsites.load();
    if (mounted) setState(() => _sites = sites);
  }

  Future<void> _save(List<PlusWebsite> sites) async {
    await PlusWebsites.save(sites);
    if (mounted) setState(() => _sites = sites);
  }

  Future<void> _addFromPhone() async {
    final added = await PlusPhoneAddDialog.show(context, 'website');
    if (added == null) return;
    await PlusWebsites.add(added['name'] ?? '', added['url'] ?? '');
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Added ${_sites.isEmpty ? 'the site' : _sites.last.name}.')),
    );
  }

  Future<void> _addHere() async {
    final name = TextEditingController();
    final url = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add a website'),
        content: SizedBox(
          width: 560,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlusTvField(
              controller: name,
              autofocus: true,
              label: 'Name (optional)',
            ),
            PlusTvField(
              controller: url,
              url: true,
              label: 'Link, starting https://',
            ),
          ],
        ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
        ],
      ),
    );
    final link = url.text.trim();
    final title = name.text;
    name.dispose();
    url.dispose();
    if (ok != true || link.isEmpty) return;
    await PlusWebsites.add(title, link);
    await _load();
  }

  Future<void> _manage(int i) async {
    final site = _sites[i];
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(site.name),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(context, 'open'), child: const Text('Open')),
          SimpleDialogOption(onPressed: () => Navigator.pop(context, 'rename'), child: const Text('Rename')),
          if (i > 0)
            SimpleDialogOption(onPressed: () => Navigator.pop(context, 'up'), child: const Text('Move left')),
          if (i < _sites.length - 1)
            SimpleDialogOption(onPressed: () => Navigator.pop(context, 'down'), child: const Text('Move right')),
          SimpleDialogOption(onPressed: () => Navigator.pop(context, 'delete'), child: const Text('Delete')),
        ],
      ),
    );
    if (!mounted || action == null) return;
    final list = [..._sites];
    switch (action) {
      case 'open':
        await PlusWebScreen.open(context, url: site.url, title: site.name);
      case 'rename':
        final c = TextEditingController(text: site.name);
        final newName = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Rename'),
            content: SizedBox(
              width: 480,
              child: PlusTvField(controller: c, autofocus: true, label: 'Name'),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('Save')),
            ],
          ),
        );
        c.dispose();
        if (newName == null || newName.isEmpty) return;
        list[i] = PlusWebsite(name: newName, url: site.url);
        await _save(list);
      case 'up':
        list.insert(i - 1, list.removeAt(i));
        await _save(list);
      case 'down':
        list.insert(i + 1, list.removeAt(i));
        await _save(list);
      case 'delete':
        final sure = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete ${site.name}?'),
            content: const Text('Its tile goes from Home. You can add it again any time.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
            ],
          ),
        );
        if (sure == true) {
          list.removeAt(i);
          await _save(list);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Websites')),
      body: Theme(
        data: plusFocusTheme(context),
        child: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Each site shows as a tile on Home and opens inside Lenny, with a '
              'pointer you move with the remote. Press OK on a site here to '
              'open, rename, move or delete it.',
            ),
          ),
          ListTile(
            autofocus: true,
            leading: const Icon(Icons.qr_code_2),
            title: const Text('Add a website from your phone'),
            onTap: _addFromPhone,
          ),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Type a website here'),
            onTap: _addHere,
          ),
          const Divider(),
          for (final (i, site) in _sites.indexed)
            ListTile(
              leading: const Icon(Icons.public),
              title: Text(site.name),
              subtitle: Text(site.url),
              onTap: () => _manage(i),
              onLongPress: () => _manage(i),
            ),
        ],
      ),
      ),
    );
  }
}
