import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/i18n/app_i18n.dart';
import '../../../core/theme/web_theme/connect_customer_palette.dart';
import '../data/api/connect_http.dart' show ConnectApiException;
import '../domain/connect_account.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';

import 'connect_terms_view.dart';
import 'customer/cx_brand.dart';

/// Màu của các màn TÀI KHOẢN khách (mời, đăng ký, đăng nhập để liên kết, nhận tài khoản, mở khoá) kiểu ERP. Trỏ sang bảng màu phía khách
/// ([ConnectCustomerPalette]): màn mời / đăng nhập luôn là mặc định ERP ([ConnectAccountScaffold] bọc [CxBrand] không doanh nghiệp); phần
/// nằm trong doanh nghiệp (ô "Đặt mật khẩu để tiếp tục") theo màu của doanh nghiệp đó. Luôn sáng như web.
class ConnectCustomerTheme {
  ConnectCustomerTheme._();

  static const Color primary = ConnectCustomerPalette.accent;
  static const Color primaryText = ConnectCustomerPalette.onAccent;
  static const Color accentStrong = ConnectCustomerPalette.accentStrong;
  static const Color link = ConnectCustomerPalette.link;
  static const Color navy = ConnectCustomerPalette.tileInk;
  static const Color pageBg = ConnectCustomerPalette.pageBg;
  static const Color surface = ConnectCustomerPalette.surface;
  static const Color text = ConnectCustomerPalette.text;
  static const Color muted = ConnectCustomerPalette.muted;
  static const Color border = ConnectCustomerPalette.borderStrong;
  static const Color inputBorder = ConnectCustomerPalette.n200;
  static const Color inputBg = ConnectCustomerPalette.n100;
  static const Color cardBg = ConnectCustomerPalette.n50;
  static const Color cardBorder = ConnectCustomerPalette.borderStrong;
  static const Color badge = ConnectCustomerPalette.badge;
  static const Color success = WebPalette.success400X22c55e;
  static const Color danger = ConnectCustomerPalette.danger;
  static const Color warningBg = ConnectCustomerPalette.warningBg;
  static const Color warningBorder = ConnectCustomerPalette.warningBorder;
  static const Color warningText = ConnectCustomerPalette.warningText;
  static const Color avatarBg = ConnectCustomerPalette.tileBg;
  static const Color avatarText = ConnectCustomerPalette.tileInk;

  static const double radius = 8;

  static ButtonStyle primaryButton({double height = 48}) => FilledButton.styleFrom(
    backgroundColor: primary,
    foregroundColor: primaryText,
    disabledBackgroundColor: primary.withValues(alpha: 0.45),
    disabledForegroundColor: primaryText.withValues(alpha: 0.7),
    minimumSize: Size.fromHeight(height),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
  );

  /// Nút phụ kiểu ERP (`.btn`): viền `neutral-200`, chữ tối.
  static ButtonStyle outlineButton({double height = 48}) => OutlinedButton.styleFrom(
    backgroundColor: surface,
    foregroundColor: text,
    minimumSize: Size.fromHeight(height),
    side: const BorderSide(color: inputBorder),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
  );

  static ButtonStyle linkButton() => TextButton.styleFrom(
    foregroundColor: link,
    minimumSize: const Size(48, 48),
    textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
  );

  static InputDecoration input(String hint, {Widget? suffix, Widget? prefix}) {
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: muted, fontSize: 15),
      filled: true,
      fillColor: surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      prefixIcon: prefix,
      suffixIcon: suffix,
      border: b(inputBorder),
      enabledBorder: b(inputBorder),
      focusedBorder: b(accentStrong, 1.6),
      errorBorder: b(danger),
      focusedErrorBorder: b(danger, 1.6),
    );
  }

  static const TextStyle body = TextStyle(color: text, fontSize: 15, height: 1.4);
  static const TextStyle mutedStyle = TextStyle(color: muted, fontSize: 13, height: 1.4);
  static const TextStyle error = TextStyle(color: danger, fontSize: 14, height: 1.35);
}

/// Màn tài khoản kiểu ERP: thanh trắng chữ tối (tiêu đề, nút quay lại, gạch dưới mảnh) + thân trắng; luôn màu ERP mặc định.
class ConnectAccountScaffold extends StatelessWidget {
  const ConnectAccountScaffold({super.key, required this.title, required this.child, this.onBack, this.actions = const [], this.center = false});

