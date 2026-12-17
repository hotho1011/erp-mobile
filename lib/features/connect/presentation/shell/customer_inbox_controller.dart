import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/lifecycle/polling_controller.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_repositories.dart';

/// Một dòng trong danh sách "Tin nhắn" của khách: hội thoại + doanh nghiệp chứa nó.
class CustomerThread {
  const CustomerThread({required this.session, required this.conversation});
  final CustomerSession session;
  final ConnectConversation conversation;

  String get tenantCode => session.tenantCode;
  String get key => '${session.tenantCode}/${conversation.id}';

  /// Nhân viên đối diện (chat 1-1); nhóm: null.
  ConnectParticipant? get staff {
    if (conversation.isGroup) return null;
    for (final p in conversation.participants) {
      if (p.isStaff) return p;
    }
    for (final p in conversation.participants) {
      if (p.id != session.accountId) return p;
    }
    return null;
  }
}

/// Danh sách tin nhắn GỘP mọi doanh nghiệp trong ví của khách (Zalo-style): mỗi doanh nghiệp một repository/thẻ riêng, gộp lại sắp theo
/// ghim rồi thời gian. Lỗi của một doanh nghiệp không làm mất danh sách của doanh nghiệp khác.
class CustomerInboxController extends ChangeNotifier {
  CustomerInboxController({required this.wallet, required this.repositoryFor, this.pollInterval = const Duration(seconds: 45)});

  final List<CustomerSession> Function() wallet;
  final ConnectChatRepository Function(String tenantCode) repositoryFor;
  final Duration pollInterval;

  final Map<String, List<ConnectConversation>> _byTenant = {};
  final Map<String, StreamSubscription<ConnectEvent>> _subs = {};
  List<CustomerThread> _items = const [];
  bool _loading = true;
  bool _failed = false;
  PollingController? _poll;
  Timer? _debounce;
  bool _disposed = false;
  String _query = '';

  List<CustomerThread> get items => _items;
  bool get loading => _loading;
  bool get failed => _failed;
  String get query => _query;
  int get unreadTotal => _items.fold(0, (sum, t) => sum + t.conversation.unreadCount);

  /// Số chưa đọc theo doanh nghiệp (chấm trên mục "Doanh nghiệp" ở tab Tôi).
  Map<String, int> get unreadByTenant {
    final out = <String, int>{};
    for (final t in _items) {
      out[t.tenantCode] = (out[t.tenantCode] ?? 0) + t.conversation.unreadCount;
    }
    return out;
  }

  List<CustomerThread> get visible {
    final q = _query.toLowerCase();
    if (q.isEmpty) return _items;
    return [
      for (final t in _items)
        if (t.conversation.title.toLowerCase().contains(q) ||
            t.session.tenantName.toLowerCase().contains(q) ||
            (t.conversation.lastMessage?.body.toLowerCase().contains(q) ?? false))
          t,
    ];
  }

  void start() {
    _syncSubscriptions();
    _poll ??= PollingController(name: 'connect_customer_inbox', interval: pollInterval, onTick: () => reload(silent: true))..start();
    unawaited(reload());
  }

  /// Ví đổi (thêm / rời doanh nghiệp): nghe realtime đúng các doanh nghiệp còn lại, bỏ dữ liệu doanh nghiệp đã rời rồi tải lại.
  void walletChanged() {
    final codes = {for (final s in wallet()) s.tenantCode};
    _byTenant.removeWhere((k, _) => !codes.contains(k));
    _syncSubscriptions();
    _rebuild();
    unawaited(reload(silent: true));
  }

  void _syncSubscriptions() {
    final codes = {for (final s in wallet()) s.tenantCode};
    for (final k in _subs.keys.where((k) => !codes.contains(k)).toList()) {
      _subs.remove(k)?.cancel();
    }
    for (final code in codes) {
      _subs[code] ??= repositoryFor(code).events().listen((_) => _scheduleReload());
    }
  }

  void _scheduleReload() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => reload(silent: true));
  }

  Future<void> reload({bool silent = false}) async {
    final sessions = wallet();
    if (!silent) {
      _loading = _items.isEmpty;
      _failed = false;
      _safeNotify();
    }
    var okCount = 0;
    await Future.wait([
      for (final s in sessions)
        repositoryFor(s.tenantCode).listConversations().then((list) {
          _byTenant[s.tenantCode] = list;
          okCount++;
        }).catchError((Object _) {}),
    ]);
    if (_disposed) return;
    _failed = sessions.isNotEmpty && okCount == 0 && _byTenant.isEmpty;
    _loading = false;
    _rebuild();
  }

  void _rebuild() {
    final sessions = {for (final s in wallet()) s.tenantCode: s};
    final list = <CustomerThread>[
      for (final e in _byTenant.entries)
        if (sessions[e.key] != null)
          for (final c in e.value) CustomerThread(session: sessions[e.key]!, conversation: c),
    ]..sort((a, b) {
        if (a.conversation.pinned != b.conversation.pinned) return a.conversation.pinned ? -1 : 1;
        final ta = a.conversation.lastMessageAt ?? a.conversation.lastMessage?.createdAt ?? DateTime(2000);
        final tb = b.conversation.lastMessageAt ?? b.conversation.lastMessage?.createdAt ?? DateTime(2000);
        return tb.compareTo(ta);
      });
    _items = list;
    _safeNotify();
  }

  void search(String q) {
    _query = q.trim();
    _safeNotify();
  }

  CustomerThread? find(String tenantCode, String conversationId) {
    for (final t in _items) {
      if (t.tenantCode == tenantCode && t.conversation.id == conversationId) return t;
    }
    return null;
  }

  /// Hội thoại 1-1 mới nhất của một doanh nghiệp (mở lại link mời của doanh nghiệp đã kết nối).
  CustomerThread? latestOf(String tenantCode) {
    CustomerThread? group;
    for (final t in _items) {
      if (t.tenantCode != tenantCode) continue;
      if (!t.conversation.isGroup) return t;
      group ??= t;
    }
    return group;
  }

  Future<void> setPinned(CustomerThread t, bool v) => _act(t, (r) => r.setConversationPinned(t.conversation.id, v));
  Future<void> setMuted(CustomerThread t, bool v) => _act(t, (r) => r.setConversationMuted(t.conversation.id, v));
  Future<void> hide(CustomerThread t) => _act(t, (r) => r.hideConversation(t.conversation.id));
  Future<void> setMarkedUnread(CustomerThread t, bool v) => _act(t, (r) => r.setConversationMarkedUnread(t.conversation.id, v));

  Future<void> _act(CustomerThread t, Future<void> Function(ConnectChatRepository r) call) async {
    try {
      await call(repositoryFor(t.tenantCode));
    } catch (_) {}
    await reload(silent: true);
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs.values) {
      s.cancel();
    }
    _subs.clear();
    _poll?.dispose();
    _debounce?.cancel();
    super.dispose();
  }
}
