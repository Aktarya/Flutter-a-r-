import 'package:flutter/material.dart';
import '../models/app_models.dart';
import '../services/command_engine.dart';
import '../widgets/command_card.dart';
import 'command_editor_screen.dart';
import 'command_outputs_screen.dart';
import 'profiles_screen.dart';

class HomeScreen extends StatefulWidget {
  final CommandEngine engine;
  final bool darkMode;
  final VoidCallback onToggleTheme;

  const HomeScreen({
    super.key,
    required this.engine,
    required this.darkMode,
    required this.onToggleTheme,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  CommandMode? _filterMode;

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_onUpdate);
    widget.engine.nativeBridge.setNotificationTapHandler(_openOutputsById);
    _checkInitialLaunchNotification();
  }

  Future<void> _checkInitialLaunchNotification() async {
    final initialId = await widget.engine.nativeBridge.getInitialCommandId();
    if (initialId != null && initialId.isNotEmpty && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openOutputsById(initialId);
      });
    }
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onUpdate);
    super.dispose();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  void _openOutputsById(String commandId) {
    if (!mounted) return;
    if (widget.engine.commandById(commandId) == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CommandOutputsScreen(
          commandId: commandId,
          engine: widget.engine,
        ),
      ),
    );
  }

  Future<void> _openProfiles() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProfilesScreen(
          profiles: widget.engine.profiles,
          githubService: widget.engine.github,
          onChanged: (updated) => widget.engine.updateProfiles(updated),
        ),
      ),
    );
  }

  Future<void> _openCommandEditor([CommandItem? existing]) async {
    if (widget.engine.profiles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Once sag ustten bir GitHub Depo Profili ekleyin.')),
      );
      await _openProfiles();
      if (widget.engine.profiles.isEmpty) return;
    }

    if (!mounted) return;
    final res = await Navigator.push<CommandItem>(
      context,
      MaterialPageRoute(
        builder: (_) => CommandEditorScreen(
          profiles: widget.engine.profiles,
          githubService: widget.engine.github,
          existing: existing,
        ),
      ),
    );

    if (res != null) {
      await widget.engine.upsertCommand(res);
    }
  }

  Future<void> _deleteCommand(CommandItem cmd) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Komutu Sil'),
        content: Text('"${cmd.title}" panelini ve kayitli ciktilarini silmek istiyor musunuz?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Iptal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sil')),
        ],
      ),
    );
    if (ok == true) {
      await widget.engine.deleteCommand(cmd.id);
    }
  }

  void _showProtocolGuide() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Iletisim Protokolu (v2)'),
        content: const SingleChildScrollView(
          child: SelectableText(
            'Uygulama ↔ GitHub Actions Protokol v2:\n\n'
            '1. TETIKLEME (workflow_dispatch):\n'
            '   inputs: user_input, mode (once/cyclic), run_tag\n\n'
            '2. CANLI ILERLEME & ARKA PLAN:\n'
            '   Aktif gorevler Android Foreground Service ile arka planda kesintisiz calisir.\n\n'
            '3. ZENGIN CIKTI (command-result artifact):\n'
            '   Artifact klasorune result.json yaninda istediginiz PNG/JPG/PDF/CSV/APK dosyalarini koyabilirsiniz.\n'
            '   result.json ornegi:\n'
            '   {\n'
            '     "status": "ok | warning | error",\n'
            '     "title": "Baslik",\n'
            '     "summary": "Ozet",\n'
            '     "details": {"Anahtar": "Deger"},\n'
            '     "notify": true,\n'
            '     "notify_message": "Bildirim metni",\n'
            '     "download_urls": [{"label": "APK Indir", "url": "https://..."}],\n'
            '     "timestamp": "HH:MM:SS"\n'
            '   }',
            style: TextStyle(fontSize: 12.5),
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
    final commands = widget.engine.commands;
    final visibleCommands = _filterMode == null
        ? commands
        : commands.where((c) => c.mode == _filterMode).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Komut Paneli'),
        actions: [
          IconButton(
            tooltip: 'Protokol v2 Rehberi',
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
      body: !widget.engine.loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (commands.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text('Tumu (${commands.length})'),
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
                              engine: widget.engine,
                              onEdit: () => _openCommandEditor(cmd),
                              onDelete: () => _deleteCommand(cmd),
                              onOpenOutputs: () => _openOutputsById(cmd.id),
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
              'Komut Paneli v1.2',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              widget.engine.profiles.isEmpty
                  ? '1. Once GitHub depo ve token profilinizi ekleyin.\n2. Ardindan hazir veya yeni kodlu komut panelleri olusturun.'
                  : 'Depo profiliniz hazir! Alttaki "Yeni Komut" tusuna basarak ilk panelinizi olusturabilirsiniz.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            if (widget.engine.profiles.isEmpty)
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
