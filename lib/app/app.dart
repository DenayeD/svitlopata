import 'package:flutter/material.dart';
import 'package:svitlopata/app/theme/app_theme.dart';
import 'package:svitlopata/app/navigation/main_navigation_shell.dart';
import 'package:svitlopata/features/notifications/data/local_notification_service.dart';

class SvitlopataApp extends StatefulWidget {
  const SvitlopataApp({super.key});

  @override
  State<SvitlopataApp> createState() => _SvitlopataAppState();
}

class _SvitlopataAppState extends State<SvitlopataApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeNotifications();
    });
  }

  Future<void> _initializeNotifications() async {
    if (!LocalNotificationService.instance.isSupported) {
      return;
    }
    try {
      await LocalNotificationService.instance.initialize();
    } on Exception catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'startup',
          context: ErrorDescription('while initializing local notifications'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Світлопата',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: const MainNavigationShell(),
    );
  }
}
