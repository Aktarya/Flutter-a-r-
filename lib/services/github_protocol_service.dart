import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import '../models/app_models.dart';

class RunProgressSnapshot {
  final String status; // queued, in_progress, completed
  final String? conclusion; // success, failure, cancelled, etc.
  final double progress; // 0.0..1.0
  final String currentStep;
  final String htmlUrl;

  const RunProgressSnapshot({
    required this.status,
    required this.conclusion,
    required this.progress,
    required this.currentStep,
    required this.htmlUrl,
  });
}

class GitHubProtocolService {
  static const String artifactName = 'command-result';
  static const String resultFileName = 'result.json';

  Map<String, String> _headers(RepoProfile profile) => {
        'Authorization': 'Bearer ${profile.token.trim()}',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  Uri _api(RepoProfile profile, String path) =>
      Uri.parse('https://api.github.com/repos/${profile.owner.trim()}/${profile.repo.trim()}$path');

  Future<String> testProfile(RepoProfile profile) async {
    final resp = await http
        .get(_api(profile, ''), headers: _headers(profile))
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final visibility = (data['private'] == true) ? 'Private' : 'Public';
      final branch = data['default_branch'] ?? 'main';
      return 'Baglanti basarili ($visibility, dal: $branch)';
    }
    throw Exception('GitHub hatasi (${resp.statusCode}): ${_shortErr(resp.body)}');
  }

