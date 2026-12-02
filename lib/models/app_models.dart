import 'package:flutter/material.dart';

enum CommandMode {
  oneShot,
  cyclic,
  oneShotInput,
  cyclicInput;

  bool get isCyclic => this == CommandMode.cyclic || this == CommandMode.cyclicInput;
  bool get requiresInput => this == CommandMode.oneShotInput || this == CommandMode.cyclicInput;

  String get displayName {
    switch (this) {
      case CommandMode.oneShot:
        return 'Calistir (Girdisiz)';
      case CommandMode.cyclic:
        return 'Dongusel (Girdisiz)';
      case CommandMode.oneShotInput:
        return 'Girdili Calistir';
      case CommandMode.cyclicInput:
        return 'Girdili Dongusel';
    }
  }

  String get shortLabel {
    switch (this) {
      case CommandMode.oneShot:
        return 'Tek Sefer';
      case CommandMode.cyclic:
        return 'Dongusel';
      case CommandMode.oneShotInput:
        return 'Girdili';
      case CommandMode.cyclicInput:
        return 'Girdili Dongu';
    }
  }

  String get protocolMode => isCyclic ? 'cyclic' : 'once';

  static CommandMode fromString(String? value) {
    return CommandMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => CommandMode.oneShot,
    );
  }
}

enum CyclicNotificationPolicy {
  everyCycle,
  onlyWhenFlagged;

  String get label {
    switch (this) {
      case CyclicNotificationPolicy.everyCycle:
        return 'Her tur bitince bildir (Varsayilan)';
      case CyclicNotificationPolicy.onlyWhenFlagged:
        return 'Sadece YAML notify:true derse bildir (Tarama modu)';
    }
  }

  String get shortLabel {
    switch (this) {
      case CyclicNotificationPolicy.everyCycle:
        return 'Her turda bildirim';
      case CyclicNotificationPolicy.onlyWhenFlagged:
        return 'Akilli bildirim (notify:true)';
    }
  }

  static CyclicNotificationPolicy fromString(String? value) {
    return CyclicNotificationPolicy.values.firstWhere(
      (e) => e.name == value,
      orElse: () => CyclicNotificationPolicy.everyCycle,
    );
  }
}

class RepoProfile {
  final String id;
  final String name;
  final String owner;
  final String repo;
  final String branch;
  final String token;

  const RepoProfile({
    required this.id,
    required this.name,
    required this.owner,
    required this.repo,
    this.branch = 'main',
    required this.token,
  });

  String get fullName => '$owner/$repo';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'owner': owner,
        'repo': repo,
        'branch': branch,
        'token': token,
      };

  factory RepoProfile.fromJson(Map<String, dynamic> json) => RepoProfile(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Depo',
        owner: json['owner'] as String? ?? '',
        repo: json['repo'] as String? ?? '',
        branch: json['branch'] as String? ?? 'main',
        token: json['token'] as String? ?? '',
      );
}

class CommandItem {
  final String id;
  final String title;
  final String description;
  final String profileId;
  final String workflowFile;
  final CommandMode mode;
  final CyclicNotificationPolicy cyclicNotificationPolicy;
  final String buttonLabel;
  final String stopButtonLabel;
  final String inputHint;
  final int cycleIntervalSeconds;
  final int colorValue;
  final String iconKey;

  const CommandItem({
    required this.id,
    required this.title,
    this.description = '',
    required this.profileId,
    required this.workflowFile,
    required this.mode,
    this.cyclicNotificationPolicy = CyclicNotificationPolicy.everyCycle,
    this.buttonLabel = 'Calistir',
    this.stopButtonLabel = 'Durdur',
    this.inputHint = 'Girdi yazin veya yapistirin...',
    this.cycleIntervalSeconds = 15,
    this.colorValue = 0xFF3F51B5,
    this.iconKey = 'terminal',
  });

  Color get color => Color(colorValue);
  IconData get iconData => iconForKey(iconKey);

  static IconData iconForKey(String key) {
    switch (key) {
      case 'bolt':
        return Icons.bolt;
      case 'sync':
        return Icons.sync;
      case 'radar':
        return Icons.radar;
      case 'rocket':
        return Icons.rocket_launch;
      case 'code':
        return Icons.code;
      case 'globe':
        return Icons.public;
      case 'shield':
        return Icons.security;
      case 'terminal':
      default:
        return Icons.terminal;
    }
  }

  static const List<String> availableIconKeys = [
    'terminal',
    'bolt',
    'sync',
    'radar',
    'rocket',
    'code',
    'globe',
    'shield',
  ];

