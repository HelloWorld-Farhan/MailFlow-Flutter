import 'dart:convert';

class ScheduledEmail {
  final String id;
  final String senderEmail;
  final String type;
  final List<String> recipients;
  final String subject;
  final String body;
  final String scheduledDate;
  final String scheduledTime;
  final String status;
  final String? scheduleName;
  final int sentCount;
  final int dailyLimit;
  final String? lastSentDate;
  final String? createdAt;
  final String? pdfName;
  // Per-recipient statuses: 'sent', 'failed', 'inProcess', 'pending'
  final Map<String, String> recipientStatuses;
  // Per-recipient exact sent timestamp (local time; blank until sent)
  final Map<String, DateTime> recipientSendTimes;
  // Per-recipient scheduled wall-clock timestamp (for per-day quota calculation)
  final Map<String, DateTime> scheduledSendTimes;

  // ── Merge / Queue fields ──────────────────────────────────────────────
  /// True if this schedule was created by merging two PDF schedules
  final bool isMerged;
  /// IDs of the source PDF schedules that were merged into this one
  final List<String> mergedSourceIds;
  /// sourceId → daily email allocation count (proportional split)
  final Map<String, int> mergeContributions;
  /// sourceId → display name of source schedule
  final Map<String, String> mergeSourceNames;
  /// ID of the PDF schedule this one waits for (Queue After mode)
  final String? queuedAfter;
  
  /// True if the user manually resumed this schedule during a weekend, bypassing the auto-pause
  final bool forceWeekend;

  /// Delay in minutes between each individual email send (anti-spam)
  /// 0 = no delay (send immediately), 1-5 = wait X minutes between each email
  final int delayMinutes;

  /// Epoch timestamp of last status update (used by watchdog)
  final int lastUpdateEpoch;

  /// Next pending email's scheduled wall-clock timestamp (local time), if any.
  final DateTime? nextSendAt;

  /// Exact local timestamp when the campaign finished sending.
  final DateTime? completedAt;

  /// Optional unique template names bound to this schedule for dynamic updates.
  final String? subjectTemplateName;
  final String? bodyTemplateName;

  /// Optional timestamp string recording when this schedule was resent.
  final String? resentAt;

  ScheduledEmail({
    required this.id,
    required this.senderEmail,
    required this.type,
    required this.recipients,
    required this.subject,
    required this.body,
    required this.scheduledDate,
    required this.scheduledTime,
    this.status = 'Scheduled',
    this.scheduleName,
    this.sentCount = 0,
    this.dailyLimit = 0,
    this.lastSentDate,
    this.createdAt,
    this.pdfName,
    Map<String, String>? recipientStatuses,
    Map<String, DateTime>? recipientSendTimes,
    Map<String, DateTime>? scheduledSendTimes,
    this.isMerged = false,
    List<String>? mergedSourceIds,
    Map<String, int>? mergeContributions,
    Map<String, String>? mergeSourceNames,
    this.queuedAfter,
    this.forceWeekend = false,
    this.delayMinutes = 0,
    int? lastUpdateEpoch,
    this.nextSendAt,
    this.completedAt,
    this.subjectTemplateName,
    this.bodyTemplateName,
    this.resentAt,
  })  : recipientStatuses = recipientStatuses ?? {},
        recipientSendTimes = recipientSendTimes ?? {},
        scheduledSendTimes = scheduledSendTimes ?? {},
        mergedSourceIds = mergedSourceIds ?? [],
        mergeContributions = mergeContributions ?? {},
        mergeSourceNames = mergeSourceNames ?? {},
        lastUpdateEpoch = lastUpdateEpoch ?? DateTime.now().millisecondsSinceEpoch;

