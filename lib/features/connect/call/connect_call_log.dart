import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../call/domain/call_models.dart';

/// Một dòng nhật ký cuộc gọi của KHÁCH (tab "Cuộc gọi").
class ConnectCallLogEntry {
  const ConnectCallLogEntry({
    required this.callId,
    required this.tenantCode,
    required this.conversationId,
    required this.name,
    required this.businessName,
    required this.video,
    required this.outgoing,
    required this.answered,
    required this.at,
    this.durationSeconds = 0,
    this.endReason = '',
  });

  final String callId;
  final String tenantCode;
  final String conversationId;

  /// Nhân viên đã nói chuyện / đã gọi; thiếu thì tên doanh nghiệp.
  final String name;
  final String businessName;
  final bool video;
  final bool outgoing;
  final bool answered;
  final DateTime at;
  final int durationSeconds;
  final String endReason;

  bool get missed => !answered && !outgoing;

  Map<String, Object?> toJson() => {
    'callId': callId,
    'tenantCode': tenantCode,
    'conversationId': conversationId,
    'name': name,
    'businessName': businessName,
    'video': video,
    'outgoing': outgoing,
    'answered': answered,
    'at': at.toUtc().toIso8601String(),
    'durationSeconds': durationSeconds,
    'endReason': endReason,
  };

  static ConnectCallLogEntry? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['callId']?.toString() ?? '';
    final at = DateTime.tryParse(raw['at']?.toString() ?? '');
    if (id.isEmpty || at == null) return null;
    return ConnectCallLogEntry(
      callId: id,
      tenantCode: raw['tenantCode']?.toString() ?? '',
      conversationId: raw['conversationId']?.toString() ?? '',
      name: raw['name']?.toString() ?? '',
      businessName: raw['businessName']?.toString() ?? '',
      video: raw['video'] == true,
      outgoing: raw['outgoing'] == true,
      answered: raw['answered'] == true,
      at: at,
      durationSeconds: (raw['durationSeconds'] as num?)?.toInt() ?? 0,
      endReason: raw['endReason']?.toString() ?? '',
    );
  }

  /// Dòng nhật ký từ trạng thái cuộc gọi đã kết thúc (null nếu không phải cuộc gọi Connect hoặc chưa kết thúc).
  static ConnectCallLogEntry? fromEnded(CallState state, {required String tenantCode}) {
    final info = state.connect;
    if (info == null || !state.isEnded) return null;
    final answeredAt = DateTime.tryParse(state.answeredAt ?? '');
    final endedAt = DateTime.tryParse(state.endedAt ?? '') ?? DateTime.tryParse(state.startedAt) ?? DateTime.now();
    final answered = answeredAt != null;
    return ConnectCallLogEntry(
      callId: state.callId,
      tenantCode: info.tenantCode.isNotEmpty ? info.tenantCode : tenantCode,
      conversationId: info.conversationId,
      name: info.staffName.isNotEmpty ? info.staffName : info.businessName,
      businessName: info.businessName,
      video: state.media == CallMedia.video,
      outgoing: info.customerCalled,
      answered: answered,
      at: endedAt,
      durationSeconds: answered ? endedAt.difference(answeredAt).inSeconds.clamp(0, 86400) : 0,
      endReason: state.endReason ?? '',
    );
  }
}

/// Nhật ký cuộc gọi lưu TRÊN MÁY của khách (máy chủ chưa có API lịch sử cuộc gọi cho khách; thẻ cuộc gọi vẫn nằm trong từng hội thoại).
class ConnectCallLog {
  ConnectCallLog._();
  static final ConnectCallLog instance = ConnectCallLog._();

  static const String _key = 'connect_call_log_v1';
  static const int _max = 60;

  final ValueNotifier<List<ConnectCallLogEntry>> entries = ValueNotifier(const []);
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      final list = raw == null ? const [] : jsonDecode(raw);
      entries.value = [for (final e in list is List ? list : const []) ?ConnectCallLogEntry.tryParse(e)];
    } catch (e) {
      debugPrint('[ConnectCallLog] load failed: $e');
    }
  }

  Future<void> add(ConnectCallLogEntry entry) async {
    await load();
    final next = [entry, ...entries.value.where((e) => e.callId != entry.callId)];
    entries.value = next.length > _max ? next.sublist(0, _max) : next;
    await _save();
  }

  /// Bỏ nhật ký của doanh nghiệp đã rời / khi đăng xuất ([tenantCode] null = xoá hết).
  Future<void> clear({String? tenantCode}) async {
    await load();
    entries.value = tenantCode == null ? const [] : [for (final e in entries.value) if (e.tenantCode != tenantCode) e];
    await _save();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode([for (final e in entries.value) e.toJson()]));
    } catch (e) {
      debugPrint('[ConnectCallLog] save failed: $e');
    }
  }

  @visibleForTesting
  void resetForTest() {
    _loaded = false;
    entries.value = const [];
  }
}
