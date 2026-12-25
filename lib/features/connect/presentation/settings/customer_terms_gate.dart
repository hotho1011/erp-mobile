import 'package:flutter/material.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../domain/connect_account_models.dart';
import '../connect_terms_view.dart';
import '../customer/cx_theme.dart';

/// Màn chặn sau đăng nhập / mở app (Luật BVDLCN 2025): thoả thuận đổi phiên bản hoặc tài khoản chưa từng đồng ý thì khách phải đọc và
/// "Đồng ý" mới dùng tiếp; "Không đồng ý" = đăng xuất. Trả true khi đã đồng ý.
Future<bool> showConnectTermsGate(
  BuildContext context, {
  required ConnectAccountTerms terms,
  required Future<void> Function(String version) accept,
  required Future<void> Function() decline,
}) async {
  final ok = await Navigator.of(context).push<bool>(
    cxRoute<bool>((_) => ConnectTermsGateScreen(terms: terms, accept: accept, decline: decline)),
  );
  return ok == true;
}

class ConnectTermsGateScreen extends StatefulWidget {
  const ConnectTermsGateScreen({super.key, required this.terms, required this.accept, required this.decline});
  final ConnectAccountTerms terms;
  final Future<void> Function(String version) accept;
  final Future<void> Function() decline;

  @override
  State<ConnectTermsGateScreen> createState() => _ConnectTermsGateScreenState();
}

class _ConnectTermsGateScreenState extends State<ConnectTermsGateScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _run(bool agree) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (agree) {
        await widget.accept(widget.terms.version);
      } else {
        await widget.decline();
      }
      if (mounted) Navigator.of(context).pop(agree);
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.inbox.error'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.terms;
    return PopScope(
      canPop: false,
      child: Scaffold(
        key: const Key('termsGate'),
        backgroundColor: Cx.surface,
        appBar: AppBar(automaticallyImplyLeading: false, title: Text('connect.account.terms.title'.tr())),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Cx.text)),
                      const SizedBox(height: 4),
                      Text('connect.account.auth.terms_version'.tr(args: {'v': t.version}), style: const TextStyle(fontSize: 12.5, color: Cx.textSub)),
                      ConnectTermsBody(body: t.body, color: Cx.text),
                    ],
                  ),
                ),
              ),
              if (_error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(_error!, style: const TextStyle(color: Cx.danger))),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CxButton('connect.account.terms.agree'.tr(), key: const Key('termsGateAgree'), busy: _busy, onPressed: _busy ? null : () => _run(true)),
                    const SizedBox(height: 8),
                    CxButton('connect.account.terms.decline'.tr(), key: const Key('termsGateDecline'), outline: true, onPressed: _busy ? null : () => _run(false)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
