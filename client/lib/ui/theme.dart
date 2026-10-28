import 'package:flutter/material.dart';

/// 视觉风格参考 peach（`_ref/peach/web/css/01-base.css` 与 demo.peach.video）：
/// 中性灰底、细而淡的分隔线、扁平的悬停与选中（没有水波纹）、蓝色只留给激活态。
/// 深浅两套，默认跟随系统，设置页可以手动固定。
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.ground,
    required this.surface,
    required this.sunk,
    required this.panel,
    required this.hover,
    required this.picked,
    required this.line,
    required this.lineSoft,
    required this.ink,
    required this.ink2,
    required this.muted,
    required this.accent,
    required this.badgeFill,
  });

  /// 页面底色。
  final Color ground;

  /// 不浮起的内嵌表面：筛选条、搜索框、标签。
  final Color surface;

  /// 比底色再低一档：封面加载前的占位。
  final Color sunk;

  /// 浮起的面板：侧栏、弹层。半透明，底下用模糊。
  final Color panel;

  /// 悬停时铺的那层淡色。
  final Color hover;

  /// 选中项的填充。
  final Color picked;
  final Color line;
  final Color lineSoft;

  /// 正文、次级文字、更淡的说明文字。
  final Color ink;
  final Color ink2;
  final Color muted;

  /// 唯一的强调色，只给激活态（选中的筛选、主按钮、进度条）。
  final Color accent;

  /// 封面上的角标底色。
  final Color badgeFill;

  static const radiusBadge = 4.0;
  static const radiusControl = 6.0;
  static const radiusSurface = 8.0;
  static const radiusFloating = 12.0;
  static const radiusPanel = 16.0;
  static const controlHeight = 38.0;

  static const light = AppTokens(
    ground: Color(0xFFFFFFFF),
    surface: Color(0xFFFAFAFA),
    sunk: Color(0xFFF2F2F2),
    panel: Color(0xEBFAFAFA),
    hover: Color(0x0D000000),
    picked: Color(0xFFEBEBEB),
    line: Color(0xFFE5E5E5),
    lineSoft: Color(0xFFEBEBEB),
    ink: Color(0xFF171717),
    ink2: Color(0xFF4D4D4D),
    muted: Color(0xFF666666),
    accent: Color(0xFF0095F6),
    badgeFill: Color(0xCCFFFFFF),
  );

  static const dark = AppTokens(
    ground: Color(0xFF080A0D),
    surface: Color(0xFF111418),
    sunk: Color(0xFF0B0D11),
    panel: Color(0xE6101318),
    hover: Color(0x12FFFFFF),
    picked: Color(0x17FFFFFF),
    line: Color(0xFF2C2C30),
    lineSoft: Color(0xFF1E2025),
    ink: Color(0xFFFFFFFF),
    ink2: Color(0xFFC9CDD4),
    muted: Color(0xFF9AA0A8),
    accent: Color(0xFF0095F6),
    badgeFill: Color(0xB3000000),
  );

  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>()!;

  @override
  AppTokens copyWith() => this;

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) =>
      t < 0.5 ? this : (other as AppTokens? ?? this);
}

/// 当前的深浅色模式。MaterialApp 监听它，设置页改它；启动时从 SessionStore 读回。
/// 用全局 notifier 而不是往下传回调：只有这一个开关，不值得为它引入状态管理。
final themeModeSetting = ValueNotifier<ThemeMode>(ThemeMode.system);

/// 中文字体回退：Mac 用苹方，Windows 用微软雅黑 UI，安卓用系统字体。
const _fontFallback = [
  'PingFang SC',
  'Microsoft YaHei UI',
  'Segoe UI',
  'Roboto',
  'Noto Sans CJK SC',
];

