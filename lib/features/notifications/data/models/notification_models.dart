import 'package:flutter/material.dart';
import '../../../../core/i18n/app_i18n.dart';
import '../../../../core/theme/web_theme/mobile_icon_slots.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum NotificationPriority {
  required,
  actionable,
  informational;

  static NotificationPriority fromString(String? val) {
    switch (val?.toLowerCase()) {
      case 'required':
        return NotificationPriority.required;
      case 'actionable':
        return NotificationPriority.actionable;
      case 'informational':
      default:
        return NotificationPriority.informational;
    }
  }

  String get label {
    switch (this) {
      case NotificationPriority.required:
        return 'models.notif.priority_mandatory'.tr();
      case NotificationPriority.actionable:
        return 'models.notif.priority_action'.tr();
      case NotificationPriority.informational:
        return 'models.notif.priority_info'.tr();
    }
  }

  Color get badgeColor {
    switch (this) {
      case NotificationPriority.required:
        return WebPalette.danger400Xef4444;
      case NotificationPriority.actionable:
        return WebPalette.warning500;
      case NotificationPriority.informational:
        return WebPalette.info400X3b82f6;
    }
  }

  Color get badgeBg {
    switch (this) {
      case NotificationPriority.required:
        return WebPalette.danger50Xfee2e2;
      case NotificationPriority.actionable:
        return WebPalette.primary100Xfef3c7;
      case NotificationPriority.informational:
        return WebPalette.neutral100Xeff6ff;
    }
  }
}

enum NotificationModule {
  identity,
  procedure,
  workspace,
  hrm,
  inventory,
  maintenance,
  correspondence,
  finance,
  calendar,
  mail,
  social,
  chat,

  /// Kinh doanh (CRM). Trước đây gộp vào [hrm].
  crm,

  /// Ứng dụng di động (cập nhật app...). Trước đây gộp vào [hrm].
  app;

  static NotificationModule fromString(String? val) {
    switch (val?.toLowerCase()) {
      case 'identity':
        return NotificationModule.identity;
      case 'procedure':
        return NotificationModule.procedure;
      case 'workspace':
        return NotificationModule.workspace;
      case 'inventory':
        return NotificationModule.inventory;
      case 'maintenance':
        return NotificationModule.maintenance;
      case 'correspondence':
      case 'letter':
        return NotificationModule.correspondence;
      case 'finance':
        return NotificationModule.finance;
      case 'calendar':
        return NotificationModule.calendar;
      case 'mail':
        return NotificationModule.mail;
      case 'social':
        return NotificationModule.social;
      case 'chat':
        return NotificationModule.chat;
      case 'crm':
        return NotificationModule.crm;
      case 'app':
        return NotificationModule.app;
      case 'hrm':
      default:
        return NotificationModule.hrm;
    }
  }

  String get displayName {
    switch (this) {
      case NotificationModule.hrm:
        return 'models.notif.cat_hrm'.tr();
      case NotificationModule.procedure:
        return 'models.notif.cat_procedure'.tr();
      case NotificationModule.workspace:
        return 'models.notif.cat_workspace'.tr();
      case NotificationModule.maintenance:
        return 'models.notif.cat_maintenance'.tr();
      case NotificationModule.inventory:
        return 'models.notif.cat_inventory'.tr();
      case NotificationModule.identity:
        return 'models.notif.cat_security'.tr();
      case NotificationModule.correspondence:
        return 'models.notif.cat_correspondence'.tr();
      case NotificationModule.finance:
        return 'models.notif.cat_finance'.tr();
      case NotificationModule.calendar:
        return 'Lịch biểu';
      case NotificationModule.mail:
        return 'Mail';
      case NotificationModule.social:
        return 'Mạng nội bộ';
      case NotificationModule.chat:
        return 'Trò chuyện';
      case NotificationModule.crm:
        return 'Kinh doanh';
      case NotificationModule.app:
        return 'Ứng dụng di động';
    }
  }

