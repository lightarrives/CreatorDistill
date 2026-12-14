import 'package:flutter/foundation.dart';
import '../updates/desktop_update.dart';
import '../updates/update_widgets.dart';
import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

import '../pages/creator_roundtable/creator_roundtable_page.dart';
import '../pages/creator_roundtable/creator_roundtable_style.dart';
import '../pages/model_service/model_service_page.dart';
import '../routes/route_paths.dart';
import '../window/windows_window_controls.dart';

class RoundtableApp extends StatefulWidget {
  const RoundtableApp({super.key});

  @override
  State<RoundtableApp> createState() => _RoundtableAppState();
}

class _RoundtableAppState extends State<RoundtableApp> {
  late final GoRouter _router = GoRouter(
    initialLocation: RoutePaths.roundtable,
    routes: [
      GoRoute(
        path: RoutePaths.roundtable,
        pageBuilder: (context, state) => NoTransitionPage(
          child: Scaffold(
            backgroundColor: RoundtablePalette.canvas,
            body: Column(
              children: [
                if (PlatformUtils.isWindows)
                  const WindowsTitleBar(
                    backgroundColor: RoundtablePalette.canvas,
                    brightness: Brightness.dark,
                  ),
                const Expanded(
                  child: SafeArea(
                    minimum: EdgeInsets.zero,
                    child: CreatorRoundtablePage(
                      compactHeader: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        routes: [
          GoRoute(
            path: RoutePaths.modelService.substring(1),
            pageBuilder: (context, state) => const NoTransitionPage(
              child: ModelServicePage(roundtableOnly: true),
            ),
          ),
        ],
      ),
    ],
  );

  @override
  void initState() {
    super.initState();
    if(kReleaseMode) desktopUpdate.start();
  }

  @override
  void dispose() {
    if(kReleaseMode) desktopUpdate.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final botToastBuilder = BotToastInit();
    return MaterialApp.router(
      title: '博主蒸馏',
      debugShowCheckedModeBanner: false,
      theme: applyRoundtableTheme(AppTheme.dark()),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: _router,
      builder: (context, child) => botToastBuilder(
        context,
        AppTheme.cupertinoThemeBuilder(
            context, ListenableBuilder(
              listenable: _router.routeInformationProvider,
              child: child,
              builder: (context, content) => UpdateLayer(
                home: _router.routeInformationProvider.value.uri.path == RoutePaths.roundtable,
                child: content ?? const SizedBox.shrink(),
              ),
            )),
      ),
    );
  }
}