ThemeData buildTheme(Brightness brightness) {
  final t = brightness == Brightness.dark ? AppTokens.dark : AppTokens.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.accent,
    onPrimary: Colors.white,
    primaryContainer: t.picked,
    onPrimaryContainer: t.ink,
    secondary: t.ink2,
    onSecondary: t.ground,
    error: brightness == Brightness.dark
        ? const Color(0xFFFF5252)
        : const Color(0xFFC0392B),
    onError: Colors.white,
    surface: t.ground,
    onSurface: t.ink,
    onSurfaceVariant: t.muted,
    surfaceContainerHighest: t.sunk,
    surfaceContainerHigh: t.surface,
    surfaceContainer: t.surface,
    outline: t.line,
    outlineVariant: t.lineSoft,
  );
  final shapeControl = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTokens.radiusControl),
  );
  final base = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    colorScheme: scheme,
  );
  TextStyle? withFont(TextStyle? s) =>
      s?.copyWith(fontFamilyFallback: _fontFallback);
  final text = base.textTheme.apply(bodyColor: t.ink, displayColor: t.ink);

  return base.copyWith(
    extensions: [t],
    scaffoldBackgroundColor: t.ground,
    canvasColor: t.ground,
    dividerColor: t.lineSoft,
    // 不要 Material 的水波纹：悬停和按下只铺一层淡色（peach 的 --hover）
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: t.hover,
    focusColor: t.hover,
    // 安卓默认的页面切换会跟着返回手势把当前页缩小（预测性返回），松手才真正返回，用户觉得别扭。
    // 换成普通的淡入右滑；同时 AndroidManifest 关掉了系统的预测性返回
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
    textTheme: TextTheme(
      headlineMedium: withFont(
        text.headlineMedium?.copyWith(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      ),
      headlineSmall: withFont(
        text.headlineSmall?.copyWith(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      titleLarge: withFont(
        text.titleLarge?.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      titleMedium: withFont(
        text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      titleSmall: withFont(
        text.titleSmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      labelLarge: withFont(
        text.labelLarge?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      labelMedium: withFont(
        text.labelMedium?.copyWith(fontSize: 12, color: t.ink2),
      ),
      labelSmall: withFont(
        text.labelSmall?.copyWith(fontSize: 11, color: t.muted),
      ),
      bodyLarge: withFont(text.bodyLarge?.copyWith(fontSize: 15)),
      bodyMedium: withFont(
        text.bodyMedium?.copyWith(fontSize: 13, color: t.ink2),
      ),
      bodySmall: withFont(
        text.bodySmall?.copyWith(fontSize: 12, color: t.muted),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: t.ground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: t.ink,
      titleTextStyle: withFont(
        TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: t.ink),
      ),
    ),
    iconTheme: IconThemeData(color: t.ink2, size: 20),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: t.ink2,
        hoverColor: t.hover,
        shape: shapeControl,
        minimumSize: const Size(36, 36),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.ink,
        foregroundColor: t.ground,
        minimumSize: const Size(0, AppTokens.controlHeight),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: shapeControl,
        textStyle: withFont(
          const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.ink,
        side: BorderSide(color: t.line),
        minimumSize: const Size(0, AppTokens.controlHeight),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: shapeControl,
        textStyle: withFont(
          const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: t.ink2, shape: shapeControl),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.surface,
      selectedColor: t.ink,
      disabledColor: t.surface,
      side: BorderSide(color: t.line),
      shape: const StadiumBorder(),
      labelStyle: withFont(TextStyle(fontSize: 12, color: t.ink2)),
      secondaryLabelStyle: withFont(TextStyle(fontSize: 12, color: t.ground)),
      checkmarkColor: t.ground,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      showCheckmark: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: t.surface,
      hintStyle: TextStyle(color: t.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        borderSide: BorderSide(color: t.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        borderSide: BorderSide(color: t.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        borderSide: BorderSide(color: t.ink2),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        side: BorderSide(color: t.line),
      ),
      textStyle: withFont(TextStyle(fontSize: 13, color: t.ink)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusFloating),
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.panel,
      surfaceTintColor: Colors.transparent,
      indicatorColor: t.picked,
      height: 64,
      labelTextStyle: WidgetStatePropertyAll(
        withFont(TextStyle(fontSize: 11, color: t.ink2)),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.accent,
      linearTrackColor: Colors.transparent,
    ),
    listTileTheme: ListTileThemeData(iconColor: t.ink2, shape: shapeControl),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: t.ink,
      contentTextStyle: TextStyle(color: t.ground),
      behavior: SnackBarBehavior.floating,
      shape: shapeControl,
    ),
  );
}
