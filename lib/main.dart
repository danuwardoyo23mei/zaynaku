import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/config/app_env.dart';
import 'core/notifications/background_scheduler.dart';
import 'core/providers/app_providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/storage_maintenance_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID');

  if (AppEnv.isCloudSyncConfigured) {
    await Supabase.initialize(
      url: AppEnv.supabaseUrl,
      publishableKey: AppEnv.supabaseAnonKey,
    );
  }

  final container = ProviderContainer();
  final db = container.read(appDatabaseProvider);

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught async error: $error\n$stack');
    return true;
  };

  try {
    final launch = await container.read(notificationServiceProvider).initialize(db);
    if (launch.launchBillId != null) {
      container.read(launchBillInstanceIdProvider.notifier).state =
          launch.launchBillId;
    } else if (launch.openQuickInput) {
      container.read(launchQuickInputProvider.notifier).state = true;
    }
  } catch (e) {
    debugPrint('NotificationService init error: $e');
  }

  try {
    await BackgroundScheduler.initializeAndRegister();
  } catch (e) {
    debugPrint('BackgroundScheduler init error: $e');
  }

  unawaited(
    Future<void>.delayed(
      const Duration(seconds: 4),
      () => StorageMaintenanceService.runStartupCleanup(db),
    ),
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ZaynakuApp(),
    ),
  );
}

class ZaynakuApp extends StatelessWidget {
  const ZaynakuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Zaynaku',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.light,
      locale: const Locale('id', 'ID'),
      supportedLocales: const [Locale('id', 'ID')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: appRouter,
    );
  }
}
