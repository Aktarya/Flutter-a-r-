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
    0xFF3F51B5, // Indigo
    0xFF00897B, // Teal
    0xFF1E88E5, // Blue
    0xFF8E24AA, // Purple
    0xFFE53935, // Red
    0xFFFB8C00, // Orange
    0xFF43A047, // Green
    0xFF546E7A, // BlueGrey
  ];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'profileId': profileId,
        'workflowFile': workflowFile,
        'mode': mode.name,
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
        buttonLabel: json['buttonLabel'] as String? ?? 'Calistir',
        stopButtonLabel: json['stopButtonLabel'] as String? ?? 'Durdur',
        inputHint: json['inputHint'] as String? ?? 'Girdi yazin veya yapistirin...',
        cycleIntervalSeconds: (json['cycleIntervalSeconds'] as num?)?.toInt() ?? 15,
        colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFF3F51B5,
        iconKey: json['iconKey'] as String? ?? 'terminal',
      );
}

class CommandOutputEntry {
  final String timestamp;
  final String status; // ok, warning, error
  final String title;
  final String summary;
  final String detailsText;
  final int cycleNumber;

  const CommandOutputEntry({
    required this.timestamp,
    required this.status,
    required this.title,
    required this.summary,
    this.detailsText = '',
    this.cycleNumber = 1,
  });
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
