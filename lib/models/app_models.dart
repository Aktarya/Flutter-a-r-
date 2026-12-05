import 'package:flutter/material.dart';

enum CommandMode {
  oneShot,
  cyclic,
  oneShotInput,
  cyclicInput,
  complexInput,
  complexCyclic,
  scheduled;

  bool get isCyclic =>
      this == CommandMode.cyclic ||
      this == CommandMode.cyclicInput ||
      this == CommandMode.complexCyclic;

  bool get isScheduled => this == CommandMode.scheduled;

  bool get requiresInput =>
      this == CommandMode.oneShotInput ||
      this == CommandMode.cyclicInput ||
      this == CommandMode.complexInput ||
      this == CommandMode.complexCyclic;

  bool get requiresFiles =>
      this == CommandMode.complexInput || this == CommandMode.complexCyclic;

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
      case CommandMode.complexInput:
        return 'Karmasik Girdili (Dosya + Metin)';
      case CommandMode.complexCyclic:
        return 'Karmasik Dongusel (Dosya + Metin)';
      case CommandMode.scheduled:
        return 'Takvimsel (Alarm Modu)';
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
      case CommandMode.complexInput:
        return 'Dosyali';
      case CommandMode.complexCyclic:
        return 'Dosyali Dongu';
      case CommandMode.scheduled:
        return 'Takvimsel';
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

class CommandFolder {
  final String id;
  final String name;
  final int colorValue;

  const CommandFolder({
    required this.id,
    required this.name,
    this.colorValue = 0xFF3F51B5,
  });

  Color get color => Color(colorValue);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'colorValue': colorValue,
      };

  factory CommandFolder.fromJson(Map<String, dynamic> json) => CommandFolder(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Klasor',
        colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFF3F51B5,
      );
}

class WorkflowCapabilities {
  final Set<CommandMode> supportedModes;
  final bool acceptsFiles;
  final bool interactive;
  final bool hasExplicitMeta;
  final String? defaultButton;
  final String? inputHint;

  const WorkflowCapabilities({
    required this.supportedModes,
    this.acceptsFiles = false,
    this.interactive = false,
    this.hasExplicitMeta = false,
    this.defaultButton,
    this.inputHint,
  });

  static WorkflowCapabilities allStandard() => WorkflowCapabilities(
        supportedModes: {
          CommandMode.oneShot,
          CommandMode.cyclic,
          CommandMode.oneShotInput,
          CommandMode.cyclicInput,
          CommandMode.scheduled,
        },
      );
}

class PickedInputFile {
  final String fileName;
  final String localPath;
  final int sizeBytes;

  const PickedInputFile({
    required this.fileName,
    required this.localPath,
    required this.sizeBytes,
  });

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
}

class InteractiveButton {
  final String label;
  final String value;
  final String style;

  const InteractiveButton({
    required this.label,
    required this.value,
    this.style = 'primary',
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'value': value,
        'style': style,
      };

  factory InteractiveButton.fromJson(Map<String, dynamic> json) =>
      InteractiveButton(
        label: json['label'] as String? ?? 'Devam',
        value: json['value'] as String? ?? 'ok',
        style: json['style'] as String? ?? 'primary',
      );
}

class InteractiveNextStep {
  final String prompt;
  final String sessionId;
  final List<InteractiveButton> buttons;
  final bool allowTextInput;
  final bool allowFileInput;
  final String inputHint;
  final String? resolvedLabel;

  const InteractiveNextStep({
    required this.prompt,
    required this.sessionId,
    this.buttons = const [],
    this.allowTextInput = false,
    this.allowFileInput = false,
    this.inputHint = 'Ek metin veya not yazabilirsiniz...',
    this.resolvedLabel,
  });

  InteractiveNextStep copyWithResolved(String chosenLabel) => InteractiveNextStep(
        prompt: prompt,
        sessionId: sessionId,
        buttons: buttons,
        allowTextInput: allowTextInput,
        allowFileInput: allowFileInput,
        inputHint: inputHint,
        resolvedLabel: chosenLabel,
      );

  Map<String, dynamic> toJson() => {
        'prompt': prompt,
        'session_id': sessionId,
        'buttons': buttons.map((b) => b.toJson()).toList(),
        'allow_text_input': allowTextInput,
        'allow_file_input': allowFileInput,
        'input_hint': inputHint,
        if (resolvedLabel != null) 'resolved_label': resolvedLabel,
      };

