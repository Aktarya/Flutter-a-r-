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
  String? _selectedFolderId; // null = All, '' = Uncategorized, '<id>' = specific folder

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
          folders: widget.engine.folders,
          initialFolderId: existing?.folderId ?? (_selectedFolderId ?? ''),
          githubService: widget.engine.github,
          existing: existing,
        ),
      ),
    );

    if (res != null) {
      await widget.engine.upsertCommand(res);
    }
  }

  Future<void> _openFolderDialog([CommandFolder? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    int colorVal = existing?.colorValue ?? CommandItem.availableColors.first;

    final saved = await showDialog<CommandFolder>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Yeni Klasor' : 'Klasoru Duzenle'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Klasor Adi',
                  hintText: 'Orn: GPU Isleri, Gunluk Raporlar',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: CommandItem.availableColors.map((c) {
                  final sel = colorVal == c;
                  return GestureDetector(
                    onTap: () => setDlg(() => colorVal = c),
                    child: CircleAvatar(
                      radius: 15,
                      backgroundColor: Color(c),
                      child: sel ? const Icon(Icons.check, color: Colors.white, size: 16) : null,
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Iptal')),
            FilledButton(
              onPressed: () {
                final n = nameCtrl.text.trim();
                if (n.isEmpty) return;
                Navigator.pop(
                  ctx,
                  CommandFolder(
                    id: existing?.id ?? 'fld_${DateTime.now().millisecondsSinceEpoch}',
                    name: n,
                    colorValue: colorVal,
                  ),
                );
              },
              child: const Text('Kaydet'),
            ),
          ],
        ),
      ),
    );

    if (saved != null) {
      await widget.engine.addOrUpdateFolder(saved);
    }
  }

  Future<void> _deleteFolder(CommandFolder f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Klasoru Sil'),
        content: Text('"${f.name}" klasoru silinsin mi? Icindeki komutlar silinmez, Klasorsuz bolumune tasinir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Iptal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sil')),
        ],
      ),
    );
    if (ok == true) {
      if (_selectedFolderId == f.id) {
        setState(() => _selectedFolderId = null);
      }
      await widget.engine.deleteFolder(f.id);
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
        title: const Text('Iletisim Protokolu (v3)'),
        content: const SingleChildScrollView(
          child: SelectableText(
            'Uygulama ↔ GitHub Actions Protokol v3:\n\n'
            '1. YETENEK ETIKETI (YAML ilk satiri):\n'
            '   # @cd-meta {"inputs":["none","text","complex"],"interactive":true}\n\n'
            '2. INTERNET KESINTISI KORUMASI:\n'
            '   Baglanti koptugunda aktif is ve takvim alarmlari beklemeye alinir, internet gelince hazir cikti otomatik cekilir.\n\n'
            '3. ZENGIN & ETKILESIMLI CIKTI (result.json):\n'
            '   PNG/PDF/dosya ekleri + next_step butonlari + status:"pending" (kapan-uyan) desteklenir.',
            style: TextStyle(fontSize: 12.5),
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam')),
        ],
      ),
    );
  }

  String _currentTitle() {
    if (_selectedFolderId == null) return 'Komut Paneli';
    if (_selectedFolderId == '') return 'Klasorsuz';
    return widget.engine.folderById(_selectedFolderId!)?.name ?? 'Komut Paneli';
  }

  @override
  Widget build(BuildContext context) {
    final allCommands = widget.engine.commands;
    final folderFiltered = _selectedFolderId == null
        ? allCommands
        : allCommands.where((c) => c.folderId == _selectedFolderId).toList();
    final visibleCommands = _filterMode == null
        ? folderFiltered
        : folderFiltered.where((c) => c.mode == _filterMode).toList();

    final uncatCount = allCommands.where((c) => c.folderId.isEmpty).length;

    return Scaffold(
      drawerEdgeDragWidth: 48,
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 12, 8),
                child: Row(
                  children: [
                    Icon(Icons.folder_copy_outlined,
                        color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Komut Klasorleri',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Yeni Klasor',
                      icon: const Icon(Icons.create_new_folder_outlined),
                      onPressed: () => _openFolderDialog(),
                    ),
                  ],
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.dashboard_outlined),
                title: const Text('Tum Komutlar'),
                trailing: Text('${allCommands.length}'),
                selected: _selectedFolderId == null,
                onTap: () {
                  setState(() => _selectedFolderId = null);
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.inbox_outlined),
                title: const Text('Klasorsuz'),
                trailing: Text('$uncatCount'),
                selected: _selectedFolderId == '',
                onTap: () {
                  setState(() => _selectedFolderId = '');
                  Navigator.pop(context);
                },
              ),
              if (widget.engine.folders.isNotEmpty) const Divider(),
              Expanded(
                child: ListView.builder(
                  itemCount: widget.engine.folders.length,
                  itemBuilder: (ctx, idx) {
                    final f = widget.engine.folders[idx];
                    final count = allCommands.where((c) => c.folderId == f.id).length;
                    return ListTile(
                      leading: Icon(Icons.folder, color: f.color),
                      title: Text(f.name),
                      selected: _selectedFolderId == f.id,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$count', style: Theme.of(context).textTheme.bodySmall),
                          PopupMenuButton<String>(
                            iconSize: 18,
                            onSelected: (v) {
                              if (v == 'edit') _openFolderDialog(f);
                              if (v == 'delete') _deleteFolder(f);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'edit', child: Text('Yeniden Adlandir')),
                              PopupMenuItem(value: 'delete', child: Text('Klasoru Sil')),
                            ],
                          ),
                        ],
                      ),
                      onTap: () {
                        setState(() => _selectedFolderId = f.id);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () => _openFolderDialog(),
                    icon: const Icon(Icons.add),
                    label: const Text('Yeni Klasor Olustur'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      appBar: AppBar(
        title: Text(_currentTitle()),
        actions: [
          IconButton(
            tooltip: 'Protokol v3 Rehberi',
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
                if (folderFiltered.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text('Tumu (${folderFiltered.length})'),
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
            Text(
              _selectedFolderId == null ? 'Komut Paneli' : _currentTitle(),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              widget.engine.profiles.isEmpty
                  ? '1. Once GitHub depo ve token profilinizi ekleyin.\n2. Ardindan hazir veya yeni kodlu komut panelleri olusturun.'
                  : 'Bu gorunumde henuz komut yok. Alttaki "Yeni Komut" tusuna basabilir veya soldan saga kaydirarak klasor degistirebilirsiniz.',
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
                label: const Text('Yeni Komut Olustur'),
              ),
          ],
        ),
      ),
    );
  }
}
