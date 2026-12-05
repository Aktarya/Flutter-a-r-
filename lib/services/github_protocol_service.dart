import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/app_models.dart';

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
    return list
        .map((w) {
          final m = w as Map<String, dynamic>;
          return RemoteWorkflowInfo(
            id: (m['id'] as num).toInt(),
            name: m['name'] as String? ?? 'Workflow',
            path: m['path'] as String? ?? '',
            state: m['state'] as String? ?? 'active',
          );
        })
        .where((w) => w.path.endsWith('.yml') || w.path.endsWith('.yaml'))
        .toList();
  }

  /// Reads `# @cd-meta` supporting simplified `"inputs":["none","text","complex"]` as well as legacy `"modes":[...]`.
  Future<WorkflowCapabilities> fetchWorkflowCapabilities(
    RepoProfile profile,
    String workflowFile,
  ) async {
    final cleanName = workflowFile.trim().split('/').last;
    if (cleanName.isEmpty) return WorkflowCapabilities.allStandard();

    final resp = await http
        .get(
          _api(profile, '/contents/.github/workflows/$cleanName?ref=${profile.branch}'),
          headers: _headers(profile),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      return WorkflowCapabilities.allStandard();
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final encoded = (data['content'] as String? ?? '').replaceAll('\n', '');
    final yamlText = utf8.decode(base64Decode(encoded));

    for (final line in yamlText.split('\n').take(15)) {
      final trimmed = line.trim();
      if (trimmed.startsWith('# @cd-meta')) {
        final jsonPart = trimmed.substring('# @cd-meta'.length).trim();
        try {
          final meta = jsonDecode(jsonPart) as Map<String, dynamic>;
          final parsedModes = <CommandMode>{};

          // Simplified v2.2 format: "inputs": ["none", "text", "complex"]
          final rawInputs = meta['inputs'] as List<dynamic>?;
          if (rawInputs != null && rawInputs.isNotEmpty) {
            final inSet = rawInputs.map((e) => e.toString().toLowerCase()).toSet();
            if (inSet.contains('none')) {
              parsedModes.addAll([CommandMode.oneShot, CommandMode.cyclic, CommandMode.scheduled]);
            }
            if (inSet.contains('text')) {
              parsedModes.addAll([CommandMode.oneShotInput, CommandMode.cyclicInput, CommandMode.scheduled]);
            }
            if (inSet.contains('complex')) {
              parsedModes.addAll([CommandMode.complexInput, CommandMode.complexCyclic]);
            }
          } else {
            // Backward compatibility with legacy "modes": [...]
            final rawModes = meta['modes'] as List<dynamic>? ?? [];
            for (final m in rawModes) {
              final cm = CommandMode.fromString(m.toString());
              parsedModes.add(cm);
              if (cm == CommandMode.oneShot) {
                parsedModes.addAll([CommandMode.cyclic, CommandMode.scheduled]);
              } else if (cm == CommandMode.oneShotInput) {
                parsedModes.addAll([CommandMode.cyclicInput, CommandMode.scheduled]);
              } else if (cm == CommandMode.complexInput) {
                parsedModes.add(CommandMode.complexCyclic);
              }
            }
          }

          return WorkflowCapabilities(
            supportedModes: parsedModes.isEmpty
                ? WorkflowCapabilities.allStandard().supportedModes
                : parsedModes,
            acceptsFiles: parsedModes.contains(CommandMode.complexInput) || meta['accepts_files'] == true,
            interactive: meta['interactive'] == true,
            hasExplicitMeta: true,
            defaultButton: meta['default_button'] as String?,
            inputHint: meta['input_hint'] as String?,
          );
        } catch (_) {}
      }
    }

    final supportsFiles = yamlText.contains('input_files_json');
    final supportsInput = yamlText.contains('user_input');
    final supportsInteractive = yamlText.contains('session_id');
    final modes = <CommandMode>{CommandMode.oneShot, CommandMode.cyclic, CommandMode.scheduled};
    if (supportsInput) {
      modes.addAll([CommandMode.oneShotInput, CommandMode.cyclicInput]);
    }
    if (supportsFiles) {
      modes.addAll([CommandMode.complexInput, CommandMode.complexCyclic]);
    }
    return WorkflowCapabilities(
      supportedModes: modes,
      acceptsFiles: supportsFiles,
      interactive: supportsInteractive,
      hasExplicitMeta: false,
    );
  }

  Future<void> deployCommandWorkflow({
    required RepoProfile profile,
    required String workflowFileName,
    required String displayName,
    required String language,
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
          INPUT_FILES_JSON: \${{ github.event.inputs.input_files_json }}
          SESSION_ID: \${{ github.event.inputs.session_id }}
          ACTION_VALUE: \${{ github.event.inputs.action_value }}
        run: |
          mkdir -p out_bundle
          python3 - << 'PYEOF'
$indentedScript
          PYEOF'''
        : '''      - name: Komutu calistir (Bash)
        env:
          USER_INPUT: \${{ github.event.inputs.user_input }}
          RUN_MODE: \${{ github.event.inputs.mode }}
          RUN_TAG: \${{ github.event.inputs.run_tag }}
          INPUT_FILES_JSON: \${{ github.event.inputs.input_files_json }}
          SESSION_ID: \${{ github.event.inputs.session_id }}
          ACTION_VALUE: \${{ github.event.inputs.action_value }}
        run: |
          mkdir -p out_bundle
$indentedScript''';

    return '''# @cd-meta {"inputs":["none","text","complex"],"interactive":true}
name: $displayName

on:
  workflow_dispatch:
    inputs:
      user_input:
        description: 'Kullanici girdisi'
        required: false
        default: ''
      mode:
        description: 'Calisma modu'
        required: false
        default: 'once'
      run_tag:
        description: 'Eslesme etiketi'
        required: false
        default: ''
      input_files_json:
        description: 'Yuklenen dosya linkleri JSON'
        required: false
        default: ''
      session_id:
        description: 'Cok asamali oturum kimligi'
        required: false
        default: ''
      action_value:
        description: 'Secilen etkilesimli buton degeri'
        required: false
        default: ''

jobs:
  execute-command:
    runs-on: ubuntu-latest
    steps:
      - name: Depoyu hazirla
        uses: actions/checkout@v4

$runBlock

      - name: Cikti paketini hazirla
        run: |
          if [ -f "result.json" ]; then cp result.json out_bundle/result.json; fi
          if [ ! -f "out_bundle/result.json" ]; then
            echo '{"status":"ok","title":"$displayName","summary":"Komut tamamlandi.","details":{},"notify":true}' > out_bundle/result.json
          fi

      - name: Sonucu yukle
        uses: actions/upload-artifact@v4
        with:
          name: $artifactName
          path: out_bundle/
          retention-days: 1
''';
  }

  String _shortErr(String body) {
    try {
      final m = jsonDecode(body) as Map<String, dynamic>;
      return (m['message'] as String?) ?? body.substring(0, body.length.clamp(0, 120));
    } catch (_) {
      return body.substring(0, body.length.clamp(0, 120));
    }
  }
}
