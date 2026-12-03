import 'package:flutter/material.dart';
import '../models/app_models.dart';
import '../services/github_protocol_service.dart';

class CommandEditorScreen extends StatefulWidget {
  final List<RepoProfile> profiles;
  final CommandItem? existing;
  final GitHubProtocolService githubService;

  const CommandEditorScreen({
    super.key,
    required this.profiles,
    required this.githubService,
    this.existing,
  });

  @override
  State<CommandEditorScreen> createState() => _CommandEditorScreenState();
}

class _CommandEditorScreenState extends State<CommandEditorScreen> {
  late String _selectedProfileId;
  late CommandMode _mode;
  late CyclicNotificationPolicy _notifPolicy;
  late int _colorValue;
  late String _iconKey;

  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _workflowCtrl = TextEditingController();
  final _btnLabelCtrl = TextEditingController();
  final _stopLabelCtrl = TextEditingController();
  final _inputHintCtrl = TextEditingController();
  final _intervalCtrl = TextEditingController();

  int _sourceTab = 0;
  String _scriptLang = 'python';
  final _newFileCtrl = TextEditingController(text: 'cmd_custom.yml');
  final _scriptCtrl = TextEditingController(
    text: '''import json, os, datetime

user_in = os.environ.get("USER_INPUT", "").strip()
files_json = os.environ.get("INPUT_FILES_JSON", "").strip()
out = {
    "status": "ok",
    "title": "Ozel Komut Sonucu",
    "summary": f"Girdi: {user_in or '(bos)'}",
    "details": {
        "Mod": os.environ.get("RUN_MODE", "once"),
        "DosyaGirdisi": "Var" if files_json else "Yok"
    },
    "notify": True,
    "timestamp": datetime.datetime.utcnow().strftime("%H:%M:%S UTC")
}
with open("out_bundle/result.json", "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
''',
  );

  List<RemoteWorkflowInfo> _remoteWorkflows = [];
  WorkflowCapabilities? _capabilities;
  bool _loadingWorkflows = false;
  bool _loadingCaps = false;
  bool _deploying = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _selectedProfileId = ex?.profileId ??
        (widget.profiles.isNotEmpty ? widget.profiles.first.id : '');
    _mode = ex?.mode ?? CommandMode.oneShot;
    _notifPolicy = ex?.cyclicNotificationPolicy ?? CyclicNotificationPolicy.everyCycle;
    _colorValue = ex?.colorValue ?? CommandItem.availableColors.first;
    _iconKey = ex?.iconKey ?? 'terminal';

    _titleCtrl.text = ex?.title ?? '';
    _descCtrl.text = ex?.description ?? '';
    _workflowCtrl.text = ex?.workflowFile ?? '';
    _btnLabelCtrl.text = ex?.buttonLabel ?? 'Calistir';
    _stopLabelCtrl.text = ex?.stopButtonLabel ?? 'Durdur';
    _inputHintCtrl.text = ex?.inputHint ?? 'Veri girin veya yapistirin...';
    _intervalCtrl.text = (ex?.cycleIntervalSeconds ?? 15).toString();

