import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/app_models.dart';
import '../services/command_engine.dart';

class CommandOutputsScreen extends StatefulWidget {
  final String commandId;
  final CommandEngine engine;

  const CommandOutputsScreen({
    super.key,
    required this.commandId,
    required this.engine,
  });

  @override
  State<CommandOutputsScreen> createState() => _CommandOutputsScreenState();
}

class _CommandOutputsScreenState extends State<CommandOutputsScreen> {
  final Set<String> _selectedIds = {};
  final Map<String, TextEditingController> _stepTextCtrls = {};
  final Map<String, List<PickedInputFile>> _stepPickedFiles = {};

  bool get _selectionMode => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_onEngineUpdate);
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onEngineUpdate);
    for (final c in _stepTextCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onEngineUpdate() {
    if (mounted) setState(() {});
  }

  TextEditingController _ctrlFor(String entryId) =>
      _stepTextCtrls.putIfAbsent(entryId, () => TextEditingController());

  List<PickedInputFile> _filesFor(String entryId) =>
      _stepPickedFiles.putIfAbsent(entryId, () => []);

  void _toggleSelect(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _saveAttachment(OutputFileAttachment att, {bool openAfter = false}) async {
    try {
      final savedPath = await widget.engine.nativeBridge.saveToDownloads(
        sourcePath: att.localPath,
        fileName: att.fileName,
        openAfter: openAfter,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kaydedildi: $savedPath')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kaydetme hatasi: $e')),
        );
      }
    }
  }

  void _openImageFullscreen(OutputFileAttachment att) {
    final file = File(att.localPath);
    if (!file.existsSync()) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(att.fileName),
            actions: [
              IconButton(
                tooltip: 'Indirilenlere Kaydet',
                icon: const Icon(Icons.download),
                onPressed: () => _saveAttachment(att),
              ),
            ],
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 5.0,
              child: Image.file(file),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cmd = widget.engine.commandById(widget.commandId);
    final st = widget.engine.runtimeOf(widget.commandId);
    final outputs = widget.engine.outputsOf(widget.commandId);
    final accent = cmd?.color ?? Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectionMode
              ? '${_selectedIds.length} cikti secildi'
              : '${cmd?.title ?? "Komut"} • Ciktilar',
        ),
        actions: [
          if (_selectionMode) ...[
            IconButton(
              tooltip: 'Secilileri Sil',
              icon: const Icon(Icons.delete_forever),
              onPressed: () async {
                final ids = Set<String>.from(_selectedIds);
                setState(() => _selectedIds.clear());
                await widget.engine.deleteSelectedOutputs(widget.commandId, ids);
              },
            ),
            IconButton(
              tooltip: 'Secimi Iptal Et',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _selectedIds.clear()),
            ),
          ] else if (outputs.isNotEmpty)
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'clear_all') {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Tum Ciktilari Sil'),
                      content: const Text('Bu komuta ait tum kayitli ciktilar silinsin mi?'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Iptal'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Tumunu Sil'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await widget.engine.clearAllOutputs(widget.commandId);
                  }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'clear_all',
                  child: Row(
                    children: [
                      Icon(Icons.delete_sweep_outlined, size: 20),
                      SizedBox(width: 8),
                      Text('Tum Ciktilari Temizle'),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          if (st.isRunning)
            Container(
              width: double.infinity,
              color: accent.withValues(alpha: 0.12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: LinearProgressIndicator(
                          value: st.progress > 0 ? st.progress : null,
                          color: accent,
                          minHeight: 7,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${(st.progress * 100).round()}%',
                        style: TextStyle(fontWeight: FontWeight.bold, color: accent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: Text(st.statusText)),
                      TextButton.icon(
                        onPressed: () => widget.engine.stopCommand(widget.commandId),
                        icon: const Icon(Icons.stop_circle_outlined, color: Colors.red),
                        label: Text(
                          cmd?.stopButtonLabel ?? 'Durdur',
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          Expanded(
            child: outputs.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Bu komut icin henuz kayitli cikti yok.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: outputs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, idx) =>
                        _buildFullOutputCard(outputs[idx], cmd, st.isRunning),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFullOutputCard(CommandOutputEntry out, CommandItem? cmd, bool isRunning) {
    final selected = _selectedIds.contains(out.id);
    Color badgeColor;
    IconData badgeIcon;
    switch (out.status) {
      case 'error':
        badgeColor = Colors.red;
        badgeIcon = Icons.error_outline;
        break;
      case 'warning':
        badgeColor = Colors.orange;
        badgeIcon = Icons.warning_amber_rounded;
        break;
      default:
        badgeColor = Colors.green;
        badgeIcon = Icons.check_circle_outline;
    }

    return Card(
      elevation: selected ? 4 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected
              ? Theme.of(context).colorScheme.primary
              : badgeColor.withValues(alpha: 0.4),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onLongPress: () => _toggleSelect(out.id),
        onTap: _selectionMode ? () => _toggleSelect(out.id) : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (_selectionMode)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(
                        selected ? Icons.check_box : Icons.check_box_outline_blank,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  Icon(badgeIcon, color: badgeColor, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (cmd?.mode.isCyclic ?? false)
                              ? 'Tur #${out.cycleNumber} • ${out.title}'
                              : out.title,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        Row(
                          children: [
                            Text(out.timestamp, style: Theme.of(context).textTheme.labelSmall),
                            if (out.notifyFlag) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Bildirimli Bulgu',
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Kopyala',
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () {
                      final txt = '${out.title}\n${out.summary}\n${out.detailsText}'.trim();
                      Clipboard.setData(ClipboardData(text: txt));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Cikti kopyalandi')),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Bu Ciktiyi Sil',
                    icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                    onPressed: () =>
                        widget.engine.deleteSingleOutput(widget.commandId, out.id),
                  ),
                ],
              ),
              if (out.summary.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(out.summary, style: const TextStyle(fontSize: 14)),
              ],
              if (out.detailsText.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    out.detailsText,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                  ),
                ),
              ],
              if (out.attachments.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Ekli Dosyalar & Gorseller',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                ...out.attachments.map((att) {
                  final exists = File(att.localPath).existsSync();
                  if (att.isImage && exists) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () => _openImageFullscreen(att),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.file(
                                File(att.localPath),
                                fit: BoxFit.contain,
                                width: double.infinity,
                                height: 220,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${att.fileName} (${att.sizeLabel})',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _openImageFullscreen(att),
                                icon: const Icon(Icons.zoom_in, size: 16),
                                label: const Text('Buyut'),
                              ),
                              TextButton.icon(
                                onPressed: () => _saveAttachment(att),
                                icon: const Icon(Icons.download, size: 16),
                                label: const Text('Kaydet'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        att.fileName.toLowerCase().endsWith('.pdf')
                            ? Icons.picture_as_pdf
                            : (att.fileName.toLowerCase().endsWith('.apk')
                                ? Icons.android
                                : Icons.insert_drive_file_outlined),
                      ),
                      title: Text(att.fileName),
                      subtitle: Text(exists ? att.sizeLabel : 'Dosya silinmis'),
                      trailing: exists
                          ? Wrap(
                              spacing: 4,
                              children: [
                                IconButton(
                                  tooltip: 'Indirilenlere Kaydet',
                                  icon: const Icon(Icons.download_outlined),
                                  onPressed: () => _saveAttachment(att),
                                ),
                                FilledButton.tonal(
                                  onPressed: () => _saveAttachment(att, openAfter: true),
                                  child: const Text('Ac'),
                                ),
                              ],
                            )
                          : null,
                    ),
                  );
                }),
              ],
              if (out.downloadLinks.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: out.downloadLinks.map((lnk) {
                    return FilledButton.icon(
                      onPressed: () async {
                        try {
                          await widget.engine.nativeBridge.openUrl(lnk.url);
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Baglanti acilamadi: $e')),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.cloud_download_outlined, size: 18),
                      label: Text(lnk.label),
                    );
                  }).toList(),
                ),
              ],
              // Protocol v3 Interactive Decision / Continuation Panel
              if (out.nextStep != null && cmd != null) ...[
                const SizedBox(height: 14),
                _buildInteractiveNextStepBox(out, out.nextStep!, cmd, isRunning),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInteractiveNextStepBox(
    CommandOutputEntry out,
    InteractiveNextStep ns,
    CommandItem cmd,
    bool isRunning,
  ) {
    final resolved = ns.resolvedLabel != null;
    final txtCtrl = _ctrlFor(out.id);
    final files = _filesFor(out.id);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: resolved
            ? Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35)
            : Colors.amber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: resolved ? Theme.of(context).colorScheme.outlineVariant : Colors.amber,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                resolved ? Icons.check_circle : Icons.touch_app,
                size: 18,
                color: resolved ? Colors.green : Colors.amber.shade700,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ns.prompt,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
              ),
            ],
          ),
          if (resolved) ...[
            const SizedBox(height: 6),
            Text(
              'Seciminiz: ${ns.resolvedLabel}',
              style: TextStyle(
                fontSize: 12.5,
                color: Colors.green.shade400,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else ...[
            if (ns.allowTextInput) ...[
              const SizedBox(height: 10),
              TextField(
                controller: txtCtrl,
                enabled: !isRunning,
                decoration: InputDecoration(
                  hintText: ns.inputHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            if (ns.allowFileInput) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: isRunning
                        ? null
                        : () async {
                            final picked = await widget.engine.nativeBridge.pickFiles();
                            if (picked.isNotEmpty && mounted) {
                              setState(() => files.addAll(picked));
                            }
                          },
                    icon: const Icon(Icons.attach_file, size: 16),
                    label: const Text('Dosya Ekle'),
                  ),
                  ...files.asMap().entries.map((e) => InputChip(
                        label: Text(e.value.fileName),
                        onDeleted: isRunning
                            ? null
                            : () => setState(() => files.removeAt(e.key)),
                      )),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ns.buttons.map((btn) {
                void trigger() {
                  widget.engine.continueInteractiveStep(
                    cmd: cmd,
                    entry: out,
                    buttonLabel: btn.label,
                    buttonValue: btn.value,
                    inputText: ns.allowTextInput ? txtCtrl.text.trim() : '',
                    inputFiles: ns.allowFileInput ? List<PickedInputFile>.from(files) : const [],
                  );
                }

                if (btn.style == 'danger') {
                  return FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.red.shade600,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: isRunning ? null : trigger,
                    child: Text(btn.label),
                  );
                }
                if (btn.style == 'secondary') {
                  return FilledButton.tonal(
                    onPressed: isRunning ? null : trigger,
                    child: Text(btn.label),
                  );
                }
                return FilledButton(
                  onPressed: isRunning ? null : trigger,
                  child: Text(btn.label),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}
