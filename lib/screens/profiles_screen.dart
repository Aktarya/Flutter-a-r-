import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/app_models.dart';
import '../services/github_protocol_service.dart';

class ProfilesScreen extends StatefulWidget {
  final List<RepoProfile> profiles;
  final ValueChanged<List<RepoProfile>> onChanged;
  final GitHubProtocolService githubService;

  const ProfilesScreen({
    super.key,
    required this.profiles,
    required this.onChanged,
    required this.githubService,
  });

  @override
  State<ProfilesScreen> createState() => _ProfilesScreenState();
}

class _ProfilesScreenState extends State<ProfilesScreen> {
  late List<RepoProfile> _items;

  @override
  void initState() {
    super.initState();
    _items = List<RepoProfile>.from(widget.profiles);
  }

  Future<void> _openEditor([RepoProfile? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final ownerCtrl = TextEditingController(text: existing?.owner ?? '');
    final repoCtrl = TextEditingController(text: existing?.repo ?? '');
    final branchCtrl = TextEditingController(text: existing?.branch ?? 'main');
    final tokenCtrl = TextEditingController(text: existing?.token ?? '');
    bool obscure = true;
    bool testing = false;
    String? testMsg;

    final result = await showDialog<RepoProfile>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Yeni Depo Profili' : 'Profili Duzenle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Profil Adi',
                    hintText: 'Orn: Ana Flutter Deposu',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ownerCtrl,
                  decoration: const InputDecoration(
                    labelText: 'GitHub Kullanici Adi (Owner)',
                    hintText: 'Orn: Aktarya',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: repoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Repo Adi',
                    hintText: 'Orn: Flutter-a-r-',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: branchCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Dal (Branch)',
                    hintText: 'main',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: tokenCtrl,
                        obscureText: obscure,
                        decoration: InputDecoration(
                          labelText: 'GitHub Fine-Grained Token',
                          suffixIcon: IconButton(
                            icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                            onPressed: () => setDialogState(() => obscure = !obscure),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Yapistir',
                      icon: const Icon(Icons.content_paste),
                      onPressed: () async {
                        final clip = await Clipboard.getData(Clipboard.kTextPlain);
                        if (clip?.text != null) {
                          setDialogState(() => tokenCtrl.text = clip!.text!.trim());
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: testing
                          ? null
                          : () async {
                              setDialogState(() {
                                testing = true;
                                testMsg = null;
                              });
                              try {
                                final tmp = RepoProfile(
                                  id: 'test',
                                  name: nameCtrl.text,
                                  owner: ownerCtrl.text.trim(),
                                  repo: repoCtrl.text.trim(),
                                  branch: branchCtrl.text.trim().isEmpty
                                      ? 'main'
                                      : branchCtrl.text.trim(),
                                  token: tokenCtrl.text.trim(),
                                );
                                final msg = await widget.githubService.testProfile(tmp);
                                setDialogState(() => testMsg = msg);
                              } catch (e) {
                                setDialogState(() => testMsg = e.toString());
                              } finally {
                                setDialogState(() => testing = false);
                              }
                            },
                      icon: testing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wifi_tethering),
                      label: const Text('Baglantiyi Test Et'),
                    ),
                  ],
                ),
                if (testMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    testMsg!,
                    style: TextStyle(
                      fontSize: 12,
                      color: testMsg!.startsWith('Baglanti basarili')
                          ? Colors.green
                          : Colors.red,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Iptal'),
            ),
            FilledButton(
              onPressed: () {
                if (ownerCtrl.text.trim().isEmpty ||
                    repoCtrl.text.trim().isEmpty ||
                    tokenCtrl.text.trim().isEmpty) {
                  return;
                }
                Navigator.pop(
                  ctx,
                  RepoProfile(
                    id: existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                    name: nameCtrl.text.trim().isEmpty
                        ? repoCtrl.text.trim()
                        : nameCtrl.text.trim(),
                    owner: ownerCtrl.text.trim(),
                    repo: repoCtrl.text.trim(),
                    branch: branchCtrl.text.trim().isEmpty
                        ? 'main'
                        : branchCtrl.text.trim(),
                    token: tokenCtrl.text.trim(),
                  ),
                );
              },
              child: const Text('Kaydet'),
            ),
          ],
        ),
      ),
    );

    if (result != null) {
      setState(() {
        final idx = _items.indexWhere((e) => e.id == result.id);
        if (idx >= 0) {
          _items[idx] = result;
        } else {
          _items.add(result);
        }
      });
      widget.onChanged(_items);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('GitHub Depo Profilleri')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('Profil Ekle'),
      ),
      body: _items.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Henuz kayitli GitHub deposu yok.\nToken ve depo bilgilerinizi bir kez kaydedip tum komutlarda kullanabilirsiniz.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _items.length,
              itemBuilder: (context, idx) {
                final p = _items[idx];
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.folder_special)),
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${p.fullName} (${p.branch})'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _openEditor(p),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () {
                            setState(() => _items.removeAt(idx));
                            widget.onChanged(_items);
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