    if (_selectedProfileId.isNotEmpty) {
      _fetchWorkflows();
      if (_workflowCtrl.text.trim().isNotEmpty) {
        _inspectWorkflow(_workflowCtrl.text.trim());
      }
    }
  }

  RepoProfile? get _currentProfile {
    for (final p in widget.profiles) {
      if (p.id == _selectedProfileId) return p;
    }
    return null;
  }

  Future<void> _fetchWorkflows() async {
    final profile = _currentProfile;
    if (profile == null) return;
    setState(() => _loadingWorkflows = true);
    try {
      final list = await widget.githubService.listWorkflows(profile);
      if (mounted) setState(() => _remoteWorkflows = list);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Workflow listesi alinamadi: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingWorkflows = false);
    }
  }

  Future<void> _inspectWorkflow(String fileName) async {
    final profile = _currentProfile;
    if (profile == null || fileName.isEmpty) return;
    setState(() => _loadingCaps = true);
    try {
      final caps = await widget.githubService.fetchWorkflowCapabilities(profile, fileName);
      if (mounted) {
        setState(() {
          _capabilities = caps;
          if (!caps.supportedModes.contains(_mode) && caps.supportedModes.isNotEmpty) {
            _mode = caps.supportedModes.first;
          }
          if (widget.existing == null) {
            if (caps.defaultButton != null && caps.defaultButton!.isNotEmpty) {
              _btnLabelCtrl.text = caps.defaultButton!;
            }
            if (caps.inputHint != null && caps.inputHint!.isNotEmpty) {
              _inputHintCtrl.text = caps.inputHint!;
            }
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingCaps = false);
    }
  }

  Future<void> _save() async {
    final profile = _currentProfile;
    if (profile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Once bir GitHub depo profili ekleyin.')),
      );
      return;
    }
    if (_titleCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Komut adi bos birakilamaz.')),
      );
      return;
    }

    String workflowFile = _workflowCtrl.text.trim();

    if (_sourceTab == 1) {
      final fname = _newFileCtrl.text.trim();
      if (fname.isEmpty || _scriptCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Dosya adi ve kod bos birakilamaz.')),
        );
        return;
      }
      setState(() => _deploying = true);
      try {
        await widget.githubService.deployCommandWorkflow(
          profile: profile,
          workflowFileName: fname,
          displayName: _titleCtrl.text.trim(),
          language: _scriptLang,
          scriptBody: _scriptCtrl.text,
        );
        workflowFile = fname.endsWith('.yml') ? fname : '$fname.yml';
      } catch (e) {
        if (mounted) {
          setState(() => _deploying = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Depoya yukleme hatasi: $e')),
          );
        }
        return;
      } finally {
        if (mounted) setState(() => _deploying = false);
      }
    }

    if (workflowFile.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bir workflow dosyasi secin veya yazin.')),
        );
      }
      return;
    }

    final item = CommandItem(
      id: widget.existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      title: _titleCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      profileId: profile.id,
      workflowFile: workflowFile,
      mode: _mode,
      cyclicNotificationPolicy: _notifPolicy,
      buttonLabel: _btnLabelCtrl.text.trim().isEmpty
          ? (_mode.isCyclic ? 'Baslat' : 'Calistir')
          : _btnLabelCtrl.text.trim(),
      stopButtonLabel: _stopLabelCtrl.text.trim().isEmpty
          ? 'Durdur'
          : _stopLabelCtrl.text.trim(),
      inputHint: _inputHintCtrl.text.trim(),
      cycleIntervalSeconds: int.tryParse(_intervalCtrl.text.trim()) ?? 15,
      colorValue: _colorValue,
      iconKey: _iconKey,
    );

    if (mounted) Navigator.pop(context, item);
  }

  @override
  Widget build(BuildContext context) {
    final allowedModes = _sourceTab == 1
        ? CommandMode.values.toSet()
        : (_capabilities?.supportedModes ?? CommandMode.values.toSet());

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Yeni Komut Olustur' : 'Komutu Duzenle'),
        actions: [
          FilledButton(
            onPressed: _deploying ? null : _save,
            child: _deploying
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_sourceTab == 1 ? 'Yukle & Kaydet' : 'Kaydet'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            value: _selectedProfileId.isEmpty ? null : _selectedProfileId,
            decoration: const InputDecoration(
              labelText: 'GitHub Depo Profili',
              border: OutlineInputBorder(),
            ),
            items: widget.profiles
                .map((p) => DropdownMenuItem(
                      value: p.id,
                      child: Text('${p.name} (${p.fullName})'),
                    ))
                .toList(),
            onChanged: (val) {
              if (val == null) return;
              setState(() {
                _selectedProfileId = val;
                _capabilities = null;
              });
              _fetchWorkflows();
            },
          ),
          const SizedBox(height: 16),
          const Text('1. GitHub Komut Kaynagi (Hibrit)',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.cloud_done_outlined),
                label: Text('Depodaki Workflow'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.upload_file),
                label: Text('Yeni Kod Yaz & Yukle'),
              ),
            ],
            selected: {_sourceTab},
            onSelectionChanged: (s) => setState(() => _sourceTab = s.first),
          ),
          const SizedBox(height: 12),
          if (_sourceTab == 0) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _workflowCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Workflow Dosya Adi',
                      hintText: 'Orn: cmd_v3_interactive_studio.yml',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (v) => _inspectWorkflow(v.trim()),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Depodan Listele',
                  onPressed: _loadingWorkflows ? null : _fetchWorkflows,
                  icon: _loadingWorkflows
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
              ],
            ),
            if (_remoteWorkflows.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _remoteWorkflows.map((w) {
                  return ActionChip(
                    avatar: const Icon(Icons.bolt, size: 16),
                    label: Text('${w.name} (${w.fileName})'),
                    onPressed: () {
                      setState(() {
                        _workflowCtrl.text = w.fileName;
                        if (_titleCtrl.text.trim().isEmpty) {
                          _titleCtrl.text = w.name;
                        }
                      });
                      _inspectWorkflow(w.fileName);
                    },
                  );
                }).toList(),
              ),
            ],
            if (_loadingCaps)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: 8),
                    Text('YAML yetenekleri okunuyor...', style: TextStyle(fontSize: 12)),
                  ],
                ),
              )
            else if (_capabilities != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.verified_outlined, size: 15),
                      label: Text(_capabilities!.hasExplicitMeta
                          ? 'YAML @cd-meta algilandi'
                          : 'YAML girdileri otomatik algilandi'),
                    ),
                    if (_capabilities!.acceptsFiles)
                      const Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.attach_file, size: 15),
                        label: Text('Dosya/Gorsel Girdisi'),
                      ),
                    if (_capabilities!.interactive)
                      const Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.touch_app, size: 15),
                        label: Text('Etkilesimli Cok Asamali'),
                      ),
                  ],
                ),
              ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _newFileCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Olusturulacak Workflow Dosyasi',
                      hintText: 'cmd_yeni.yml',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                DropdownButton<String>(
                  value: _scriptLang,
                  items: const [
                    DropdownMenuItem(value: 'python', child: Text('Python 3')),
                    DropdownMenuItem(value: 'bash', child: Text('Bash')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _scriptLang = v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _scriptCtrl,
              maxLines: 10,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                labelText: 'Komut Kodu (Protokol v3)',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text('2. Calisma Modu (Desteklenmeyenler Soluktur)',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: CommandMode.values.map((m) {
              final supported = allowedModes.contains(m);
              return Opacity(
                opacity: supported ? 1.0 : 0.38,
                child: ChoiceChip(
                  label: Text(m.displayName),
                  selected: _mode == m,
                  onSelected: supported
                      ? (_) {
                          setState(() {
                            _mode = m;
                            if (widget.existing == null) {
                              _btnLabelCtrl.text = m.isCyclic ? 'Baslat' : 'Calistir';
                            }
                          });
                        }
                      : null,
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(
              labelText: 'Komut Paneli Basligi',
              hintText: 'Orn: Dosya & Gorsel Inceleyici',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            decoration: const InputDecoration(
              labelText: 'Aciklama (Istege Bagli)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _btnLabelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Ana Tus Adi',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _stopLabelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Durdurma Tusu Adi',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          if (_mode.isCyclic) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _intervalCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Dongu Bekleme Suresi (saniye)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            const Text('Dongusel Bildirim Tercihi',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            ...CyclicNotificationPolicy.values.map((pol) {
              return RadioListTile<CyclicNotificationPolicy>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(pol.label, style: const TextStyle(fontSize: 13.5)),
                value: pol,
                groupValue: _notifPolicy,
                onChanged: (v) {
                  if (v != null) setState(() => _notifPolicy = v);
                },
              );
            }),
          ],
          if (_mode.requiresInput) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _inputHintCtrl,
              decoration: const InputDecoration(
                labelText: 'Girdi Kutusu Ipucu',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 18),
          const Text('Gorunum (Renk ve Ikon)',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: CommandItem.availableColors.map((c) {
              final selected = _colorValue == c;
              return GestureDetector(
                onTap: () => setState(() => _colorValue = c),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: Color(c),
                  child: selected
                      ? const Icon(Icons.check, color: Colors.white, size: 18)
                      : null,
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: CommandItem.availableIconKeys.map((k) {
              final selected = _iconKey == k;
              return ChoiceChip(
                label: Icon(CommandItem.iconForKey(k), size: 20),
                selected: selected,
                onSelected: (_) => setState(() => _iconKey = k),
              );
            }).toList(),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
