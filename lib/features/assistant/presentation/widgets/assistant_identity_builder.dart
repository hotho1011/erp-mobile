import 'package:flutter/widgets.dart';

import '../../data/services/assistant_identity.dart';

/// Vẽ lại khi tên / ảnh Trợ lý AI của công ty đổi; lần đầu dựng thì nạp từ máy chủ (có cache theo công ty).
class AssistantIdentityBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, AssistantIdentity identity) builder;
  const AssistantIdentityBuilder({super.key, required this.builder});

  @override
  State<AssistantIdentityBuilder> createState() => _AssistantIdentityBuilderState();
}

class _AssistantIdentityBuilderState extends State<AssistantIdentityBuilder> {
  @override
  void initState() {
    super.initState();
    AssistantIdentity.instance.ensure();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AssistantIdentity.instance,
        builder: (context, _) => widget.builder(context, AssistantIdentity.instance),
      );
}