  factory InteractiveNextStep.fromJson(Map<String, dynamic> json) =>
      InteractiveNextStep(
        prompt: json['prompt'] as String? ?? 'Devam etmek icin bir secim yapin:',
        sessionId: json['session_id'] as String? ?? '',
        buttons: (json['buttons'] as List<dynamic>? ?? [])
            .map((e) => InteractiveButton.fromJson(e as Map<String, dynamic>))
            .toList(),
        allowTextInput: json['allow_text_input'] == true,
        allowFileInput: json['allow_file_input'] == true,
        inputHint: json['input_hint'] as String? ?? 'Ek metin veya not yazabilirsiniz...',
        resolvedLabel: json['resolved_label'] as String?,
      );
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
  final String folderId;
  final bool scheduleEnabled;
  final int scheduleHour;
  final int scheduleMinute;
  final List<int> scheduleWeekdays;
  final String scheduleDefaultInput;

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
    this.folderId = '',
    this.scheduleEnabled = false,
    this.scheduleHour = 7,
    this.scheduleMinute = 0,
    this.scheduleWeekdays = const [1],
    this.scheduleDefaultInput = '',
  });

  CommandItem copyWithScheduleEnabled(bool enabled) => CommandItem(
        id: id,
        title: title,
        description: description,
        profileId: profileId,
        workflowFile: workflowFile,
        mode: mode,
        cyclicNotificationPolicy: cyclicNotificationPolicy,
        buttonLabel: buttonLabel,
        stopButtonLabel: stopButtonLabel,
        inputHint: inputHint,
        cycleIntervalSeconds: cycleIntervalSeconds,
        colorValue: colorValue,
        iconKey: iconKey,
        folderId: folderId,
        scheduleEnabled: enabled,
        scheduleHour: scheduleHour,
        scheduleMinute: scheduleMinute,
        scheduleWeekdays: scheduleWeekdays,
        scheduleDefaultInput: scheduleDefaultInput,
      );

  CommandItem copyWithFolder(String newFolderId) => CommandItem(
        id: id,
        title: title,
        description: description,
        profileId: profileId,
        workflowFile: workflowFile,
        mode: mode,
        cyclicNotificationPolicy: cyclicNotificationPolicy,
        buttonLabel: buttonLabel,
        stopButtonLabel: stopButtonLabel,
        inputHint: inputHint,
        cycleIntervalSeconds: cycleIntervalSeconds,
        colorValue: colorValue,
        iconKey: iconKey,
        folderId: newFolderId,
        scheduleEnabled: scheduleEnabled,
        scheduleHour: scheduleHour,
        scheduleMinute: scheduleMinute,
        scheduleWeekdays: scheduleWeekdays,
        scheduleDefaultInput: scheduleDefaultInput,
      );

  String get scheduleSummary {
    const names = {1: 'Pzt', 2: 'Sal', 3: 'Car', 4: 'Per', 5: 'Cum', 6: 'Cmt', 7: 'Paz'};
    final hh = scheduleHour.toString().padLeft(2, '0');
    final mm = scheduleMinute.toString().padLeft(2, '0');
    if (scheduleWeekdays.length == 7) return 'Her gun $hh:$mm';
    final dayStr = scheduleWeekdays.map((d) => names[d] ?? '').where((s) => s.isNotEmpty).join(', ');
    return '$dayStr • $hh:$mm';
  }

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
      case 'alarm':
        return Icons.alarm;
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
    'alarm',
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
        'folderId': folderId,
        'scheduleEnabled': scheduleEnabled,
        'scheduleHour': scheduleHour,
        'scheduleMinute': scheduleMinute,
        'scheduleWeekdays': scheduleWeekdays,
        'scheduleDefaultInput': scheduleDefaultInput,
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
        folderId: json['folderId'] as String? ?? '',
        scheduleEnabled: json['scheduleEnabled'] == true,
        scheduleHour: (json['scheduleHour'] as num?)?.toInt() ?? 7,
        scheduleMinute: (json['scheduleMinute'] as num?)?.toInt() ?? 0,
        scheduleWeekdays: (json['scheduleWeekdays'] as List<dynamic>? ?? [1])
            .map((e) => (e as num).toInt())
            .toList(),
        scheduleDefaultInput: json['scheduleDefaultInput'] as String? ?? '',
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
  final InteractiveNextStep? nextStep;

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
    this.nextStep,
  });

  CommandOutputEntry copyWithNextStep(InteractiveNextStep? updated) =>
      CommandOutputEntry(
        id: id,
        timestamp: timestamp,
        status: status,
        title: title,
        summary: summary,
        detailsText: detailsText,
        cycleNumber: cycleNumber,
        notifyFlag: notifyFlag,
        notifyMessage: notifyMessage,
        attachments: attachments,
        downloadLinks: downloadLinks,
        nextStep: updated,
      );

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
        if (nextStep != null) 'nextStep': nextStep!.toJson(),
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
        nextStep: json['nextStep'] is Map<String, dynamic>
            ? InteractiveNextStep.fromJson(json['nextStep'] as Map<String, dynamic>)
            : null,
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
