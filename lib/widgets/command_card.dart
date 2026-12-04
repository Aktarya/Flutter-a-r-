import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/app_models.dart';
import '../services/command_engine.dart';

class CommandCard extends StatefulWidget {
  final CommandItem command;
  final CommandEngine engine;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onOpenOutputs;

  const CommandCard({
    super.key,
    required this.command,
    required this.engine,
    required this.onEdit,
    required this.onDelete,
    required this.onOpenOutputs,
  });

  @override
  State<CommandCard> createState() => _CommandCardState();
}

class _CommandCardState extends State<CommandCard> {
  bool _expanded = false;
  final TextEditingController _inputController = TextEditingController();
  final List<PickedInputFile> _pickedFiles = [];

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && mounted) {
      setState(() => _inputController.text = data!.text!);
    }
  }

  Future<void> _pickInputFiles() async {
    final files = await widget.engine.nativeBridge.pickFiles();
    if (files.isNotEmpty && mounted) {
      setState(() => _pickedFiles.addAll(files));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cmd = widget.command;
    final profile = widget.engine.profileById(cmd.profileId);
    final st = widget.engine.runtimeOf(cmd.id);
    final outputs = widget.engine.outputsOf(cmd.id);
    final accent = cmd.color;
    final scheme = Theme.of(context).colorScheme;
    final hasPendingInteractive = outputs.isNotEmpty &&
        outputs.first.nextStep != null &&
        outputs.first.nextStep!.resolvedLabel == null;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      elevation: _expanded ? 3 : 1,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: st.isRunning
              ? accent
              : (hasPendingInteractive
                  ? Colors.amber
                  : scheme.outlineVariant.withValues(alpha: 0.5)),
          width: (st.isRunning || hasPendingInteractive) ? 1.8 : 1,
        ),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      cmd.mode.isScheduled ? Icons.alarm : cmd.iconData,
                      color: accent,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cmd.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _miniTag(
                              cmd.mode.isScheduled ? cmd.scheduleSummary : cmd.mode.shortLabel,
                              accent,
                            ),
                            _miniTag(profile?.name ?? 'Profil Yok', scheme.secondary),
                            if (outputs.isNotEmpty)
                              _miniTag('${outputs.length} cikti', Colors.teal),
                            if (hasPendingInteractive)
                              _miniTag('Secim Bekliyor', Colors.amber.shade800),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (st.isRunning)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.red.shade600,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      onPressed: () => widget.engine.stopCommand(cmd.id),
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: Text(cmd.stopButtonLabel),
                    )
                  else if (cmd.mode.isScheduled)
                    Switch(
                      value: cmd.scheduleEnabled,
                      activeColor: accent,
                      onChanged: (val) => widget.engine.toggleSchedule(cmd, val),
                    )
                  else
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      onPressed: () {
                        setState(() => _expanded = true);
                        widget.engine.startCommand(
                          cmd,
                          inputText: cmd.mode.requiresInput
                              ? _inputController.text.trim()
                              : '',
                          inputFiles: cmd.mode.requiresFiles
                              ? List<PickedInputFile>.from(_pickedFiles)
                              : const [],
                        );
                      },
                      icon: Icon(
                        cmd.mode.isCyclic ? Icons.autorenew : Icons.play_arrow_rounded,
                        size: 18,
                      ),
                      label: Text(cmd.buttonLabel),
                    ),
                  IconButton(
                    icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                    onPressed: () => setState(() => _expanded = !_expanded),
                  ),
                ],
              ),
            ),
          ),
          if (st.isRunning)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: st.progress > 0 ? st.progress : null,
                            minHeight: 8,
                            color: accent,
                          ),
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
                  Text(
                    st.statusText,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          if (_expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (cmd.description.isNotEmpty) ...[
                    Text(cmd.description, style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Icon(Icons.description_outlined, size: 16, color: scheme.outline),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${profile?.fullName ?? "-"} • ${cmd.workflowFile}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Duzenle',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: st.isRunning ? null : widget.onEdit,
                      ),
                      IconButton(
                        tooltip: 'Sil',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: st.isRunning ? null : widget.onDelete,
                      ),
                    ],
                  ),
                  if (cmd.mode.isScheduled) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Alarm: ${cmd.scheduleSummary} (${cmd.scheduleEnabled ? "Aktif" : "Kapali"})',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: st.isRunning
                              ? null
                              : () => widget.engine.startCommand(cmd),
                          icon: const Icon(Icons.play_arrow, size: 16),
                          label: const Text('Simdi Test Et'),
                        ),
                      ],
                    ),
                  ],
                  if (cmd.mode.isCyclic) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Dongu: ${cmd.cycleIntervalSeconds}s • ${cmd.cyclicNotificationPolicy.shortLabel}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (cmd.mode.requiresInput) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            enabled: !st.isRunning,
                            maxLines: 2,
                            minLines: 1,
                            decoration: InputDecoration(
                              labelText: 'Komut Girdisi (Metin)',
                              hintText: cmd.inputHint,
                              border: const OutlineInputBorder(),
                              isDense: true,
                              suffixIcon: _inputController.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 18),
                                      onPressed: st.isRunning
                                          ? null
                                          : () => setState(() => _inputController.clear()),
                                    )
                                  : null,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: 'Panodan Yapistir',
                          onPressed: st.isRunning ? null : _pasteFromClipboard,
                          icon: const Icon(Icons.content_paste),
                        ),
                      ],
                    ),
                  ],
                  if (cmd.mode.requiresFiles) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: st.isRunning ? null : _pickInputFiles,
                          icon: const Icon(Icons.attach_file, size: 18),
                          label: const Text('Gorsel / PDF / Dosya Ekle'),
                        ),
                        ..._pickedFiles.asMap().entries.map((e) {
                          final f = e.value;
                          return InputChip(
                            avatar: Icon(
                              f.fileName.toLowerCase().endsWith('.pdf')
                                  ? Icons.picture_as_pdf
                                  : Icons.insert_drive_file_outlined,
                              size: 16,
                            ),
                            label: Text('${f.fileName} (${f.sizeLabel})'),
                            onDeleted: st.isRunning
                                ? null
                                : () => setState(() => _pickedFiles.removeAt(e.key)),
                          );
                        }),
                      ],
                    ),
                  ],
                  if (outputs.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Son Cikti (${outputs.length} kayit)',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        TextButton.icon(
                          onPressed: widget.onOpenOutputs,
                          icon: const Icon(Icons.open_in_full, size: 16),
                          label: const Text('Cikti Panelini Ac'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _buildCompactPreview(outputs.first, cmd),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactPreview(CommandOutputEntry out, CommandItem cmd) {
    final firstImg = out.attachments.where((a) => a.isImage && File(a.localPath).existsSync()).toList();
    final pendingStep = out.nextStep != null && out.nextStep!.resolvedLabel == null;
    return InkWell(
      onTap: widget.onOpenOutputs,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: pendingStep ? Colors.amber : Theme.of(context).colorScheme.outlineVariant,
            width: pendingStep ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    cmd.mode.isCyclic
                        ? 'Tur #${out.cycleNumber} • ${out.title}'
                        : out.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(out.timestamp, style: Theme.of(context).textTheme.labelSmall),
                const SizedBox(width: 4),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Bu Ciktiyi Sil',
                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                  onPressed: () => widget.engine.deleteSingleOutput(cmd.id, out.id),
                ),
              ],
            ),
            if (out.summary.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(out.summary, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
            if (pendingStep) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.touch_app, size: 16, color: Colors.amber),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        out.nextStep!.prompt,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (firstImg.isNotEmpty) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(firstImg.first.localPath),
                  height: 110,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
            ],
            if (out.attachments.isNotEmpty || out.downloadLinks.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  if (out.attachments.isNotEmpty)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.attach_file, size: 14),
                      label: Text('${out.attachments.length} dosya eki'),
                    ),
                  if (out.downloadLinks.isNotEmpty)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.cloud_download_outlined, size: 14),
                      label: Text('${out.downloadLinks.length} indirme linki'),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 4),
            Text(
              pendingStep
                  ? 'Secim yapmak ve devam etmek icin dokunun →'
                  : 'Tum detaylar, dosyalar ve gecmis icin dokunun →',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}
