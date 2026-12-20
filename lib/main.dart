import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:img_syncer/desktop/home_page.dart';
import 'package:img_syncer/event_bus.dart';
import 'package:img_syncer/global.dart';
import 'package:img_syncer/util.dart';
import 'package:provider/provider.dart';
import 'package:img_syncer/state_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'gallery_body.dart';
import 'home_body.dart';
import 'sync_body.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:img_syncer/l10n/app_localizations.dart';
import 'package:img_syncer/theme.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:img_syncer/design_tokens.dart';
import 'package:img_syncer/onboarding/onboarding_route.dart';
import 'package:img_syncer/wdfotos_settings.dart';
// iOS 后台同步 headless entrypoint，必须被 main 的 import 图可达，
// 否则 Debug Dart kernel 不会编译此库，BGProcessingTask 启动 headless
// engine 时 Dart_LookupLibrary 找不到它。
// ignore: unused_import
import 'background_sync_entrypoint.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  // Tema y acento antes del primer frame (el resto lo carga WdFotosSettings).
  final savedTheme = prefs.getString('wd_theme');
  if (savedTheme == 'oscuro' || savedTheme == 'amoled') {
    settingModel.themeMode = savedTheme!;
  }
  settingModel.accentColorValue = prefs.getInt('seed_color');
  if (settingModel.accentColorValue != null) {
    seedColor = Color(settingModel.accentColorValue!);
  }
  if (prefs.getString('wd_view_mode') == null && Platform.isAndroid) {
    try {
      const channel =
          MethodChannel('com.example.img_syncer/notifications');
      final isTv = await channel.invokeMethod<bool>('isTv');
      if (isTv == true) {
        await prefs.setString('wd_view_mode', 'tv');
      }
    } catch (_) {}
  }
  Global.init().then((e) => runApp(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (context) => settingModel),
            ChangeNotifierProvider(create: (context) => assetModel),
            ChangeNotifierProvider(create: (context) => stateModel),
          ],
          child: const MyApp(),
        ),
      ));
}

class _AppEntryPoint extends StatefulWidget {
  const _AppEntryPoint();
  @override
  State<_AppEntryPoint> createState() => _AppEntryPointState();
}

