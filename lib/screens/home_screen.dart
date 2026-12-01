import 'package:flutter/material.dart';
import '../models/app_models.dart';
import '../services/github_protocol_service.dart';
import '../services/storage_service.dart';
import '../widgets/command_card.dart';
import 'command_editor_screen.dart';
import 'profiles_screen.dart';

class HomeScreen extends StatefulWidget {
  final bool darkMode;
  final VoidCallback onToggleTheme;

  const HomeScreen({
    super.key,
    required this.darkMode,
    required this.onToggleTheme,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final StorageService _storage = StorageService();
  final GitHubProtocolService _github = GitHubProtocolService();

  List<RepoProfile> _profiles = [];
  List<CommandItem> _commands = [];
  CommandMode? _filterMode;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    final p = await _storage.loadProfiles();
    final c = await _storage.loadCommands();
    if (mounted) {
      setState(() {
        _profiles = p;
        _commands = c;
        _loaded = true;
      });
    }
  }

  RepoProfile? _profileById(String id) {
    for (final p in _profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> _openProfiles() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProfilesScreen(
          profiles: _profiles,
          githubService: _github,
          onChanged: (updated) async {
            setState(() => _profiles = updated);
            await _storage.saveProfiles(updated);
          },
        ),
      ),
    );
  }

  Future<void> _openCommandEditor([CommandItem? existing]) async {
    if (_profiles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Once sag ustten bir GitHub Depo Profili ekleyin.')),
      );
      await _openProfiles();
      if (_profiles.isEmpty) return;
    }

    if (!mounted) return;
    final res = await Navigator.push<CommandItem>(
      context,
      MaterialPageRoute(
        builder: (_) => CommandEditorScreen(
          profiles: _profiles,
          githubService: _github,
          existing: existing,
        ),
      ),
    );

    if (res != null) {
      setState(() {
        final idx = _commands.indexWhere((e) => e.id == res.id);
        if (idx >= 0) {
          _commands[idx] = res;
        } else {
          _commands.add(res);
        }
      });
      await _storage.saveCommands(_commands);
    }
  }

  Future<void> _deleteCommand(CommandItem cmd) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Komutu Sil'),
        content: Text('"${cmd.title}" panelini silmek istiyor musunuz?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Iptal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sil')),
        ],
      ),
    );
    if (ok == true) {
      setState(() => _commands.removeWhere((e) => e.id == cmd.id));
      await _storage.saveCommands(_commands);
    }
  }

  void _showProtocolGuide() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Iletisim Protokolu (v1)'),
        content: const SingleChildScrollView(
          child: SelectableText(
            'Uygulama ile GitHub Actions arasindaki standart dil:\n\n'
            '1. TETIKLEME (workflow_dispatch):\n'
            '   inputs: user_input, mode (once/cyclic), run_tag\n\n'
            '2. ILERLEME TAKIBI:\n'
            '   Uygulama, is adimlarini (jobs/steps) okuyarak canli % ilerleme gosterir.\n\n'
            '3. STANDART CIKTI:\n'
            '   Komut, "result.json" dosyasini "command-result" artifact olarak yukler:\n'
            '   {\n'
            '     "status": "ok | warning | error",\n'
            '     "title": "Baslik",\n'
            '     "summary": "Ozet metin",\n'
            '     "details": {"Anahtar": "Deger"},\n'
            '     "timestamp": "HH:MM:SS"\n'
            '   }',
            style: TextStyle(fontSize: 13),
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleCommands = _filterMode == null
        ? _commands
        : _commands.where((c) => c.mode == _filterMode).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Komut Paneli'),
        actions: [
          IconButton(
            tooltip: 'Iletisim Protokolu',
            icon: const Icon(Icons.help_outline),
            onPressed: _showProtocolGuide,
          ),
          IconButton(
            tooltip: 'Depo Profilleri',
            icon: const Icon(Icons.vpn_key_outlined),
            onPressed: _openProfiles,
          ),
          IconButton(
            tooltip: 'Tema',
            icon: Icon(widget.darkMode ? Icons.light_mode : Icons.dark_mode),
            onPressed: widget.onToggleTheme,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCommandEditor(),
        icon: const Icon(Icons.add_box_outlined),
        label: const Text('Yeni Komut'),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_commands.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text('Tumu (${_commands.length})'),
                          selected: _filterMode == null,
                          onSelected: (_) => setState(() => _filterMode = null),
                        ),
                        const SizedBox(width: 8),
                        ...CommandMode.values.map((m) => Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: FilterChip(
                                label: Text(m.shortLabel),
                                selected: _filterMode == m,
                                onSelected: (_) => setState(
                                  () => _filterMode = _filterMode == m ? null : m,
                                ),
                              ),
                            )),
                      ],
                    ),
                  ),
                Expanded(
                  child: visibleCommands.isEmpty
                      ? _buildEmptyState()
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 88, top: 4),
                          itemCount: visibleCommands.length,
                          itemBuilder: (context, idx) {
                            final cmd = visibleCommands[idx];
                            return CommandCard(
                              key: ValueKey(cmd.id),
                              command: cmd,
                              profile: _profileById(cmd.profileId),
                              githubService: _github,
                              onEdit: () => _openCommandEditor(cmd),
                              onDelete: () => _deleteCommand(cmd),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.dashboard_customize_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            const Text(
              'Komut Paneliniz Hazir',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              _profiles.isEmpty
                  ? '1. Once GitHub depo ve token profilinizi ekleyin.\n2. Ardindan hazir veya yeni kodlu komut panelleri olusturun.'
                  : 'Depo profiliniz hazir! Alttaki "Yeni Komut" tusuna basarak ilk panelinizi olusturabilirsiniz.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            if (_profiles.isEmpty)
              FilledButton.icon(
                onPressed: _openProfiles,
                icon: const Icon(Icons.vpn_key_outlined),
                label: const Text('1. Depo Profili Ekle'),
              )
            else
              FilledButton.icon(
                onPressed: () => _openCommandEditor(),
                icon: const Icon(Icons.add),
                label: const Text('Ilk Komutu Olustur'),
              ),
          ],
        ),
      ),
    );
  }
}