  final String title;
  final Widget child;
  final VoidCallback? onBack;
  final List<Widget> actions;

  /// Căn giữa nội dung (màn 1).
  final bool center;

  @override
  Widget build(BuildContext context) {
    return CxBrand(
      tenantCode: null,
      child: Theme(
        data: Theme.of(context).copyWith(
          brightness: Brightness.light,
          colorScheme: Theme.of(context).colorScheme.copyWith(
            brightness: Brightness.light,
            primary: ConnectCustomerTheme.primary,
            onPrimary: ConnectCustomerTheme.primaryText,
            surface: ConnectCustomerTheme.surface,
            onSurface: ConnectCustomerTheme.text,
          ),
          textSelectionTheme: const TextSelectionThemeData(cursorColor: ConnectCustomerTheme.text, selectionHandleColor: ConnectCustomerTheme.accentStrong),
          checkboxTheme: CheckboxThemeData(
            fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? ConnectCustomerTheme.primary : ConnectCustomerTheme.surface),
            checkColor: const WidgetStatePropertyAll(ConnectCustomerTheme.primaryText),
            side: const BorderSide(color: ConnectCustomerPalette.n400, width: 1.6),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
        ),
        child: Scaffold(
          backgroundColor: ConnectCustomerTheme.surface,
          appBar: AppBar(
            backgroundColor: ConnectCustomerTheme.surface,
            foregroundColor: ConnectCustomerTheme.text,
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            shape: const Border(bottom: BorderSide(color: ConnectCustomerTheme.border)),
            systemOverlayStyle: SystemUiOverlayStyle.dark,
            automaticallyImplyLeading: false,
            titleSpacing: onBack == null ? 16 : 0,
            leading: onBack == null
                ? null
                : IconButton(
                    key: const Key('accountBack'),
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: const Icon(LucideIcons.arrowLeft, size: 20),
                    onPressed: onBack,
                  ),
            title: Text(title, key: const Key('accountTitle'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: ConnectCustomerTheme.text)),
            actions: actions,
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, c) => SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: (c.maxHeight - 40).clamp(0, double.infinity)),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: DefaultTextStyle.merge(
                        style: ConnectCustomerTheme.body,
                        textAlign: center ? TextAlign.center : TextAlign.start,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ba dòng ✔ của mẫu màn 2.
class ConnectAccountTicks extends StatelessWidget {
  const ConnectAccountTicks({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('accountTicks'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final t in ['connect.account.auth.tick_prefill'.tr(), 'connect.account.auth.tick_password'.tr(), 'connect.account.auth.tick_biometric'.tr(), 'connect.account.auth.tick_scope'.tr()])
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(children: [const Icon(LucideIcons.check, size: 14, color: ConnectCustomerTheme.success), const SizedBox(width: 6), Expanded(child: Text(t, style: ConnectCustomerTheme.mutedStyle))]),
            ),
        ],
      ),
    );
  }
}

/// "Tôi đồng ý với Thoả thuận ứng dụng" (bấm chữ xanh mở nội dung thoả thuận).
class ConnectTermsCheck extends StatelessWidget {
  const ConnectTermsCheck({super.key, required this.value, required this.onChanged, this.terms});

  final bool value;
  final ValueChanged<bool> onChanged;
  final ConnectAccountTerms? terms;

  @override
  Widget build(BuildContext context) {
    final t = terms;
    return Row(
      children: [
        SizedBox(
          width: 40,
          height: 48,
          child: Checkbox(key: const Key('accountTerms'), value: value, onChanged: (v) => onChanged(v ?? false)),
        ),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              GestureDetector(onTap: () => onChanged(!value), child: Text('${'connect.account.auth.terms_agree'.tr()} ', style: ConnectCustomerTheme.body)),
              InkWell(
                key: const Key('accountTermsOpen'),
                onTap: t == null ? null : () => showConnectTermsSheet(context, t),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'connect.account.auth.terms_link'.tr(),
                    style: TextStyle(color: t == null ? ConnectCustomerTheme.muted : ConnectCustomerTheme.link, fontSize: 15, fontWeight: FontWeight.w600, decoration: TextDecoration.underline),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Nội dung Thoả thuận ứng dụng (Super admin nhập).
Future<void> showConnectTermsSheet(BuildContext context, ConnectAccountTerms terms) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: Colors.white,
  builder: (ctx) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
    child: SingleChildScrollView(
      key: const Key('accountTermsSheet'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(terms.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: ConnectCustomerTheme.text)),
          const SizedBox(height: 12),
          ConnectTermsBody(body: terms.body, color: ConnectCustomerTheme.text),
          const SizedBox(height: 12),
          Text('connect.account.auth.terms_version'.tr(args: {'v': terms.version}), style: ConnectCustomerTheme.mutedStyle),
        ],
      ),
    ),
  ),
);

/// Ô mật khẩu có nút hiện/ẩn.
class ConnectPasswordField extends StatefulWidget {
  const ConnectPasswordField({super.key, required this.controller, required this.hint, this.newPassword = false, this.onSubmitted, this.textInputAction});

  final TextEditingController controller;
  final String hint;
  final bool newPassword;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;

  @override
  State<ConnectPasswordField> createState() => _ConnectPasswordFieldState();
}

class _ConnectPasswordFieldState extends State<ConnectPasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      maxLength: kConnectPasswordMaxLength,
      buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
      autofillHints: [widget.newPassword ? AutofillHints.newPassword : AutofillHints.password],
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction ?? TextInputAction.next,
      onSubmitted: widget.onSubmitted,
      style: const TextStyle(color: ConnectCustomerTheme.text, fontSize: 15),
      decoration: ConnectCustomerTheme.input(
        widget.hint,
        suffix: IconButton(
          tooltip: (_obscure ? 'login.form.show_password' : 'login.form.hide_password').tr(),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(_obscure ? LucideIcons.eye : LucideIcons.eyeOff, size: 19, color: ConnectCustomerTheme.muted),
          onPressed: () => setState(() => _obscure = !_obscure),
        ),
      ),
    );
  }
}