  IconData get icon {
    switch (this) {
      case NotificationModule.hrm:
        return LucideIcons.users;
      case NotificationModule.procedure:
        return LucideIcons.network;
      case NotificationModule.workspace:
        return LucideIcons.layoutDashboard;
      case NotificationModule.maintenance:
        return LucideIcons.wrench;
      case NotificationModule.inventory:
        return LucideIcons.package;
      case NotificationModule.identity:
        return LucideIcons.shield;
      case NotificationModule.correspondence:
        return LucideIcons.mailOpen;
      case NotificationModule.finance:
        return LucideIcons.wallet;
      case NotificationModule.calendar:
        return LucideIcons.calendarDays;
      case NotificationModule.mail:
        return LucideIcons.mail;
      case NotificationModule.social:
        return LucideIcons.messagesSquare;
      case NotificationModule.chat:
        return LucideIcons.messageCircle;
      case NotificationModule.crm:
        return LucideIcons.handshake;
      case NotificationModule.app:
        return LucideIcons.smartphone;
    }
  }

  /// Vị trí icon web của nhóm thông báo (Super admin → Vị trí sử dụng icon); chưa gán thì vẽ [icon].
  String get slot {
    switch (this) {
      case NotificationModule.hrm:
        return MobileIconSlots.notificationHrm;
      case NotificationModule.procedure:
        return MobileIconSlots.notificationProcedure;
      case NotificationModule.workspace:
        return MobileIconSlots.notificationWorkspace;
      case NotificationModule.maintenance:
        return MobileIconSlots.notificationMaintenance;
      case NotificationModule.inventory:
        return MobileIconSlots.notificationInventory;
      case NotificationModule.identity:
        return MobileIconSlots.notificationIdentity;
      case NotificationModule.correspondence:
        return MobileIconSlots.moduleCorrespondence;
      case NotificationModule.finance:
        return MobileIconSlots.notificationFinance;
      case NotificationModule.calendar:
        return MobileIconSlots.moduleCalendar;
      case NotificationModule.mail:
        return MobileIconSlots.moduleMail;
      case NotificationModule.social:
        return MobileIconSlots.notificationSocial;
      case NotificationModule.chat:
        return MobileIconSlots.moduleChat;
      case NotificationModule.crm:
        return MobileIconSlots.notificationCrm;
      case NotificationModule.app:
        return MobileIconSlots.notificationApp;
    }
  }

  Color get color {
    switch (this) {
      case NotificationModule.hrm:
        return WebPalette.info700X0284c7;
      case NotificationModule.procedure:
        return const Color(0xFF8B5CF6);
      case NotificationModule.workspace:
        return WebPalette.info800X0d9488;
      case NotificationModule.maintenance:
        return WebPalette.warning600Xd97706;
      case NotificationModule.inventory:
        return WebPalette.success600X059669;
      case NotificationModule.identity:
        return WebPalette.danger500;
      case NotificationModule.correspondence:
        return WebPalette.info500;
      case NotificationModule.finance:
        return const Color(0xFF7C3AED);
      case NotificationModule.calendar:
        return WebPalette.info600X0ea5e9;
      case NotificationModule.mail:
        return WebPalette.info500;
      case NotificationModule.social:
        return const Color(0xFFEC4899);
      case NotificationModule.chat:
        return WebPalette.info500;
      case NotificationModule.crm:
      case NotificationModule.app:
        return WebPalette.neutral700;
    }
  }
}

class NotificationRecord {
  final String id;
  final NotificationModule module;

  /// Phân hệ đúng như máy chủ trả (`crm`, `identity`...); [module] gộp phân hệ lạ vào `hrm`.
  final String? rawModule;
  final String category;
  final NotificationPriority priority;
  final String title;
  final String body;
  final String? deepLink;
  final String sourceType;
  final String sourceId;
  final int aggregateCount;
  final String? readAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int sequence;

  bool get isRead => readAt != null && readAt!.isNotEmpty;

