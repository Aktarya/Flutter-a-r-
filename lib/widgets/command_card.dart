import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/app_models.dart';
import '../services/github_protocol_service.dart';

class CommandCard extends StatefulWidget {
  final CommandItem command;
  final RepoProfile? profile;
  final GitHubProtocolService githubService;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const CommandCard({
    super.key,
    required this.command,
    required this.profile,
    required this.githubService,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<CommandCard> createState() => _CommandCardState();
}

class _CommandCardState extends State<CommandCard> {
  bool _expanded = false;
  bool _isRunning = false;
  bool _cyclicActive = false;
  bool _stopRequested = false;
  int? _activeRunId;
  double _progress = 0.0;
  String _statusText = '';
  int _cycleCount = 0;
  final List<CommandOutputEntry> _outputs = [];
  final TextEditingController _inputController = TextEditingController();

  @override
  void dispose() {
    _stopRequested = true;
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && mounted) {
      setState(() {
        _inputController.text = data!.text!;
      });
    }
  }

  Future<void> _startExecution() async {
    final profile = widget.profile;
    if (profile == null) {
      _showSnack('Bu komutun bagli oldugu depo profili bulunamadi.');
      return;
    }

    final inputText = widget.command.mode.requiresInput
        ? _inputController.text.trim()
        : '';

    setState(() {
      _expanded = true;
      _stopRequested = false;
      _isRunning = true;
      _cyclicActive = widget.command.mode.isCyclic;
      _cycleCount = 0;
      _progress = 0.05;
      _statusText = 'GitHub deposuna emir gonderiliyor...';
    });

    if (widget.command.mode.isCyclic) {
      await _runCyclicLoop(profile, inputText);
    } else {
      await _runSingleCycle(profile, inputText, 1);
      if (mounted) {
        setState(() {
          _isRunning = false;
          _activeRunId = null;
        });
      }
    }
  }

  Future<void> _runCyclicLoop(RepoProfile profile, String inputText) async {
    while (!_stopRequested && mounted) {
      _cycleCount++;
      await _runSingleCycle(profile, inputText, _cycleCount);
      if (_stopRequested || !mounted) break;

      final waitSec = widget.command.cycleIntervalSeconds.clamp(5, 3600);
      for (int rem = waitSec; rem > 0; rem--) {
        if (_stopRequested || !mounted) break;
        setState(() {
          _progress = 0.0;
          _statusText = 'Tur #$_cycleCount bitti. Sonraki tur icin ${rem}s bekleniyor...';
        });
        await Future.delayed(const Duration(seconds: 1));
      }
    }

    if (mounted) {
      setState(() {
        _isRunning = false;
        _cyclicActive = false;
        _activeRunId = null;
        _statusText = 'Dongu durduruldu.';
      });
    }
  }

  Future<void> _runSingleCycle(
      RepoProfile profile, String inputText, int cycleNum) async {
    try {
      final startedAt = DateTime.now().toUtc();
      final tag = '${widget.command.id}_${startedAt.millisecondsSinceEpoch}';

      if (mounted) {
        setState(() {
          _progress = 0.08;
          _statusText = widget.command.mode.isCyclic
              ? 'Tur #$cycleNum: Emir iletiliyor...'
              : 'Emir iletiliyor...';
        });
      }

      await widget.githubService.dispatchWorkflow(
        profile: profile,
        workflowFile: widget.command.workflowFile,
        userInput: inputText,
        mode: widget.command.mode.protocolMode,
        runTag: tag,
      );

      // Wait for workflow run to appear
      int? runId;
      for (int i = 0; i < 15 && !_stopRequested && mounted; i++) {
        await Future.delayed(const Duration(seconds: 2));
        runId = await widget.githubService.findRecentRunId(
          profile: profile,
          workflowFile: widget.command.workflowFile,
          triggeredAfterUtc: startedAt,
        );
        if (runId != null) break;
      }

      if (_stopRequested || !mounted) return;
      if (runId == null) {
        throw Exception('GitHub Actions calistirmasi baslatilamadi (zaman asimi).');
      }

      _activeRunId = runId;

      // Poll progress until completed
      RunProgressSnapshot? snap;
      for (int i = 0; i < 120 && !_stopRequested && mounted; i++) {
        snap = await widget.githubService.getRunProgress(
          profile: profile,
          runId: runId,
        );
        if (mounted) {
          setState(() {
            _progress = snap!.progress;
            _statusText = widget.command.mode.isCyclic
                ? 'Tur #$cycleNum • ${snap.currentStep}'
                : snap.currentStep;
          });
        }
        if (snap.status == 'completed') break;
        await Future.delayed(const Duration(seconds: 3));
      }

      if (_stopRequested || !mounted) return;

      if (mounted) {
        setState(() {
          _progress = 0.96;
          _statusText = 'Cikti indiriliyor...';
        });
      }

      final entry = await widget.githubService.fetchResultArtifact(
        profile: profile,
        runId: runId,
        cycleNumber: cycleNum,
        conclusion: snap?.conclusion,
      );

      if (mounted) {
        setState(() {
          _progress = 1.0;
          _statusText = 'Tamamlandi (${entry.timestamp})';
          _outputs.insert(0, entry);
          if (_outputs.length > 20) _outputs.removeLast();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusText = 'Hata olustu';
          _outputs.insert(
            0,
            CommandOutputEntry(
              timestamp: _nowShort(),
              status: 'error',
              title: 'Calistirma Hatasi',
              summary: e.toString().replaceFirst('Exception: ', ''),
              cycleNumber: cycleNum,
            ),
          );
        });
      }
    } finally {
      _activeRunId = null;
    }
  }

  Future<void> _stopExecution() async {
    setState(() {
      _stopRequested = true;
      _statusText = 'Durduruluyor ve aktif is iptal ediliyor...';
    });
    final profile = widget.profile;
    final runId = _activeRunId;
    if (profile != null && runId != null) {
      try {
        await widget.githubService.cancelRun(profile: profile, runId: runId);
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _isRunning = false;
        _cyclicActive = false;
        _activeRunId = null;
        _statusText = 'Durduruldu.';
      });
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _nowShort() {
    final dt = DateTime.now();
    String t(int n) => n.toString().padLeft(2, '0');
    return '${t(dt.hour)}:${t(dt.minute)}:${t(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final cmd = widget.command;
    final accent = cmd.color;
    final scheme = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      elevation: _expanded ? 3 : 1,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: _isRunning ? accent : scheme.outlineVariant.withValues(alpha: 0.5),
          width: _isRunning ? 1.8 : 1,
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
                    child: Icon(cmd.iconData, color: accent, size: 24),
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
                            _miniTag(cmd.mode.shortLabel, accent),
                            _miniTag(
                              widget.profile?.name ?? 'Profil Yok',
                              scheme.secondary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_isRunning && cmd.mode.isCyclic)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.red.shade600,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      onPressed: _stopExecution,
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: Text(cmd.stopButtonLabel),
                    )
                  else
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      onPressed: _isRunning ? null : _startExecution,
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
          if (_isRunning)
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
                            value: _progress > 0 ? _progress : null,
                            minHeight: 8,
                            color: accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${(_progress * 100).round()}%',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _statusText,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (!cmd.mode.isCyclic)
                        TextButton(
                          onPressed: _stopExecution,
                          child: const Text('Iptal Et'),
                        ),
                    ],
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
                          '${widget.profile?.fullName ?? "-"} • ${cmd.workflowFile}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Duzenle',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: _isRunning ? null : widget.onEdit,
                      ),
                      IconButton(
                        tooltip: 'Sil',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: _isRunning ? null : widget.onDelete,
                      ),
                    ],
                  ),
                  if (cmd.mode.requiresInput) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            enabled: !_isRunning,
                            maxLines: 2,
                            minLines: 1,
                            decoration: InputDecoration(
                              labelText: 'Komut Girdisi',
                              hintText: cmd.inputHint,
                              border: const OutlineInputBorder(),
                              isDense: true,
                              suffixIcon: _inputController.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 18),
                                      onPressed: _isRunning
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
                          onPressed: _isRunning ? null : _pasteFromClipboard,
                          icon: const Icon(Icons.content_paste),
                        ),
                      ],
                    ),
                  ],
                  if (cmd.mode.isCyclic) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Dongu araligi: ${cmd.cycleIntervalSeconds} saniye${_cyclicActive ? " (Aktif)" : ""}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (_outputs.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          cmd.mode.isCyclic
                              ? 'Canli Cikti Akisi (${_outputs.length})'
                              : 'Son Cikti',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        TextButton.icon(
                          onPressed: () => setState(() => _outputs.clear()),
                          icon: const Icon(Icons.cleaning_services_outlined, size: 16),
                          label: const Text('Temizle'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _outputs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) => _buildOutputBox(_outputs[idx]),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOutputBox(CommandOutputEntry out) {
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

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(badgeIcon, color: badgeColor, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.command.mode.isCyclic
                      ? 'Tur #${out.cycleNumber} • ${out.title}'
                      : out.title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(out.timestamp, style: Theme.of(context).textTheme.labelSmall),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: 'Ciktiyi Kopyala',
                icon: const Icon(Icons.copy, size: 16),
                onPressed: () {
                  final txt = '${out.title}\n${out.summary}\n${out.detailsText}'.trim();
                  Clipboard.setData(ClipboardData(text: txt));
                  _showSnack('Cikti panoya kopyalandi');
                },
              ),
            ],
          ),
          if (out.summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(out.summary),
          ],
          if (out.detailsText.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                out.detailsText,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ],
        ],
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