/// Ô số điện thoại.
Widget connectPhoneField(TextEditingController controller, {Key? key, ValueChanged<String>? onChanged}) => TextField(
  key: key,
  controller: controller,
  keyboardType: TextInputType.phone,
  textInputAction: TextInputAction.next,
  autofillHints: const [AutofillHints.telephoneNumber],
  onChanged: onChanged,
  style: const TextStyle(color: ConnectCustomerTheme.text, fontSize: 15),
  decoration: ConnectCustomerTheme.input('connect.account.auth.phone'.tr()),
);

/// Ô tên.
Widget connectNameField(TextEditingController controller, {Key? key, ValueChanged<String>? onSubmitted, ValueChanged<String>? onChanged}) => TextField(
  key: key,
  controller: controller,
  maxLength: 80,
  buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
  textCapitalization: TextCapitalization.words,
  textInputAction: TextInputAction.next,
  autofillHints: const [AutofillHints.name],
  onSubmitted: onSubmitted,
  onChanged: onChanged,
  style: const TextStyle(color: ConnectCustomerTheme.text, fontSize: 15),
  decoration: ConnectCustomerTheme.input('connect.invite.name'.tr()),
);

/// Khoá dịch của lỗi kiểm tra biểu mẫu tài khoản (như `passwordFormProblem` của web); null = hợp lệ.
String? connectPasswordFormProblem({required String phone, required String password, String? confirm, bool? terms, String? name, bool needName = false}) {
  if (needName && (name ?? '').trim().isEmpty) return 'connect.account.auth.need_name'.tr();
  if (!looksLikeCustomerPhone(phone)) return 'connect.account.auth.bad_phone'.tr();
  if (password.length < kConnectPasswordMinLength || password.length > kConnectPasswordMaxLength) return 'connect.account.auth.password_short'.tr();
  if (confirm != null && confirm != password) return 'connect.account.auth.password_mismatch'.tr();
  if (terms == false) return 'connect.account.auth.need_terms'.tr();
  return null;
}