  ScheduledEmail copyWith({
    String? id,
    String? senderEmail,
    String? type,
    List<String>? recipients,
    String? subject,
    String? body,
    String? scheduledDate,
    String? scheduledTime,
    String? status,
    String? scheduleName,
    int? sentCount,
    int? dailyLimit,
    String? lastSentDate,
    String? createdAt,
    String? pdfName,
    Map<String, String>? recipientStatuses,
    Map<String, DateTime>? recipientSendTimes,
    Map<String, DateTime>? scheduledSendTimes,
    bool? isMerged,
    List<String>? mergedSourceIds,
    Map<String, int>? mergeContributions,
    Map<String, String>? mergeSourceNames,
    String? queuedAfter,
    bool clearQueuedAfter = false,
    bool? forceWeekend,
    int? delayMinutes,
    int? lastUpdateEpoch,
    bool autoUpdateEpoch = true,
    DateTime? nextSendAt,
    DateTime? completedAt,
    String? subjectTemplateName,
    String? bodyTemplateName,
    String? resentAt,
  }) {
    return ScheduledEmail(
      id: id ?? this.id,
      senderEmail: senderEmail ?? this.senderEmail,
      type: type ?? this.type,
      recipients: recipients ?? this.recipients,
      subject: subject ?? this.subject,
      body: body ?? this.body,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      scheduledTime: scheduledTime ?? this.scheduledTime,
      status: status ?? this.status,
      scheduleName: scheduleName ?? this.scheduleName,
      sentCount: sentCount ?? this.sentCount,
      dailyLimit: dailyLimit ?? this.dailyLimit,
      lastSentDate: lastSentDate ?? this.lastSentDate,
      createdAt: createdAt ?? this.createdAt,
      pdfName: pdfName ?? this.pdfName,
      recipientStatuses: recipientStatuses ?? this.recipientStatuses,
      recipientSendTimes: recipientSendTimes ?? this.recipientSendTimes,
      isMerged: isMerged ?? this.isMerged,
      mergedSourceIds: mergedSourceIds ?? this.mergedSourceIds,
      mergeContributions: mergeContributions ?? this.mergeContributions,
      mergeSourceNames: mergeSourceNames ?? this.mergeSourceNames,
      queuedAfter: clearQueuedAfter ? null : (queuedAfter ?? this.queuedAfter),
      forceWeekend: forceWeekend ?? this.forceWeekend,
      delayMinutes: delayMinutes ?? this.delayMinutes,
      lastUpdateEpoch: autoUpdateEpoch ? DateTime.now().millisecondsSinceEpoch : (lastUpdateEpoch ?? this.lastUpdateEpoch),
      nextSendAt: nextSendAt ?? this.nextSendAt,
      completedAt: completedAt ?? this.completedAt,
      subjectTemplateName: subjectTemplateName ?? this.subjectTemplateName,
      bodyTemplateName: bodyTemplateName ?? this.bodyTemplateName,
      resentAt: resentAt ?? this.resentAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'senderEmail': senderEmail,
      'type': type,
      'recipients': recipients,
      'subject': subject,
      'body': body,
      'scheduledDate': scheduledDate,
      'scheduledTime': scheduledTime,
      'status': status,
      'scheduleName': scheduleName,
      'sentCount': sentCount,
      'dailyLimit': dailyLimit,
      'lastSentDate': lastSentDate,
      'createdAt': createdAt,
      'pdfName': pdfName,
      'recipientStatuses': recipientStatuses,
      'recipientSendTimes': recipientSendTimes.map((k, v) => MapEntry(k, v.toIso8601String())),
      'isMerged': isMerged,
      'mergedSourceIds': mergedSourceIds,
      'mergeContributions': mergeContributions,
      'mergeSourceNames': mergeSourceNames,
      'queuedAfter': queuedAfter,
      'forceWeekend': forceWeekend,
      'delayMinutes': delayMinutes,
      'lastUpdateEpoch': lastUpdateEpoch,
      'nextSendAt': nextSendAt?.toIso8601String(),
      'completedAt': completedAt?.toIso8601String(),
      'subjectTemplateName': subjectTemplateName,
      'bodyTemplateName': bodyTemplateName,
      'resentAt': resentAt,
    };
  }

  factory ScheduledEmail.fromMap(Map<String, dynamic> map) {
    final rawSendTimes = map['recipientSendTimes'];
    final parsedSendTimes = <String, DateTime>{};
    if (rawSendTimes is Map) {
      rawSendTimes.forEach((k, v) {
        final dt = DateTime.tryParse(v.toString())?.toLocal();
        if (dt != null) parsedSendTimes[k.toString()] = dt;
      });
    }
    return ScheduledEmail(
      id: map['id'],
      senderEmail: map['senderEmail'] ?? '',
      type: map['type'],
      recipients: List<String>.from(map['recipients']),
      subject: map['subject'] ?? '',
      body: map['body'] ?? '',
      scheduledDate: map['scheduledDate'],
      scheduledTime: map['scheduledTime'],
      status: map['status'] ?? 'Scheduled',
      scheduleName: map['scheduleName'],
      sentCount: map['sentCount'] ?? 0,
      dailyLimit: map['dailyLimit'] ?? 0,
      lastSentDate: map['lastSentDate'],
      createdAt: map['createdAt'],
      pdfName: map['pdfName'],
      recipientStatuses: map['recipientStatuses'] != null
          ? Map<String, String>.from(map['recipientStatuses'])
          : {},
      recipientSendTimes: parsedSendTimes,
      isMerged: map['isMerged'] ?? false,
      mergedSourceIds: map['mergedSourceIds'] != null
          ? List<String>.from(map['mergedSourceIds'])
          : [],
      mergeContributions: map['mergeContributions'] != null
          ? Map<String, int>.from(
              (map['mergeContributions'] as Map).map(
                (k, v) => MapEntry(k.toString(), (v as num).toInt()),
              ),
            )
          : {},
      mergeSourceNames: map['mergeSourceNames'] != null
          ? Map<String, String>.from(map['mergeSourceNames'])
          : {},
      queuedAfter: map['queuedAfter'],
      forceWeekend: map['forceWeekend'] ?? false,
      delayMinutes: map['delayMinutes'] ?? 0,
      lastUpdateEpoch: map['lastUpdateEpoch'],
      nextSendAt: map['nextSendAt'] != null ? DateTime.tryParse(map['nextSendAt'].toString())?.toLocal() : null,
      completedAt: map['completedAt'] != null ? DateTime.tryParse(map['completedAt'].toString())?.toLocal() : null,
      subjectTemplateName: map['subjectTemplateName']?.toString(),
      bodyTemplateName: map['bodyTemplateName']?.toString(),
      resentAt: map['resentAt']?.toString(),
    );
  }

  String toJson() => json.encode(toMap());

  factory ScheduledEmail.fromJson(String source) =>
      ScheduledEmail.fromMap(json.decode(source));
}
