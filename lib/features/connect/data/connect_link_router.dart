import '../../auth/presentation/providers/auth_provider.dart';
import '../domain/connect_links.dart';

/// Định tuyến link / push của kênh khách. Quy tắc:
/// - Phiên KHÁCH: chỉ nhận link của đúng doanh nghiệp đang đăng nhập và chỉ mở hội thoại trong vỏ khách; không bao giờ mở màn ERP.
/// - Chưa đăng nhập: link mời được giữ trong [ConnectLinkInbox] để màn chọn lối đăng nhập mở lối Khách hàng.
/// - Phiên NHÂN VIÊN: link mời của khách bị bỏ qua (phải đăng xuất mới vào lối khách).
class ConnectLinkRouter {
  ConnectLinkRouter._();

  /// Trả `true` nếu [raw] là link kênh khách (đã được xử lý hoặc cố ý bỏ qua), để DeepLinkService không xử lý tiếp như link ERP.
  static bool handleIncomingLink(String raw, {required AuthProvider? auth}) {
    final link = ConnectLink.tryParse(raw) ?? ConnectLink.tryParsePath(raw);
    if (link == null) return false;
    _route(link, auth);
    return true;
  }

  /// Dữ liệu push/thông báo của kênh khách. Trả `true` nếu thuộc kênh khách.
  static bool handlePushData(Map<String, dynamic> data, {required AuthProvider? auth}) {
    final link = ConnectLink.fromPushData(data);
    if (link == null) return false;
    _route(link, auth);
    return true;
  }

  static void _route(ConnectLink link, AuthProvider? auth) {
    if (auth != null && auth.isLoggedIn) return; // nhân viên: không vào lối khách
    if (auth != null && auth.isCustomerSession) {
      // Đã có ví phiên: link mời (thêm doanh nghiệp / mở lại), link hội thoại (có thể của doanh nghiệp khác) và mã QR đăng nhập
      // thiết bị mới giao cho vỏ khách xử lý.
      ConnectLinkInbox.pending.value = link;
      return;
    }
    // Chưa có phiên: link mời (vào chat ngay) hoặc QR đăng nhập thiết bị; link hội thoại cần phiên, bỏ.
    if (link.isInvite || link.isDeviceLogin || link.conversationId == null) ConnectLinkInbox.pending.value = link;
  }
}