/// Đặt mật khẩu mới (trang mời, đặt lại): đủ độ dài, nhập lại khớp, (đăng ký) đã đồng ý thoả thuận. null = hợp lệ.
String? connectNewPasswordProblem({required String password, required String confirm, bool? terms}) {
  if (password.length < kConnectPasswordMinLength || password.length > kConnectPasswordMaxLength) return 'connect.account.auth.password_short'.tr();
  if (confirm != password) return 'connect.account.auth.password_mismatch'.tr();
  if (terms == false) return 'connect.account.auth.need_terms'.tr();
  return null;
}

/// Doanh nghiệp đã khoá tài khoản khách (403 `company_blocked`, kiểm duyệt): câu ngắn của máy chủ ("Tài khoản đã bị khoá"); lỗi khác: null.
String? connectCompanyBlockedText(Object error) {
  final fallback = 'connect.account.auth.company_blocked'.tr();
  if (error is ConnectAccountException && error.error == ConnectAccountError.companyBlocked) return (error.message ?? '').isNotEmpty ? error.message! : fallback;
  if (error is ConnectApiException && error.code == 'company_blocked') return (error.message ?? '').isNotEmpty ? error.message! : fallback;
  return null;
}

/// Câu lỗi cho người dùng (đã dịch).
String connectAccountErrorText(Object error) {
  if (error is! ConnectAccountException) return 'connect.login.error.unavailable'.tr();
  return switch (error.error) {
    ConnectAccountError.invalidCredentials => 'connect.login.error.password'.tr(),
    ConnectAccountError.phoneTaken => 'connect.account.auth.phone_taken'.tr(),
    ConnectAccountError.termsOutdated => 'connect.account.auth.terms_outdated'.tr(),
    ConnectAccountError.companyAlreadyLinked => 'connect.account.auth.company_linked'.tr(),
    ConnectAccountError.accountAlreadyLinked => 'connect.account.auth.account_linked'.tr(),
    ConnectAccountError.currentPasswordRequired => 'connect.account.password.error_current_required'.tr(),
    // Máy chủ báo ngắn "Tài khoản đã bị khoá" (doanh nghiệp khoá khách) — dùng đúng câu đó.
    ConnectAccountError.companyBlocked => (error.message ?? '').isNotEmpty ? error.message! : 'connect.account.auth.company_blocked'.tr(),
    ConnectAccountError.inviteInvalid => 'connect.invite.invalid_hint'.tr(),
    ConnectAccountError.invalid => (error.message ?? '').isNotEmpty ? error.message! : 'connect.login.error.invalid'.tr(),
    ConnectAccountError.rateLimited => 'connect.login.error.rate'.tr(),
    ConnectAccountError.network => 'connect.login.error.network'.tr(),
    ConnectAccountError.unavailable => 'connect.login.error.unavailable'.tr(),
    ConnectAccountError.sessionExpired => 'connect.account.auth.expired'.tr(),
    ConnectAccountError.staffSession => 'connect.login.error.staff_session'.tr(),
    ConnectAccountError.accountRequired => 'connect.account.auth.account_required'.tr(),
    ConnectAccountError.invitePhoneMismatch => 'connect.account.auth.phone_mismatch'.tr(),
    ConnectAccountError.otpRequired => 'connect.account.auth.otp_needed'.tr(),
    ConnectAccountError.resetNotAllowed => 'connect.account.auth.reset_not_allowed'.tr(),
    ConnectAccountError.passwordRequired => 'connect.account.claim.password_hint'.tr(),
  };
}

/// Chữ viết tắt của tên (ô ảnh tròn xanh của mẫu).
String connectInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.characters.take(2).toString().toUpperCase();
  return (parts.first.characters.first + parts.last.characters.first).toUpperCase();
}

/// Câu dịch có chỗ trống `{tên}` mà phần điền vào phải in đậm (mẫu: "Công ty <b>ABC Logistics</b> mời bạn…").
List<InlineSpan> connectBoldArgs(String template, Map<String, String> args) {
  final spans = <InlineSpan>[];
  final re = RegExp(r'\{(\w+)\}');
  var at = 0;
  for (final m in re.allMatches(template)) {
    if (m.start > at) spans.add(TextSpan(text: template.substring(at, m.start)));
    final value = args[m.group(1)];
    spans.add(value == null ? TextSpan(text: m.group(0)) : TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w700)));
    at = m.end;
  }
  if (at < template.length) spans.add(TextSpan(text: template.substring(at)));
  return spans;
}