  static const List<int> availableColors = [
    0xFF3F51B5,
    0xFF00897B,
    0xFF1E88E5,
    0xFF8E24AA,
    0xFFE53935,
    0xFFFB8C00,
    0xFF43A047,
    0xFF546E7A,
  ];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'profileId': profileId,
        'workflowFile': workflowFile,
        'mode': mode.name,
        'cyclicNotificationPolicy': cyclicNotificationPolicy.name,
        'buttonLabel': buttonLabel,
        'stopButtonLabel': stopButtonLabel,
        'inputHint': inputHint,
        'cycleIntervalSeconds': cycleIntervalSeconds,
        'colorValue': colorValue,
        'iconKey': iconKey,
      };

  factory CommandItem.fromJson(Map<String, dynamic> json) => CommandItem(
        id: json['id'] as String,
        title: json['title'] as String? ?? 'Komut',
        description: json['description'] as String? ?? '',
        profileId: json['profileId'] as String? ?? '',
        workflowFile: json['workflowFile'] as String? ?? '',
        mode: CommandMode.fromString(json['mode'] as String?),
        cyclicNotificationPolicy: CyclicNotificationPolicy.fromString(
          json['cyclicNotificationPolicy'] as String?,
        ),
        buttonLabel: json['buttonLabel'] as String? ?? 'Calistir',
        stopButtonLabel: json['stopButtonLabel'] as String? ?? 'Durdur',
        inputHint: json['inputHint'] as String? ?? 'Girdi yazin veya yapistirin...',
        cycleIntervalSeconds: (json['cycleIntervalSeconds'] as num?)?.toInt() ?? 15,
        colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFF3F51B5,
        iconKey: json['iconKey'] as String? ?? 'terminal',
      );
}

class OutputFileAttachment {
  final String fileName;
  final String localPath;
  final int sizeBytes;

  const OutputFileAttachment({
    required this.fileName,
    required this.localPath,
    required this.sizeBytes,
  });

  bool get isImage {
    final l = fileName.toLowerCase();
    return l.endsWith('.png') ||
        l.endsWith('.jpg') ||
        l.endsWith('.jpeg') ||
        l.endsWith('.webp') ||
        l.endsWith('.gif');
  }

  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Map<String, dynamic> toJson() => {
        'fileName': fileName,
        'localPath': localPath,
        'sizeBytes': sizeBytes,
      };

  factory OutputFileAttachment.fromJson(Map<String, dynamic> json) =>
      OutputFileAttachment(
        fileName: json['fileName'] as String? ?? 'dosya',
        localPath: json['localPath'] as String? ?? '',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      );
}

class OutputDownloadLink {
  final String label;
  final String url;

  const OutputDownloadLink({required this.label, required this.url});

  Map<String, dynamic> toJson() => {'label': label, 'url': url};

  factory OutputDownloadLink.fromJson(Map<String, dynamic> json) =>
      OutputDownloadLink(
        label: json['label'] as String? ?? 'Dosyayi Indir',
        url: json['url'] as String? ?? '',
      );
}

class CommandOutputEntry {
  final String id;
  final String timestamp;
  final String status;
  final String title;
  final String summary;
  final String detailsText;
  final int cycleNumber;
  final bool notifyFlag;
  final String notifyMessage;
  final List<OutputFileAttachment> attachments;
  final List<OutputDownloadLink> downloadLinks;

  const CommandOutputEntry({
    required this.id,
    required this.timestamp,
    required this.status,
    required this.title,
    required this.summary,
    this.detailsText = '',
    this.cycleNumber = 1,
    this.notifyFlag = false,
    this.notifyMessage = '',
    this.attachments = const [],
    this.downloadLinks = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp,
        'status': status,
        'title': title,
        'summary': summary,
        'detailsText': detailsText,
        'cycleNumber': cycleNumber,
        'notifyFlag': notifyFlag,
        'notifyMessage': notifyMessage,
        'attachments': attachments.map((e) => e.toJson()).toList(),
        'downloadLinks': downloadLinks.map((e) => e.toJson()).toList(),
      };

  factory CommandOutputEntry.fromJson(Map<String, dynamic> json) =>
      CommandOutputEntry(
        id: json['id'] as String? ?? DateTime.now().millisecondsSinceEpoch.toString(),
        timestamp: json['timestamp'] as String? ?? '',
        status: json['status'] as String? ?? 'ok',
        title: json['title'] as String? ?? 'Sonuc',
        summary: json['summary'] as String? ?? '',
        detailsText: json['detailsText'] as String? ?? '',
        cycleNumber: (json['cycleNumber'] as num?)?.toInt() ?? 1,
        notifyFlag: json['notifyFlag'] as bool? ?? false,
        notifyMessage: json['notifyMessage'] as String? ?? '',
        attachments: (json['attachments'] as List<dynamic>? ?? [])
            .map((e) => OutputFileAttachment.fromJson(e as Map<String, dynamic>))
            .toList(),
        downloadLinks: (json['downloadLinks'] as List<dynamic>? ?? [])
            .map((e) => OutputDownloadLink.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class RemoteWorkflowInfo {
  final int id;
  final String name;
  final String path;
  final String state;

  const RemoteWorkflowInfo({
    required this.id,
    required this.name,
    required this.path,
    required this.state,
  });

  String get fileName => path.split('/').last;
}
