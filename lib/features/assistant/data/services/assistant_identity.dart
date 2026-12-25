import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/network/api_client_helper.dart';
import '../../../auth/presentation/providers/auth_provider.dart';

/// Tên + ảnh đại diện của Trợ lý AI do công ty đặt (web: Giao diện → Trợ lý AI, chỉ quản trị công ty đổi). Cùng API với web và trợ lý
/// máy tính: `GET /api/platform/v1/assistant-identity` → `{ name, avatarUrl }`. Mobile chỉ hiện, không sửa.
class AssistantIdentity extends ChangeNotifier {
  AssistantIdentity._();
  static final AssistantIdentity instance = AssistantIdentity._();

  /// Trùng `ASSISTANT_DEFAULT_NAME` của web.
  static const defaultName = 'ERP AI';
  static const _path = '/api/platform/v1/assistant-identity';
  static const _cacheKey = 'assistant_identity_v1';
  static final _avatarPattern = RegExp(r'^/api/platform/v1/assistant-identity/avatar\?v=\d{1,9}$');

  String _name = defaultName;
  String? _avatar;
  String? _tenant;
  bool _loading = false;
  DateTime? _fetchedAt;

  /// Test thay Dio (không ra mạng).
  @visibleForTesting
  static Dio Function()? dioFactory;

  String get name => _name;

  /// Đường dẫn đầy đủ của ảnh (kèm `?v=`); null khi công ty chưa tải ảnh.
  String? get avatarUrl => _avatar == null ? null : '${AuthProvider.authBaseUrl}$_avatar';

  /// Áp phản hồi API / cache: tên 1–30 ký tự, ảnh đúng đường dẫn của API; sai thì về mặc định.
  @visibleForTesting
  void apply(Map<dynamic, dynamic> json) {
    final rawName = json['name'];
    final clean = rawName is String ? rawName.trim() : '';
    final nextName = clean.isNotEmpty && clean.runes.length <= 30 ? clean : defaultName;
    final rawAvatar = json['avatarUrl'];
    final nextAvatar = rawAvatar is String && _avatarPattern.hasMatch(rawAvatar) ? rawAvatar : null;
    if (nextName == _name && nextAvatar == _avatar) return;
    _name = nextName;
    _avatar = nextAvatar;
    notifyListeners();
  }

  /// Nạp (nếu chưa nạp trong 5 phút hoặc đổi công ty). Lỗi mạng / chưa đăng nhập thì giữ giá trị đang có.
  Future<void> ensure({bool force = false, Dio? dio}) async {
    final tenant = AuthProvider.instance?.tenantId ?? AuthProvider.instance?.tenantSlug;
    if (tenant != _tenant) {
      _tenant = tenant;
      _fetchedAt = null;
      apply(const {});
      await _readCache(tenant);
    }
    if (_loading) return;
    if (!force && _fetchedAt != null && DateTime.now().difference(_fetchedAt!) < const Duration(minutes: 5)) return;
    _loading = true;
    try {
      final client = dio ?? dioFactory?.call() ?? _defaultDio();
      final res = await client.get(_path, options: Options(validateStatus: (s) => s != null && s < 500));
      if (res.statusCode == 200 && res.data is Map) {
        _fetchedAt = DateTime.now();
        apply(res.data as Map);
        await _writeCache(tenant);
      }
    } catch (_) {
      // mất mạng: giữ bản cache
    } finally {
      _loading = false;
    }
  }

  static Dio _defaultDio() {
    final dio = Dio(BaseOptions(
      baseUrl: AuthProvider.authBaseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 15),
    ));
    ApiClientHelper.configureDio(dio);
    return dio;
  }

  Future<void> _readCache(String? tenant) async {
    if (tenant == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString('$_cacheKey:$tenant:name');
      if (name == null) return;
      apply({'name': name, 'avatarUrl': prefs.getString('$_cacheKey:$tenant:avatar')});
    } catch (_) {}
  }

  Future<void> _writeCache(String? tenant) async {
    if (tenant == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_cacheKey:$tenant:name', _name);
      if (_avatar == null) {
        await prefs.remove('$_cacheKey:$tenant:avatar');
      } else {
        await prefs.setString('$_cacheKey:$tenant:avatar', _avatar!);
      }
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTest() {
    _name = defaultName;
    _avatar = null;
    _tenant = null;
    _fetchedAt = null;
    _loading = false;
  }
}
