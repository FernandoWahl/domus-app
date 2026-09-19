import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config/app_config.dart';

/// Termos de Uso / Política de Privacidade — reaproveita as páginas
/// públicas do app web em vez de duplicar o texto legal em Dart.
class LegalPageScreen extends StatelessWidget {
  const LegalPageScreen({super.key, required this.title, required this.path});

  final String title;
  final String path;

  @override
  Widget build(BuildContext context) {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..loadRequest(Uri.parse(AppConfig.embeddedUrl(path)));
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: WebViewWidget(controller: controller),
    );
  }
}