  Future<List<RemoteWorkflowInfo>> listWorkflows(RepoProfile profile) async {
    final resp = await http
        .get(_api(profile, '/actions/workflows'), headers: _headers(profile))
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Workflow listesi alinamadi (${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final list = (data['workflows'] as List<dynamic>? ?? []);
    return list.map((w) {
      final m = w as Map<String, dynamic>;
      return RemoteWorkflowInfo(
        id: (m['id'] as num).toInt(),
        name: m['name'] as String? ?? 'Workflow',
        path: m['path'] as String? ?? '',
        state: m['state'] as String? ?? 'active',
      );
    }).where((w) => w.path.endsWith('.yml') || w.path.endsWith('.yaml')).toList();
  }

  /// Hybrid mode: wraps user's Python or Bash script into Protocol v1 workflow and commits to repo.
  Future<void> deployCommandWorkflow({
    required RepoProfile profile,
    required String workflowFileName,
    required String displayName,
    required String language, // 'python' or 'bash'
    required String scriptBody,
  }) async {
    final cleanName = workflowFileName.endsWith('.yml')
        ? workflowFileName
        : '$workflowFileName.yml';
    final path = '.github/workflows/$cleanName';

    final yamlContent = buildProtocolWorkflowYaml(
      displayName: displayName,
      language: language,
      scriptBody: scriptBody,
    );

    // Check if file already exists to get its sha
    String? existingSha;
    final checkResp = await http
        .get(_api(profile, '/contents/$path?ref=${profile.branch}'),
            headers: _headers(profile))
        .timeout(const Duration(seconds: 15));
    if (checkResp.statusCode == 200) {
      final decoded = jsonDecode(checkResp.body) as Map<String, dynamic>;
      existingSha = decoded['sha'] as String?;
    }

    final payload = <String, dynamic>{
      'message': 'Komut Paneli: $displayName ($cleanName)',
      'content': base64Encode(utf8.encode(yamlContent)),
      'branch': profile.branch,
    };
    if (existingSha != null) {
      payload['sha'] = existingSha;
    }

    final putResp = await http
        .put(
          _api(profile, '/contents/$path'),
          headers: {
            ..._headers(profile),
            'Content-Type': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 20));

    if (putResp.statusCode != 200 && putResp.statusCode != 201) {
      throw Exception('Depoya yuklenemedi (${putResp.statusCode}): ${_shortErr(putResp.body)}');
    }
  }

  static String buildProtocolWorkflowYaml({
    required String displayName,
    required String language,
    required String scriptBody,
  }) {
    final indentedScript = scriptBody
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((line) => '          $line')
        .join('\n');

    final runBlock = language == 'python'
        ? '''      - name: Komutu calistir (Python)
        env:
          USER_INPUT: \${{ github.event.inputs.user_input }}
          RUN_MODE: \${{ github.event.inputs.mode }}
          RUN_TAG: \${{ github.event.inputs.run_tag }}
        run: |
          python3 - << 'PYEOF'
$indentedScript
          PYEOF'''
        : '''      - name: Komutu calistir (Bash)
        env:
          USER_INPUT: \${{ github.event.inputs.user_input }}
          RUN_MODE: \${{ github.event.inputs.mode }}
          RUN_TAG: \${{ github.event.inputs.run_tag }}
        run: |
$indentedScript''';

    return '''name: $displayName

on:
  workflow_dispatch:
    inputs:
      user_input:
        description: 'Kullanici girdisi'
        required: false
        default: ''
      mode:
        description: 'Calisma modu (once veya cyclic)'
        required: false
        default: 'once'
      run_tag:
        description: 'Eslesme etiketi'
        required: false
        default: ''

jobs:
  execute-command:
    runs-on: ubuntu-latest
    steps:
      - name: Depoyu hazirla
        uses: actions/checkout@v4

$runBlock

      - name: Ciktiyi dogrula
        run: |
          if [ ! -f "result.json" ]; then
            echo '{"status":"ok","title":"$displayName","summary":"Komut tamamlandi ancak ozel result.json uretilmedi.","details":{}}' > result.json
          fi

      - name: Sonucu yukle
        uses: actions/upload-artifact@v4
        with:
          name: $artifactName
          path: $resultFileName
          retention-days: 1
''';
  }

  Future<void> dispatchWorkflow({
    required RepoProfile profile,
    required String workflowFile,
    required String userInput,
    required String mode,
    required String runTag,
  }) async {
    final resp = await http
        .post(
          _api(profile, '/actions/workflows/$workflowFile/dispatches'),
          headers: {
            ..._headers(profile),
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'ref': profile.branch,
            'inputs': {
              'user_input': userInput,
              'mode': mode,
              'run_tag': runTag,
            },
          }),
        )
        .timeout(const Duration(seconds: 20));

    if (resp.statusCode != 204 && resp.statusCode != 200) {
      throw Exception('Emir gonderilemedi (${resp.statusCode}): ${_shortErr(resp.body)}');
    }
  }

  Future<int?> findRecentRunId({
    required RepoProfile profile,
    required String workflowFile,
    required DateTime triggeredAfterUtc,
  }) async {
    final resp = await http
        .get(
          _api(profile, '/actions/workflows/$workflowFile/runs?event=workflow_dispatch&per_page=5'),
          headers: _headers(profile),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return null;

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final runs = data['workflow_runs'] as List<dynamic>? ?? [];
    for (final r in runs) {
      final m = r as Map<String, dynamic>;
      final createdStr = m['created_at'] as String?;
      if (createdStr == null) continue;
      final created = DateTime.tryParse(createdStr)?.toUtc();
      if (created != null &&
          created.isAfter(triggeredAfterUtc.subtract(const Duration(seconds: 15)))) {
        return (m['id'] as num).toInt();
      }
    }
    return null;
  }

  Future<RunProgressSnapshot> getRunProgress({
    required RepoProfile profile,
    required int runId,
  }) async {
    final runResp = await http
        .get(_api(profile, '/actions/runs/$runId'), headers: _headers(profile))
        .timeout(const Duration(seconds: 15));
    if (runResp.statusCode != 200) {
      throw Exception('Durum sorgulanamadi (${runResp.statusCode})');
    }
    final runData = jsonDecode(runResp.body) as Map<String, dynamic>;
    final status = runData['status'] as String? ?? 'queued';
    final conclusion = runData['conclusion'] as String?;
    final htmlUrl = runData['html_url'] as String? ?? '';

    if (status == 'completed') {
      return RunProgressSnapshot(
        status: status,
        conclusion: conclusion,
        progress: 1.0,
        currentStep: conclusion == 'success'
            ? 'Tamamlandi'
            : (conclusion == 'cancelled' ? 'Iptal edildi' : 'Hata ile bitti ($conclusion)'),
        htmlUrl: htmlUrl,
      );
    }

    double progress = status == 'queued' ? 0.08 : 0.18;
    String currentStep = status == 'queued' ? 'Sunucu sirasinda bekleniyor...' : 'Baslatiliyor...';

    final jobsResp = await http
        .get(_api(profile, '/actions/runs/$runId/jobs'), headers: _headers(profile))
        .timeout(const Duration(seconds: 15));
    if (jobsResp.statusCode == 200) {
      final jobsData = jsonDecode(jobsResp.body) as Map<String, dynamic>;
      final jobs = jobsData['jobs'] as List<dynamic>? ?? [];
      if (jobs.isNotEmpty) {
        final steps = (jobs.first as Map<String, dynamic>)['steps'] as List<dynamic>? ?? [];
        if (steps.isNotEmpty) {
          int done = 0;
          String? active;
          for (final s in steps) {
            final sm = s as Map<String, dynamic>;
            final st = sm['status'] as String? ?? '';
            if (st == 'completed') {
              done++;
            } else if (st == 'in_progress' && active == null) {
              active = sm['name'] as String?;
            }
          }
          progress = ((done + (active != null ? 0.5 : 0.0)) / steps.length).clamp(0.1, 0.95);
          currentStep = active ?? 'Adim $done / ${steps.length}';
        }
      }
    }

    return RunProgressSnapshot(
      status: status,
      conclusion: conclusion,
      progress: progress,
      currentStep: currentStep,
      htmlUrl: htmlUrl,
    );
  }

  Future<void> cancelRun({
    required RepoProfile profile,
    required int runId,
  }) async {
    await http
        .post(_api(profile, '/actions/runs/$runId/cancel'), headers: _headers(profile))
        .timeout(const Duration(seconds: 15));
  }

  Future<CommandOutputEntry> fetchResultArtifact({
    required RepoProfile profile,
    required int runId,
    required int cycleNumber,
    required String? conclusion,
  }) async {
    final nowStr = _formatTime(DateTime.now());
    if (conclusion != 'success') {
      return CommandOutputEntry(
        timestamp: nowStr,
        status: conclusion == 'cancelled' ? 'warning' : 'error',
        title: conclusion == 'cancelled' ? 'Islem Durduruldu' : 'Calistirma Hatasi',
        summary: 'GitHub Actions sonucu: ${conclusion ?? "bilinmiyor"}',
        cycleNumber: cycleNumber,
      );
    }

    final artResp = await http
        .get(_api(profile, '/actions/runs/$runId/artifacts'), headers: _headers(profile))
        .timeout(const Duration(seconds: 15));
    if (artResp.statusCode != 200) {
      return CommandOutputEntry(
        timestamp: nowStr,
        status: 'warning',
        title: 'Tamamlandi',
        summary: 'Islem basarili ancak cikti paketi okunamadi (${artResp.statusCode}).',
        cycleNumber: cycleNumber,
      );
    }

    final artData = jsonDecode(artResp.body) as Map<String, dynamic>;
    final artifacts = artData['artifacts'] as List<dynamic>? ?? [];
    Map<String, dynamic>? target;
    for (final a in artifacts) {
      final m = a as Map<String, dynamic>;
      if (m['name'] == artifactName) {
        target = m;
        break;
      }
    }
    target ??= artifacts.isNotEmpty ? artifacts.first as Map<String, dynamic> : null;

    if (target == null) {
      return CommandOutputEntry(
        timestamp: nowStr,
        status: 'ok',
        title: 'Islem Tamamlandi',
        summary: 'Komut basariyla calisti (ek cikti dosyasi uretilmedi).',
        cycleNumber: cycleNumber,
      );
    }

    final downloadUrl = target['archive_download_url'] as String;
    final zipBytes = await _downloadWithStripAuthRedirect(downloadUrl, profile);

    final archive = ZipDecoder().decodeBytes(zipBytes);
    for (final file in archive) {
      if (file.isFile && (file.name == resultFileName || file.name.endsWith('.json'))) {
        final content = utf8.decode(file.content as List<int>);
        final parsed = jsonDecode(content) as Map<String, dynamic>;
        final detailsObj = parsed['details'];
        String detailsText = '';
        if (detailsObj is Map) {
          detailsText = detailsObj.entries
              .map((e) => '${e.key}: ${e.value}')
              .join('\n');
        } else if (detailsObj is List) {
          detailsText = detailsObj.map((e) => '• $e').join('\n');
        } else if (detailsObj != null) {
          detailsText = detailsObj.toString();
        }
        return CommandOutputEntry(
          timestamp: (parsed['timestamp'] as String?) ?? nowStr,
          status: (parsed['status'] as String?) ?? 'ok',
          title: (parsed['title'] as String?) ?? 'Sonuc',
          summary: (parsed['summary'] as String?) ?? '',
          detailsText: detailsText,
          cycleNumber: cycleNumber,
        );
      }
    }

    return CommandOutputEntry(
      timestamp: nowStr,
      status: 'ok',
      title: 'Tamamlandi',
      summary: 'Cikti paketi indirildi ancak result.json bulunamadi.',
      cycleNumber: cycleNumber,
    );
  }

  Future<List<int>> _downloadWithStripAuthRedirect(
      String url, RepoProfile profile) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.followRedirects = false;
      _headers(profile).forEach((k, v) => req.headers.set(k, v));
      final resp = await req.close().timeout(const Duration(seconds: 30));

      if (resp.statusCode == 301 ||
          resp.statusCode == 302 ||
          resp.statusCode == 307) {
        final loc = resp.headers.value(HttpHeaders.locationHeader);
        if (loc == null) throw Exception('Yonlendirme adresi bos');
        final blobResp =
            await http.get(Uri.parse(loc)).timeout(const Duration(seconds: 45));
        if (blobResp.statusCode != 200) {
          throw Exception('Artifact indirilemedi (${blobResp.statusCode})');
        }
        return blobResp.bodyBytes;
      }

      if (resp.statusCode == 200) {
        final chunks = <int>[];
        await for (final c in resp) {
          chunks.addAll(c);
        }
        return chunks;
      }
      throw Exception('Artifact indirme hatasi (${resp.statusCode})');
    } finally {
      client.close();
    }
  }

  String _shortErr(String body) {
    try {
      final m = jsonDecode(body) as Map<String, dynamic>;
      return (m['message'] as String?) ?? body.substring(0, body.length.clamp(0, 120));
    } catch (_) {
      return body.substring(0, body.length.clamp(0, 120));
    }
  }

  String _formatTime(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }
}
