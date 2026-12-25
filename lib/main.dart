import 'dart:async';
import 'package:flutter/material.dart';
import 'shared/widgets/keyboard_dismisser.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'core/i18n/app_i18n.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/personalization.dart';
import 'core/theme/web_theme/brand_slot_icons.dart';
import 'core/theme/web_theme/web_theme_controller.dart';
import 'core/permissions/hrm_permissions.dart';
import 'package:provider/provider.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'features/notifications/data/services/push_notification_service.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/calendar/sync/calendar_sync_service.dart';
import 'features/analysis/presentation/providers/analysis_provider.dart';
import 'features/notifications/presentation/providers/notification_provider.dart';
import 'features/chat/presentation/providers/chat_provider.dart';
import 'features/notifications/data/services/notification_router.dart';
import 'services/deep_link_service.dart';
import 'features/chat/presentation/screens/chat_thread_screen.dart';
import 'features/call/presentation/widgets/call_header_buttons.dart';
import 'features/call/presentation/call_service.dart';
import 'features/call/presentation/widgets/call_overlay_host.dart';
import 'features/chat/presentation/widgets/chat_bubble_overlay.dart';
import 'features/call/presentation/widgets/call_message_card.dart';
import 'features/dev_tools/data/dev_watch_bridge.dart';
import 'core/app_update/app_update_logic.dart';
import 'core/app_update/app_update_service.dart';
import 'core/app_update/app_update_widgets.dart';
import 'features/call/domain/call_controller.dart';
import 'app_root.dart';
import 'core/share/incoming_share_service.dart';
import 'features/connect/domain/connect_links.dart';
import 'features/connect/call/connect_call_binding.dart';
import 'features/connect/connect_customer_integration.dart';
import 'features/auth/data/services/login_theme_service.dart';
import 'features/connect/presentation/chat_list/connect_chat_list.dart';
import 'features/connect/data/connect_brand_themes.dart';

final GlobalKey<NavigatorState> appNavigatorKey = NotificationRouter.navigatorKey;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Bản release chỉ gói những glyph Lucide app dùng (không kèm 6 font nét 100–600 của gói); lúc chạy không làm gì.
  LucideIcons.forceCompileTimeTreeShaking();
  await AppI18n.instance.init();
  await PersonalizationController.instance.init();
  // Giao diện công ty (màu, font, cỡ chữ) đã lưu lần trước: áp trước màn đầu tiên, rồi hỏi máy chủ khi đăng nhập.
  await WebThemeController.instance.init();
  await BrandSlotService.instance.init();
  // Màu ERP của từng doanh nghiệp cho màn khách ERP Connect (đã lưu lần trước): vào doanh nghiệp không nháy màu mặc định.
  await ConnectBrandThemes.instance.init();
  await LoginThemeService.instance.init();

  // 1. Initialize Firebase Core safely
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('[Main] Firebase.initializeApp error: $e');
  }

  // 2. Initialize push notification background listeners without blocking UI
  unawaited(PushNotificationService.instance.init(
    onNotificationTapped: (data) {
      debugPrint('[Main] Push notification tapped: $data');
      // Thông báo cuộc gọi đến (iOS alert thường / Android) mở màn nhận cuộc gọi, không đi vào router thông báo chung.
      if (CallService.instance.handleNotificationTap(data)) return;
      // Thông báo "Đã có SVN ERP x.y.z": vào luồng cập nhật (Android in-app/CH Play, iOS App Store), không cần đăng nhập.
      if (AppUpdatePush.isUpdatePush(data)) {
        unawaited(AppUpdateService.instance.handlePush(data, tapped: true));
        return;
      }
      NotificationRouter.handleAppNotificationTap(data);
    },
  ));

  // Nút Gọi thoại / Gọi video ở đầu khung chat 1-1 và nhóm (phân hệ call).
  ChatThreadScreen.headerActionsHook = callHeaderActions;
  // Thẻ cuộc gọi trong khung chat và dòng xem trước ở danh sách hội thoại.
  installCallChatHooks();
  // Gọi thoại/video giữa KHÁCH và nhân viên (ERP Connect): phiên cuộc gọi của khách (nút gọi ở khung chat khách có sẵn trong CustomerShell).
  CallService.customerBindingFactory = ConnectCallBinding.forActive;
  // ERP Connect phía khách (gộp 23/12): nối các ô cắm vỏ khách (M1) với nội dung M3/M4/M7 và gắn bản thật M0 (tài khoản, sinh trắc học).
  installConnectCustomerIntegration();
  // Cầu nối Apple Watch cục bộ (chỉ hoạt động ở bản Debug).
  DevWatchBridge.instance.init();
  // Nhận tệp / văn bản chia sẻ từ ứng dụng khác (Android Share Sheet).
  unawaited(IncomingShareService.instance.init());
  // Báo / bắt buộc cập nhật: kiểm ngay khi mở app và mỗi lần quay lại từ nền, cả khi chưa đăng nhập.
  AppUpdateService.instance.start();

  // Phiên đăng nhập và chat dựng NGAY (không chờ cây widget): cuộc gọi phải gắn được với phiên kể cả khi app được iOS đánh thức
  // ở nền bằng push VoIP lúc máy khoá (không có màn hình → Flutter không vẽ khung hình, mọi việc chờ widget đều đứng yên).
  final auth = AuthProvider();
  final chat = ChatProvider();
  bindCallsToAuth(auth, chat);
  bindCalendarSyncToAuth(auth);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider(create: (_) => AnalysisProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider<ChatProvider>.value(value: chat),
        ChangeNotifierProvider<AppI18n>.value(value: AppI18n.instance),
        ChangeNotifierProvider<PersonalizationController>.value(value: PersonalizationController.instance),
        ChangeNotifierProvider<WebThemeController>.value(value: WebThemeController.instance),
        ChangeNotifierProvider<HrmCapabilities>.value(value: HrmCapabilities.instance),
      ],
      child: const MyApp(),
    ),
  );
}

