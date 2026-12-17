import 'dart:async';
import 'package:flutter/material.dart';
import 'shared/widgets/keyboard_dismisser.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'core/i18n/app_i18n.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/personalization.dart';
import 'core/permissions/hrm_permissions.dart';
import 'package:provider/provider.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'features/notifications/data/services/push_notification_service.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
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
import 'features/connect/domain/connect_links.dart';
import 'features/connect/call/connect_call_binding.dart';
import 'features/connect/call/connect_call_buttons.dart';
import 'features/connect/presentation/shell/customer_shell.dart';

final GlobalKey<NavigatorState> appNavigatorKey = NotificationRouter.navigatorKey;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppI18n.instance.init();
  await PersonalizationController.instance.init();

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
  // Gọi thoại/video giữa KHÁCH và nhân viên (SVN Connect): phiên cuộc gọi của khách và nút gọi ở khung chat khách.
  CallService.customerBindingFactory = ConnectCallBinding.forActive;
  CustomerShell.callActions = customerCallActions;
  // Cầu nối Apple Watch cục bộ (chỉ hoạt động ở bản Debug).
  DevWatchBridge.instance.init();
  // Báo / bắt buộc cập nhật: kiểm ngay khi mở app và mỗi lần quay lại từ nền, cả khi chưa đăng nhập.
  AppUpdateService.instance.start();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => AnalysisProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => ChatProvider()),
        ChangeNotifierProvider<AppI18n>.value(value: AppI18n.instance),
        ChangeNotifierProvider<PersonalizationController>.value(value: PersonalizationController.instance),
        ChangeNotifierProvider<HrmCapabilities>.value(value: HrmCapabilities.instance),
      ],
      child: const MyApp(),
    ),
  );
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
        if (authProvider.isLoggedIn) {
          // Cỡ chữ/font là của từng người dùng: nạp theo tài khoản đang đăng nhập (đã nạp rồi thì bỏ qua).
          final uid = authProvider.userId;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            PersonalizationController.instance.bindUser(uid);
            DeepLinkService.instance.flushPendingIfLoggedIn(isLoggedIn: true);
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
          theme: buildAppTheme(font: personal.font),
          // Mở nguội bằng link (App Links / Universal Links): chỉ MỘT màn gốc; link được xử lý ở initState (không xếp chồng
          // màn gốc theo từng đoạn đường dẫn như mặc định của Navigator).
          onGenerateInitialRoutes: (_) => [MaterialPageRoute<void>(builder: (_) => rootScreenFor(authProvider))],
          onGenerateRoute: (settings) {
            final name = settings.name ?? '';
            if (name.isNotEmpty && name != '/') {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                DeepLinkService.instance.handleIncomingLink(name, isLoggedIn: authProvider.isLoggedIn);
              });
            }
            return MaterialPageRoute(builder: (_) => rootScreenFor(authProvider));
          },
          home: rootScreenFor(authProvider),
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