  NotificationRecord({
    required this.id,
    required this.module,
    this.rawModule,
    required this.category,
    required this.priority,
    required this.title,
    required this.body,
    this.deepLink,
    required this.sourceType,
    required this.sourceId,
    this.aggregateCount = 1,
    this.readAt,
    required this.createdAt,
    required this.updatedAt,
    this.sequence = 0,
  });

  factory NotificationRecord.fromJson(Map<String, dynamic> json) {
    String extractedSourceId = json['source_id']?.toString() ??
        json['sourceId']?.toString() ??
        json['target_id']?.toString() ??
        json['targetId']?.toString() ??
        json['resource_id']?.toString() ??
        json['resourceId']?.toString() ??
        json['entity_id']?.toString() ??
        json['entityId']?.toString() ??
        json['record_id']?.toString() ??
        json['recordId']?.toString() ??
        json['request_id']?.toString() ??
        json['requestId']?.toString() ??
        '';

    final dLink = json['deep_link']?.toString() ?? json['deepLink']?.toString();

    final meta = json['metadata'] ?? json['payload'] ?? json['data'];
    if (meta is Map) {
      final metaLetterId = (meta['letterId'] ?? meta['letter_id'])?.toString();
      if (metaLetterId != null && metaLetterId.isNotEmpty) {
        extractedSourceId = metaLetterId;
      }
    }

    if (extractedSourceId.isEmpty) {
      if (meta is Map) {
        extractedSourceId = (meta['id'] ??
            meta['source_id'] ??
            meta['sourceId'] ??
            meta['target_id'] ??
            meta['targetId'] ??
            meta['request_id'] ??
            meta['requestId'] ??
            meta['record_id'] ??
            meta['recordId'])?.toString() ?? '';
      }
    }

    if (extractedSourceId.contains(':') &&
        (json['module']?.toString().toLowerCase() == 'correspondence' ||
            json['sourceType']?.toString().contains('correspondence') == true ||
            json['source_type']?.toString().contains('correspondence') == true)) {
      extractedSourceId = extractedSourceId.split(':').first;
    }

    if (extractedSourceId.isEmpty && dLink != null && dLink.isNotEmpty) {
      if (dLink.contains('#letters/')) {
        final match = RegExp(r'#letters/([a-zA-Z0-9_\-]+)').firstMatch(dLink);
        if (match != null) {
          extractedSourceId = match.group(1) ?? '';
        }
      }
      if (extractedSourceId.isEmpty) {
        final segments = dLink.split('/').where((s) => s.isNotEmpty).toList();
        if (segments.isNotEmpty) {
          final last = segments.last;
          if (!['requests', 'approvals', 'hrm', 'overview', 'details', 'correspondence'].contains(last.toLowerCase())) {
            extractedSourceId = last;
          }
        }
      }
    }

    DateTime parseDt(dynamic raw) {
      if (raw == null) return DateTime.now();
      if (raw is DateTime) return raw.toLocal();
      final s = raw.toString().trim();
      if (s.isEmpty) return DateTime.now();
      try {
        final dt = DateTime.tryParse(s);
        if (dt != null) {
          return dt.toLocal();
        }
      } catch (_) {}
      return DateTime.now();
    }

    return NotificationRecord(
      id: json['id']?.toString() ?? '',
      module: NotificationModule.fromString(json['module']?.toString()),
      rawModule: json['module']?.toString(),
      category: json['category']?.toString() ?? 'general',
      priority: NotificationPriority.fromString(json['priority']?.toString()),
      title: json['title']?.toString() ?? 'models.notif.default_title'.tr(),
      body: json['body']?.toString() ?? '',
      deepLink: dLink,
      sourceType: json['source_type']?.toString() ?? json['sourceType']?.toString() ?? 'system',
      sourceId: extractedSourceId,
      aggregateCount: (json['aggregate_count'] ?? json['aggregateCount'] as num?)?.toInt() ?? 1,
      readAt: json['read_at']?.toString() ?? json['readAt']?.toString(),
      createdAt: parseDt(json['createdAt'] ?? json['created_at'] ?? json['occurredAt'] ?? json['occurred_at'] ?? json['timestamp']),
      updatedAt: parseDt(json['updatedAt'] ?? json['updated_at'] ?? json['createdAt'] ?? json['created_at']),
      sequence: (json['sequence'] as num?)?.toInt() ?? 0,
    );
  }

