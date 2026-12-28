import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/api_client.dart';
import 'services/share_service.dart';

class FynoraApp extends StatelessWidget {
  const FynoraApp({
    super.key,
    required this.apiClient,
    this.shareService = const ShareService(),
  });

  final ApiClient apiClient;
  final ShareService shareService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fynora',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
        useMaterial3: true,
      ),
      home: HomeScreen(apiClient: apiClient, shareService: shareService),
    );
  }
}