/// Gắn [CallService] với phiên đăng nhập mỗi khi [auth] đổi, KHÔNG qua widget/khung hình (xem [CallService.bindAuth]).
/// Cùng phiên thì [CallService] không làm gì, nên chạy song song với [CallOverlayHost] vẫn an toàn.
void bindCallsToAuth(AuthProvider auth, ChatProvider chat) {
  String? lastKey;
  void bind() {
    final customer = auth.isCustomerSession ? auth.customerSession : null;
    final key = customer != null
        ? 'customer|${customer.tenantCode}|${customer.accountId}|${auth.customerWallet.length}'
        : '${auth.isLoggedIn}|${auth.userId}';
    if (key == lastKey) return;
    lastKey = key;
    CallService.instance.bindAuth(
      loggedIn: auth.isLoggedIn,
      userId: auth.userId,
      tenant: auth.tenantId ?? auth.tenantSlug,
      customer: customer != null,
      chat: chat,
      navigatorKey: appNavigatorKey,
    );
  }

  // Vi tác vụ: không gắn giữa lúc notifyListeners đang chạy (bộ nghe khác có thể đang dựng lại), nhưng cũng không chờ khung hình.
  auth.addListener(() => scheduleMicrotask(bind));
}

/// Đồng bộ lịch điện thoại theo phiên: chỉ tài khoản nhân viên; đổi tài khoản/tenant, đăng xuất, mất quyền xem Lịch thì
/// [CalendarSyncService] gỡ sự kiện app đã tạo cho tài khoản cũ.
void bindCalendarSyncToAuth(AuthProvider auth) {
  void bind() {
    final uid = auth.userId ?? '';
    final tenantId = (auth.tenantId ?? '').trim();
    final tenant = tenantId.isNotEmpty ? tenantId : (auth.tenantSlug ?? '').trim();
    final staff = auth.isLoggedIn && !auth.isCustomerSession && uid.isNotEmpty && tenant.isNotEmpty;
    unawaited(CalendarSyncService.instance.bindSession(
      staff ? CalendarSyncSession(tenant: tenant, userId: uid, canView: auth.canViewCalendar) : null,
    ));
  }

  // Chỉ gắn sau khi đã đọc xong phiên đã lưu: gắn sớm (phiên còn trống) sẽ bị hiểu là đăng xuất và gỡ lịch đã đồng bộ.
  auth.addListener(() => auth.ready.then((_) => scheduleMicrotask(bind)));
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  bool _hadCustomerSession = false;
  final _CallBusyNotifier _callBusy = _CallBusyNotifier();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final initialRoute = WidgetsBinding.instance.platformDispatcher.defaultRouteName;
      if (initialRoute.isNotEmpty && initialRoute != '/') {
        final loggedIn = context.read<AuthProvider>().isLoggedIn;
        DeepLinkService.instance.handleIncomingLink(initialRoute, isLoggedIn: loggedIn);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _callBusy.dispose();
    super.dispose();
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    final uriStr = routeInformation.uri.toString();
    final webPath = DeepLinkService.normalizeToWebPath(uriStr);
    final isConnectLink = ConnectLink.tryParse(uriStr) != null || ConnectLink.tryParsePath(uriStr) != null;
    if ((webPath != null || isConnectLink) && mounted) {
      final loggedIn = context.read<AuthProvider>().isLoggedIn;
      DeepLinkService.instance.handleIncomingLink(uriStr, isLoggedIn: loggedIn);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(1440, 900), // Standard web/desktop resolution design size
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, child) {
        final authProvider = context.watch<AuthProvider>();
        final i18n = context.watch<AppI18n>();
        final personal = context.watch<PersonalizationController>().settings;
        // Giao diện theo cấu hình của công ty trên web (Quản trị → Giao diện): web đổi gì, app đổi theo.
        final web = context.watch<WebThemeController>().data;
        if (authProvider.isLoggedIn) {
          // Cỡ chữ/font là của từng người dùng: nạp theo tài khoản đang đăng nhập (đã nạp rồi thì bỏ qua).
          final uid = authProvider.userId;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            PersonalizationController.instance.bindUser(uid);
            WebThemeController.instance.bindTenant(authProvider.tenantId);
            BrandSlotService.instance.refresh();
            // Tin chưa đọc của khách (Connect) vào bong bóng chat ngay cả khi chưa mở màn Chat.
            ConnectUnreadWatcher.bind(authProvider);
            DeepLinkService.instance.flushPendingIfLoggedIn(isLoggedIn: true);
            // Chia sẻ tệp vào app chỉ dành cho tài khoản nhân viên (phiên khách ERP Connect không có chat nội bộ).
            IncomingShareService.instance.flushPendingIfLoggedIn(isLoggedIn: !authProvider.isCustomerSession);
          });
        } else {
          IncomingShareService.instance.flushPendingIfLoggedIn(isLoggedIn: false);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ConnectUnreadWatcher.unbind();
            // Máy chỉ có phiên khách (ERP Connect) vẫn vẽ icon web đã gán cho các vị trí `connect.portal.*`.
            if (authProvider.isCustomerSession) BrandSlotService.instance.refresh();
          });
        }
        // Phiên khách kết thúc (đăng xuất / hết hạn): bỏ mọi màn đang chồng lên (hội thoại...) để về màn gốc.
        if (_hadCustomerSession && !authProvider.isCustomerSession) {
          WidgetsBinding.instance.addPostFrameCallback((_) => appNavigatorKey.currentState?.popUntil((r) => r.isFirst));
        }
        _hadCustomerSession = authProvider.isCustomerSession;

        return MaterialApp(
          navigatorKey: appNavigatorKey,
          // Lớp nổi toàn cục: bong bóng chat (kéo thả) nằm trên nội dung, dưới lớp cuộc gọi (hộp cuộc gọi đến
          // và thanh nổi khi thu nhỏ) để không che cuộc gọi.
          builder: (context, child) => PersonalTextScale(
            level: personal.sizeLevel,
            web: web,
            child: KeyboardDismisser(
              // Báo cập nhật: thẻ "Có bản mới" / màn chặn "Cần cập nhật" (chờ hết cuộc gọi mới chặn).
              child: AppUpdateHost(
                controller: AppUpdateService.instance.controller,
                callBusy: _callBusy,
                child: CallOverlayHost(
                  navigatorKey: appNavigatorKey,
                  child: ChatBubbleOverlay(navigatorKey: appNavigatorKey, child: child ?? const SizedBox.shrink()),
                ),
              ),
            ),
          ),
          // Rebuild the whole tree when the language changes.
          key: ValueKey(i18n.locale.languageCode),
          locale: i18n.locale,
          supportedLocales: AppI18n.supportedLocales,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          title: 'SVN ERP',
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(font: personal.font, web: web),
          // Mở nguội bằng link (App Links / Universal Links): chỉ MỘT màn gốc; link được xử lý ở initState (không xếp chồng
          // màn gốc theo từng đoạn đường dẫn như mặc định của Navigator).
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              builder: (_) => Consumer<AuthProvider>(
                builder: (_, auth, _) => rootScreenFor(auth),
              ),
            ),
          ],
          onGenerateRoute: (settings) {
            final name = settings.name ?? '';
            if (name.isNotEmpty && name != '/') {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                DeepLinkService.instance.handleIncomingLink(name, isLoggedIn: authProvider.isLoggedIn);
              });
            }
            return MaterialPageRoute<void>(
              builder: (_) => Consumer<AuthProvider>(
                builder: (_, auth, _) => rootScreenFor(auth),
              ),
            );
          },
        );
      },
    );
  }
}

/// Đang có cuộc gọi / họp (đổ chuông, đang nối, đang nói) — màn chặn "Cần cập nhật" chờ cuộc gọi kết thúc mới hiện.
class _CallBusyNotifier extends ValueNotifier<bool> {
  _CallBusyNotifier() : super(false) {
    CallService.instance.controller.addListener(_rebind);
    _rebind();
  }

  CallController? _bound;

  void _rebind() {
    final next = CallService.instance.controller.value;
    if (!identical(next, _bound)) {
      _bound?.removeListener(_sync);
      _bound = next;
      _bound?.addListener(_sync);
    }
    _sync();
  }

  void _sync() => value = _bound?.busy ?? false;

  @override
  void dispose() {
    CallService.instance.controller.removeListener(_rebind);
    _bound?.removeListener(_sync);
    super.dispose();
  }
}