  String get categoryVietnamese => formatCategoryLabel(category);

  /// Thông báo hệ thống do quản trị nền tảng gửi (bảo trì, nghỉ lễ): nhóm `identity`, loại `system`.
  bool get isSystemAnnouncement => module == NotificationModule.identity && category == 'system';

  /// Nhãn nhóm hiện trên thẻ thông báo: thông báo hệ thống ghi "Hệ thống" thay cho "Bảo mật & Tài khoản".
  String get moduleLabel => isSystemAnnouncement ? 'models.notif.cat_system'.tr() : module.displayName;

  /// Vị trí icon của thẻ (thông báo hệ thống có vị trí riêng `notification.system`).
  String get iconSlot => isSystemAnnouncement ? MobileIconSlots.notificationSystem : module.slot;

  IconData get moduleIcon => isSystemAnnouncement ? LucideIcons.megaphone : module.icon;

  static String formatCategoryLabel(String category) {
    switch (category) {
      case 'system':
        return 'Thông báo hệ thống';
      case 'announcement':
        return 'Thông báo và bài cần đọc';
      case 'calendar':
        return 'Lịch';
      case 'mail':
        return 'Thư mới';
      case 'calendar-fleet':
        return 'Điều xe';
      case 'calendar-reminder':
        return 'Nhắc lịch';
      case 'meeting':
      case 'core.chat.meeting.invited':
        return 'Mời họp trực tuyến';
      case 'chat-reminder':
      case 'core.chat.reminder.due':
      case 'core_chat_reminder':
        return 'Nhắc hẹn trong chat';
      case 'workspace.chat.reminder.due':
      case 'workspace_chat_reminder':
        return 'Nhắc hẹn trao đổi công việc';
      case 'secondment':
      case 'hrm.secondment':
        return 'Điều động nhân viên';
      case 'dispatch':
        return 'Điều phối';
      case 'document':
        return 'Tài liệu';
      case 'entitlement':
        return 'Quyền sử dụng module';
      case 'group':
        return 'Nhóm thảo luận';
      case 'low-stock':
        return 'Tồn kho thấp';
      case 'moderation':
        return 'Kiểm duyệt nội dung';
      case 'payslip':
        return 'Phiếu lương';
      case 'project':
        return 'Dự án';
      case 'request-comment':
        return 'Trao đổi đơn từ';
      case 'request-status':
        return 'Trạng thái yêu cầu';
      case 'voucher-status':
        return 'Trạng thái phiếu';
      case 'reservation':
        return 'Giữ chỗ vật tư';
      case 'security':
        return 'Bảo mật';
      case 'sla':
        return 'SLA';
      case 'stocktake':
        return 'Kiểm kê';
      case 'wall-post':
      case 'social.wall.post.published':
      case 'wall_post':
      case 'social_wall_post':
        return 'Bài viết mới trên Tường công ty';
      case 'finance.voucher.unposted':
        return 'Huỷ ghi sổ phiếu tài chính';
      case 'procedure.instance.reopened':
        return 'Mở lại hồ sơ quy trình';
      case 'procedure.comment.deleted':
        return 'Xoá trao đổi quy trình';
      case 'procedure.approval.not_required':
        return 'Không cần duyệt nữa';
      case 'deadline':
      case 'procedure_task_deadline':
        return 'models.notif.type_deadline'.tr();
      case 'assignment':
        return 'models.notif.type_assignment'.tr();
      case 'approval':
        return 'models.notif.type_approval'.tr();
      case 'result':
        return 'models.notif.type_result'.tr();
      case 'mention':
        return 'models.notif.type_mention'.tr();
      case 'comment':
        return 'models.notif.type_comment'.tr();
      case 'hrm_approval_required':
      case 'leave_request_submitted':
      case 'request_submitted':
        return 'models.notif.type_leave_pending'.tr();
      case 'leave_request_approved':
      case 'request_approved':
      case 'hrm_request_approved':
      case 'request_status_changed':
        return 'models.notif.type_leave_approved'.tr();
      case 'leave_request_rejected':
      case 'request_rejected':
      case 'hrm_request_rejected':
        return 'models.notif.type_leave_rejected'.tr();
      case 'attendance_abnormal':
        return 'models.notif.type_attendance'.tr();
      case 'payroll_payslip_issued':
        return 'models.notif.type_payslip'.tr();
      case 'procedure_instance_assigned':
        return 'models.notif.type_procedure'.tr();
      case 'maintenance_incident_reported':
        return 'models.notif.type_incident'.tr();
      case 'inventory_stock_alert':
        return 'models.notif.type_stock'.tr();
      case 'session_expiring':
      case 'session_revoked':
        return 'models.notif.type_security'.tr();
      default:
        return 'models.notif.type_system'.tr();
    }
  }