class _AppEntryPointState extends State<_AppEntryPoint> {
  bool? _needsOnboarding;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() {
        _needsOnboarding = !(prefs.getBool('has_onboarded') ?? false);
      });
    });
  }

  void _finishOnboarding() {
    if (!mounted) return;
    setState(() {
      _needsOnboarding = false;
    });
    // 引导页可能遮住了系统权限弹窗，导致首次照片加载失败。
    // 退出引导页后重新触发加载。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      eventBus.fire(LocalRefreshEvent(refreshUnSync: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    initI18n(context);
    if (_needsOnboarding == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_needsOnboarding!) {
      return OnboardingRoute(onComplete: _finishOnboarding);
    }
    return const MyHomePage(title: 'wdFotos');
  }
}

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);
  static const String _title = 'wdFotos';
  // This widget is the root of your application.

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent, // 设置状态栏颜色为透明
      systemNavigationBarColor: Colors.transparent, // 设置导航栏颜色为透明
      systemNavigationBarDividerColor: Colors.transparent, // 设置导航栏分隔线颜色为透明
    ));
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        return Consumer<SettingModel>(
          builder: (context, model, _) {
            // El color de acento elegido gana al color dinámico del sistema.
            final accent = model.accentColorValue != null
                ? Color(model.accentColorValue!)
                : seedColor;
            final lightColorScheme = accent != null
                ? ColorScheme.fromSeed(
                    seedColor: accent, brightness: Brightness.light)
                : (lightDynamic?.harmonized() ??
                    ColorScheme.fromSeed(
                      seedColor: seedThemeColors[0],
                      brightness: Brightness.light,
                    ));
            final darkSeedScheme = accent != null
                ? ColorScheme.fromSeed(
                    seedColor: accent, brightness: Brightness.dark)
                : (darkDynamic?.harmonized() ??
                    ColorScheme.fromSeed(
                      seedColor: seedThemeColors[0],
                      brightness: Brightness.dark,
                    ));
            final amoled = model.themeMode == 'amoled';
            final darkColorScheme = amoled
                ? darkSeedScheme.copyWith(
                    surface: Colors.black,
                    surfaceDim: Colors.black,
                    surfaceBright: const Color(0xFF141414),
                    surfaceContainerLowest: Colors.black,
                    surfaceContainerLow: const Color(0xFF050505),
                    surfaceContainer: const Color(0xFF0D0D0D),
                    surfaceContainerHigh: const Color(0xFF141414),
                    surfaceContainerHighest: const Color(0xFF1A1A1A),
                    onSurface: Colors.white,
                  )
                : darkSeedScheme;
            final isDark = model.themeMode != 'claro';
            SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness:
                  isDark ? Brightness.light : Brightness.dark,
              systemNavigationBarColor:
                  amoled ? Colors.black : Colors.transparent,
              systemNavigationBarIconBrightness:
                  isDark ? Brightness.light : Brightness.dark,
              systemNavigationBarDividerColor: Colors.transparent,
            ));
            return MaterialApp(
              title: _title,
              debugShowCheckedModeBanner: false,
              builder: (context, child) {
                return Consumer<SettingModel>(
                  builder: (context, model, _) {
                    if (model.isTvMode) {
                      SystemChrome.setPreferredOrientations([
                        DeviceOrientation.landscapeLeft,
                        DeviceOrientation.landscapeRight,
                      ]);
                    } else {
                      SystemChrome.setPreferredOrientations(
                          DeviceOrientation.values);
                    }
                    final mq = MediaQuery.of(context);
                    return MediaQuery(
                      data: mq.copyWith(
                        textScaler:
                            TextScaler.linear(model.isTvMode ? 1.25 : 1.0),
                      ),
                      child: child ?? const SizedBox.shrink(),
                    );
                  },
                );
              },
              home: const _AppEntryPoint(),
              theme: buildThemeData(
                colorScheme: lightColorScheme,
                brightness: Brightness.light,
              ),
              darkTheme: buildThemeData(
                colorScheme: darkColorScheme,
                brightness: Brightness.dark,
                amoled: amoled,
              ),
              themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            );
          },
        );
      },
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({Key? key, required this.title}) : super(key: key);
  final String title;
  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> with WidgetsBindingObserver {
  int _selectedIndex = 0;

  @override
  void initState() {
    SnackBarManager.init(context);
    // W7-T1: 恢复警告 - 检测空syncedIDs但有历史刷新记录的情况
    SharedPreferences.getInstance().then((prefs) {
      final syncedIds = prefs.getString('synced_ids');
      final lastRefresh = prefs.getInt('last_refersh_unsync');
      if (syncedIds != null &&
          syncedIds == '[]' &&
          lastRefresh != null &&
          lastRefresh != 0) {
        SnackBarManager.showSnackBar("之前同步状态丢失，建议连接 WiFi 后保持应用前台以重新校验同步状态");
      }
    });
    if (!isDesktop()) {
      Connectivity().checkConnectivity().then((results) {
        stateModel.setOnline(!results.contains(ConnectivityResult.none));
      });
      Connectivity().onConnectivityChanged.listen((results) {
        stateModel.setOnline(!results.contains(ConnectivityResult.none));
      });
    }
    super.initState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      stateModel.needStopSync = true;
    } else if (state == AppLifecycleState.resumed) {
      // 息屏/切后台后回到前台：连接可能已被系统冻结失效。
      // 重置中断标志，强制探测 Go server（绕过 60s 去抖），并触发 cloud 刷新。
      stateModel.needStopSync = false;
      lastAliveTime = null;
      checkServer().then((_) {
        if (settingModel.isRemoteStorageSetted) {
          eventBus.fire(RemoteRefreshEvent(refreshUnSync: false));
        }
      });
    }
  }

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  Widget _navItem(
      int index, IconData icon, IconData selectedIcon, String label) {
    final selected = _selectedIndex == index;
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(28),
      onTap: () => _onItemTapped(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primaryContainer
              : Colors.transparent,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected ? selectedIcon : icon,
                color: selected
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurfaceVariant),
            Text(label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: selected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                )),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    initI18n(context);
    initRequestPermission(context);
    PreferredSizeWidget? appBar;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return !isDesktop()
        ? Consumer<StateModel>(
            builder: (context, model, child) => Scaffold(
              appBar: appBar,
              backgroundColor: colorScheme.surface,
              body: Column(
                children: [
                  if (!model.isOnline)
                    Container(
                      width: double.infinity,
                      color: colorScheme.errorContainer,
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                      child: Text(
                        l10n.offline,
                        textAlign: TextAlign.center,
                        style: textTheme.labelSmall
                            ?.copyWith(color: colorScheme.onErrorContainer),
                      ),
                    ),
                  Expanded(
                    child: IndexedStack(
                      index: _selectedIndex,
                      children: [
                        const HomeBody(),
                        GalleryBody(
                          useLocal: true,
                        ),
                        GalleryBody(useLocal: false),
                        Consumer<SettingModel>(
                          builder: (context, model, child) {
                            return SyncBody(
                              localFolder: model.localFolder,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: model.isSelectionMode
                  ? null
                  : SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
                        child: Container(
                          height: settingModel.isTvMode ? 84 : 64,
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(32),
                            boxShadow: const [
                              BoxShadow(
                                  blurRadius: 18,
                                  color: Colors.black26,
                                  offset: Offset(0, 6)),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _navItem(0, Icons.home_outlined, Icons.home,
                                  l10n.home),
                              _navItem(1, Icons.phone_android_outlined,
                                  Icons.phone_android, l10n.local),
                              _navItem(2, Icons.cloud_outlined, Icons.cloud,
                                  l10n.cloud),
                              _navItem(3, Icons.cloud_sync_outlined,
                                  Icons.cloud_sync, l10n.sync),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          )
        : const DesktopHomePage();
  }
}

ThemeData buildThemeData({
  required ColorScheme colorScheme,
  required Brightness brightness,
  bool amoled = false,
}) {
  return ThemeData(
    colorScheme: colorScheme,
    scaffoldBackgroundColor: amoled ? Colors.black : colorScheme.surface,
    canvasColor: amoled ? Colors.black : colorScheme.surface,
    useMaterial3: true,
    textTheme: textTheme,
    navigationBarTheme: brightness == Brightness.light
        ? buildNavigationBarThemeLight(colorScheme)
        : buildNavigationBarThemeDark(colorScheme),
    iconTheme: brightness == Brightness.light ? iconThemeLight : iconThemeDark,
    floatingActionButtonTheme: brightness == Brightness.light
        ? floatingActionButtonThemeLight
        : const FloatingActionButtonThemeData(),
    appBarTheme: buildAppBarTheme(colorScheme),
    cardTheme: buildCardTheme(colorScheme),
    listTileTheme: buildListTileTheme(colorScheme),
    chipTheme: buildChipTheme(colorScheme),
    dialogTheme: buildDialogTheme(colorScheme),
    snackBarTheme: buildSnackBarTheme(colorScheme),
    dividerTheme: buildDividerTheme(colorScheme),
    switchTheme: buildSwitchTheme(colorScheme),
    inputDecorationTheme: buildInputDecorationTheme(colorScheme),
    navigationRailTheme: buildNavigationRailTheme(colorScheme),
    bottomSheetTheme: buildBottomSheetTheme(colorScheme),
    progressIndicatorTheme: buildProgressIndicatorTheme(colorScheme),
    sliderTheme: buildSliderTheme(colorScheme),
    filledButtonTheme: buildFilledButtonTheme(colorScheme),
    textButtonTheme: buildTextButtonTheme(colorScheme),
    outlinedButtonTheme: buildOutlinedButtonTheme(colorScheme),
    segmentedButtonTheme: buildSegmentedButtonTheme(colorScheme),
    dropdownMenuTheme: buildDropdownMenuTheme(colorScheme),
    popupMenuTheme: buildPopupMenuTheme(colorScheme),
    tooltipTheme: buildTooltipTheme(colorScheme),
    badgeTheme: buildBadgeTheme(colorScheme),
  );
}
