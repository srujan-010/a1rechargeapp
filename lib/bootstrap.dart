// lib/bootstrap.dart
// App initialization sequence — runs before MaterialApp is built.
// Order matters:
//   1. Hive (must be initialized & boxes opened before any providers/UI)
//   2. Environment & AppConfig
//   3. Operator Registry
//   4. WidgetsBinding & UI Overlay Settings

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/utils/logger.dart';
import '../core/utils/startup_tracker.dart';
import '../core/config/app_config.dart';
import '../core/constants/operator_registry.dart';
import '../core/services/local_cache_service.dart';

Future<void> bootstrap(Widget app) async {
  // Mark t0: App Started
  StartupTracker.instance.markAppStarted();

  WidgetsFlutterBinding.ensureInitialized();

  // 1. Initialize Hive Local Storage & Open all required boxes upfront
  AppLogger.info('Bootstrap: Starting Hive Initialization', tag: 'Bootstrap');
  await LocalCacheService.initialize();
  AppLogger.info('Bootstrap: Hive Initialization Completed', tag: 'Bootstrap');

  // Determine whether the device is a compact phone (< 600dp shortest side).
  // Large-screen devices (tablets, foldables, ChromeOS) must remain unrestricted
  // for resizability and orientation per Google Play large-screen guidelines.
  final firstView = ui.PlatformDispatcher.instance.views.isNotEmpty
      ? ui.PlatformDispatcher.instance.views.first
      : null;
  final shortestLogicalSide = firstView != null && firstView.devicePixelRatio > 0
      ? firstView.physicalSize.shortestSide / firstView.devicePixelRatio
      : 0.0;
  final isCompactPhone = shortestLogicalSide > 0 && shortestLogicalSide < 600;

  // 2. Initialize environment, operator registry, and orientation in parallel
  await Future.wait([
    AppConfig.init(),
    OperatorRegistry.instance.initialize(),
    if (isCompactPhone)
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ])
    else
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]),
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
  ]);

  // Set system UI overlay icon brightness without setting deprecated
  // statusBarColor / systemNavigationBarColor on Android 15+ edge-to-edge.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  AppLogger.info('Bootstrap complete — launching app', tag: 'Bootstrap');
  runApp(app);
}