  /// Định dạng thời gian cho thông báo gọn gàng 1 mốc, chống vỡ layout
  String get timeAgo {
    final now = DateTime.now();
    final local = createdAt.toLocal();
    final diff = now.difference(local);

    if (diff.isNegative || diff.inSeconds < 60) {
      return 'models.notif.just_now'.tr();
    }
    if (diff.inMinutes < 60) {
      return 'models.notif.minutes_ago'.tr(args: {'n': diff.inMinutes});
    }

    final isSameDay =
        local.year == now.year && local.month == now.month && local.day == now.day;
    if (isSameDay) {
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }

    final yesterday = now.subtract(const Duration(days: 1));
    final isYesterday =
        local.year == yesterday.year && local.month == yesterday.month && local.day == yesterday.day;
    if (isYesterday) {
      return 'Hôm qua';
    }

    if (diff.inDays < 7) {
      return 'models.notif.days_ago'.tr(args: {'n': diff.inDays});
    }

    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}';
  }
}

class NotificationGroup {
  final NotificationModule module;
  final String category;

  const NotificationGroup({
    required this.module,
    required this.category,
  });

  factory NotificationGroup.fromJson(Map<String, dynamic> json) {
    return NotificationGroup(
      module: NotificationModule.fromString(json['module']?.toString()),
      category: json['category']?.toString() ?? '',
    );
  }
}

class NotificationSummary {
  final int unreadCount;
  final int lastSequence;

  NotificationSummary({
    this.unreadCount = 0,
    this.lastSequence = 0,
  });

  factory NotificationSummary.fromJson(Map<String, dynamic> json) {
    return NotificationSummary(
      unreadCount: (json['unread_count'] ?? json['unreadCount'] as num?)?.toInt() ?? 0,
      lastSequence: (json['last_sequence'] ?? json['lastSequence'] as num?)?.toInt() ?? 0,
    );
  }
}

class NotificationPreference {
  final NotificationModule module;
  final String category;
  final NotificationPriority priority;
  final bool feedEnabled;
  final bool toastEnabled;

  NotificationPreference({
    required this.module,
    required this.category,
    required this.priority,
    this.feedEnabled = true,
    this.toastEnabled = true,
  });

  factory NotificationPreference.fromJson(Map<String, dynamic> json) {
    return NotificationPreference(
      module: NotificationModule.fromString(json['module']?.toString()),
      category: json['category']?.toString() ?? '',
      priority: NotificationPriority.fromString(json['priority']?.toString()),
      feedEnabled: json['feed_enabled'] ?? json['feedEnabled'] ?? true,
      toastEnabled: json['toast_enabled'] ?? json['toastEnabled'] ?? true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'module': module.name,
      'category': category,
      'priority': priority.name,
      'feed_enabled': feedEnabled,
      'toast_enabled': toastEnabled,
    };
  }
}
