import 'package:flutter/foundation.dart';

import '../../auth/presentation/providers/auth_provider.dart';
import '../call/connect_call_log.dart';
import '../domain/connect_models.dart';
import '../domain/connect_repositories.dart';
import 'connect_services.dart';

/// Thao tác "ví phiên" của khách: bắt đầu bằng lời mời, chuyển doanh nghiệp, số tin chưa đọc, gom doanh nghiệp sau khi xác minh số.
class ConnectWorkspaceActions {
  ConnectWorkspaceActions(this.auth);
  final AuthProvider auth;

  ConnectAuthRepository get _repo => (ConnectServices.instance..ensureReady()).auth;

  /// Bắt đầu bằng lời mời (link/QR): tên + "Bắt đầu" -> thẻ doanh nghiệp vào ví và mở luôn. Ném [ConnectAuthException] khi lời mời không hợp lệ.
  Future<CustomerSession> startWithInvite({required String tenantCode, String? inviteCode, required String displayName}) async {
    final session = await _repo.startWithInvite(tenantCode: tenantCode, inviteCode: inviteCode, displayName: displayName);
    final ok = await auth.addWalletSession(session);
    if (!ok) throw const ConnectAuthException(ConnectAuthError.notAvailable);
    return session;
  }

  /// Làm mới số tin chưa đọc của các doanh nghiệp trong ví. Lỗi mạng thì giữ số cũ.
  Future<void> refreshUnread() async {
    if (!auth.isCustomerSession) return;
    try {
      final map = await _repo.unreadCounts(auth.customerWallet);
      await auth.updateCustomerWallet(unread: map);
    } catch (e) {
      debugPrint('[Connect] refresh unread failed: $e');
    }
  }

  Future<bool> open(String tenantCode) => auth.setActiveWorkspace(tenantCode);

  /// Sau khi xác minh số (hoặc đăng nhập bằng số): ghi thẻ danh tính và gom các doanh nghiệp chưa có trong ví (mỗi doanh nghiệp một thẻ).
  Future<void> adoptVerified(CustomerIdentity identity, {String? activate}) async {
    for (final w in identity.workspaces) {
      if (auth.customerWallet.any((s) => s.tenantCode == w.tenantCode)) continue;
      try {
        final session = await _repo.openVerifiedWorkspace(identity, w.tenantCode);
        await auth.addWalletSession(session, activate: activate == w.tenantCode);
      } catch (e) {
        debugPrint('[Connect] open verified workspace failed: $e');
      }
    }
    await auth.updateCustomerWallet(verifiedIdentity: identity);
  }

  /// Rời một doanh nghiệp: thu hồi thẻ phía máy chủ rồi bỏ khỏi ví.
  Future<void> leave(CustomerSession session) async {
    try {
      await _repo.leaveWorkspace(session);
    } catch (_) {}
    await auth.removeWalletSession(session.tenantCode);
    await ConnectCallLog.instance.clear(tenantCode: session.tenantCode);
  }
}
