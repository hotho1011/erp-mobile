import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../features/auth/presentation/providers/auth_provider.dart';
import '../features/call/domain/meeting_logic.dart';
import '../features/connect/data/connect_link_router.dart';
import '../features/connect/domain/connect_links.dart';
import '../features/notifications/data/services/notification_router.dart';
import '../features/shared_docs/google/google_drive_return.dart';
import '../features/shared_docs/google/google_drive_screen.dart';

/// Quản lý liên kết mở thẳng vào app (Universal Links `https://erp.svndts.com/...`
/// và Custom URL Scheme `savinaerp://...`), định tuyến trực tiếp qua [NotificationRouter].
class DeepLinkService {
  DeepLinkService._();
  static final DeepLinkService instance = DeepLinkService._();

  static const String customScheme = 'savinaerp';
  static const String webHost = 'erp.svndts.com';

  String? _pendingWebPath;

  /// Mở link họp của KHÁCH bằng trình duyệt trong app (thay được khi thử nghiệm).
  @visibleForTesting
  Future<bool> Function(Uri url) openInBrowser = (url) => launchUrl(url, mode: LaunchMode.inAppBrowserView);
  String? _lastDispatchedKey;
  DateTime? _lastDispatchedAt;

  /// Chuẩn hoá URL vào thành đường dẫn nội bộ dạng `/...` (kèm query & fragment `#...`)
  /// để [NotificationRouter] mở đúng màn hình tương ứng.
  /// Trả về `null` nếu chỉ là root `/` hoặc link không hợp lệ.
  static String? normalizeToWebPath(String rawLink) {
    final trimmed = rawLink.trim();
    // Link kênh khách (kể cả dạng chỉ có đường dẫn khi mở nguội bằng App Links) không phải đường dẫn ERP.
    if (ConnectLink.tryParse(trimmed) != null || ConnectLink.tryParsePath(trimmed) != null) return null;
    if (trimmed.isEmpty || trimmed == '/') return null;

    // 1. Đường dẫn tương đối đã sẵn `/modules/...`, `/chat/...`, `/calendar...`
    if (trimmed.startsWith('/')) {
      final cleaned = trimmed.replaceAll(RegExp(r'^/+'), '/');
      if (cleaned == '/' || cleaned.startsWith('/login')) return null;
      return cleaned;
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final scheme = uri.scheme.toLowerCase();
    // 2. Universal Link / App Link: https://erp.svndts.com/...
    if (scheme == 'https' || scheme == 'http') {
      if (uri.host.toLowerCase() != webHost) return null;
      return _assemblePath(uri.path, uri.query, uri.fragment);
    }

    // 3. Custom URL Scheme: savinaerp://...
    // - `savinaerp://open?url=/modules/hrm/approvals?request=123`
    // - `savinaerp://chat/conv-1` -> `/chat/conv-1`
    // - `savinaerp://modules/procedure/PR-1` -> `/modules/procedure/PR-1`
    // - `savinaerp://dashboard#chat/work/wi-1` -> `/dashboard#chat/work/wi-1`
    if (scheme == customScheme) {
      if (uri.host.toLowerCase() == 'open' && uri.queryParameters['url'] != null) {
        return normalizeToWebPath(uri.queryParameters['url']!);
      }
      final hostPart = uri.host.trim();
      final pathPart = uri.path.trim();
      final combined = hostPart.isNotEmpty
          ? '/$hostPart${pathPart.startsWith('/') ? pathPart : (pathPart.isEmpty ? '' : '/$pathPart')}'
          : pathPart;
      return _assemblePath(combined, uri.query, uri.fragment);
    }

    return null;
  }

  static String? _assemblePath(String path, String query, String fragment) {
    var normalized = path.trim();
    if (normalized.isEmpty) normalized = '/';
    if (!normalized.startsWith('/')) normalized = '/$normalized';
    if (normalized == '/' && query.isEmpty && fragment.isEmpty) return null;
    if (normalized.startsWith('/login')) return null;

    final buf = StringBuffer(normalized);
    if (query.isNotEmpty) buf.write('?$query');
    if (fragment.isNotEmpty) buf.write('#$fragment');
    return buf.toString();
  }

  /// Tiếp nhận URL đến từ hệ điều hành (Cold Start hoặc Warm Start).
  void handleIncomingLink(String rawLink, {required bool isLoggedIn}) {
    // Link của kênh khách (SVN Connect) đi riêng, không vào bộ định tuyến ERP.
    if (ConnectLinkRouter.handleIncomingLink(rawLink, auth: AuthProvider.instance)) return;
    // Quay về từ kết nối Google Drive (OAuth mở bằng trình duyệt trong app): giữ kết quả; chưa mở màn Google Drive thì mở.
    final gd = GoogleDriveReturn.tryParse(rawLink);
    if (gd != null) {
      if (AuthProvider.instance?.isCustomerSession == true) return;
      GoogleDriveReturn.pending.value = gd;
      if (isLoggedIn) {
        unawaited(closeInAppWebView().catchError((_) {}));
        if (GoogleDriveReturn.openScreens == 0) {
          NotificationRouter.navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => const GoogleDriveScreen()));
        }
      }
      return;
    }
    // Máy đang là phiên khách: mọi link còn lại là link ERP, bỏ (không mở màn ERP, không giữ chờ đăng nhập nhân viên).
    if (AuthProvider.instance?.isCustomerSession == true) return;
    final webPath = normalizeToWebPath(rawLink);
    if (webPath == null || webPath.isEmpty) return;

    // Chống trùng sự kiện trong vòng 2 giây (ví dụ OS gửi cả initialRoute lẫn didPushRouteInformation)
    final now = DateTime.now();
    if (_lastDispatchedKey == webPath &&
        _lastDispatchedAt != null &&
        now.difference(_lastDispatchedAt!).inSeconds < 2) {
      return;
    }

    debugPrint('[DeepLinkService] Incoming link -> $webPath (loggedIn=$isLoggedIn)');
    if (!isLoggedIn) {
      // Link họp cho KHÁCH (`/meet/<mã>?org=...`) bấm trên máy có cài app nhưng chưa đăng nhập (Android mở app cho mọi link của miền ERP): mở
      // trình duyệt trong app để vào họp như khách, không đòi đăng nhập. Đã đăng nhập thì vào họp như nhân viên (bên dưới).
      if (isGuestMeetingLink(webPath)) {
        _lastDispatchedKey = webPath;
        _lastDispatchedAt = now;
        unawaited(openInBrowser(Uri.parse('https://$webHost$webPath')).catchError((_) => false));
        return;
      }
      _pendingWebPath = webPath;
      return;
    }

    _dispatch(webPath);
  }

  /// Khi user vừa đăng nhập xong, tự động mở lại link đã bấm trước đó (nếu có).
  void flushPendingIfLoggedIn({required bool isLoggedIn}) {
    if (!isLoggedIn) return;
    // Thông báo đẩy bấm lúc app còn tắt và chưa đăng nhập: mở sau khi đăng nhập.
    NotificationRouter.flushPendingIfLoggedIn(isLoggedIn: isLoggedIn);
    final pending = _pendingWebPath;
    if (pending == null || pending.isEmpty) return;
    _pendingWebPath = null;
    _dispatch(pending);
  }

  void _dispatch(String webPath) {
    _lastDispatchedKey = webPath;
    _lastDispatchedAt = DateTime.now();
    NotificationRouter.handleAppNotificationTap(<String, dynamic>{
      'deepLink': webPath,
      'webLink': webPath,
    });
  }
}
