import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

/// 视觉风格「暗房画廊」（2026-10-28 改版，见 docs/client/structure.md「视觉风格」）：
/// - 画廊：界面退后、封面是展品。暖调的墨黑 / 纸白底，分隔线用半透明细线，内容靠留白分段。
/// - 影院：详情页用封面虚化成整片氛围光；浮在图上的控件（返回、角标）用毛玻璃。
/// - 杂志：大标题配一行拉开字距的英文小标，番号用大号粗体，读数用等宽数字。
/// 唯一的强调色是香槟金，只给主按钮、进度和选中态。深浅两套，默认跟随系统，设置页可以手动固定。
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
    required this.onAccent,
    required this.accentSoft,
    required this.badgeFill,
    required this.shadow,
  });

  /// 页面底色。
  final Color ground;

  /// 抬起一档的表面：设置分组、筛选区、分段列表。
  final Color surface;

  /// 比底色再低一档：封面加载前的占位、凹下去的底槽。
  final Color sunk;

  /// 浮起的面板（侧栏、底栏、毛玻璃按钮）。半透明，底下用模糊。
  final Color panel;

  /// 悬停时铺的那层淡色。
  final Color hover;

  /// 选中项的填充。
  final Color picked;

  /// 分隔线。用半透明而不是实色：压在封面、氛围光上也是同一种「细」。
  final Color line;
  final Color lineSoft;

  /// 正文、次级文字、更淡的说明文字。暖调，和底色同一个色相，不是纯黑纯白。
  final Color ink;
  final Color ink2;
  final Color muted;

  /// 唯一的强调色（香槟金），只给主按钮、进度条、选中的小圆点。
  final Color accent;

  /// 强调色上的文字。
  final Color onAccent;

  /// 强调色的淡底：选中的分段、提示条。
  final Color accentSoft;

  /// 封面上的角标底色（配合模糊）。
  final Color badgeFill;

  /// 卡片悬停、封面浮起时的投影色。
  final Color shadow;

  static const radiusBadge = 5.0;
  static const radiusControl = 10.0;
  static const radiusSurface = 10.0;
  static const radiusFloating = 16.0;
  static const radiusPanel = 20.0;
  static const controlHeight = 40.0;

  /// 毛玻璃的模糊半径。
  static const glassBlur = 18.0;

  static const light = AppTokens(
    ground: Color(0xFFF6F4F0),
    surface: Color(0xFFFFFFFF),
    sunk: Color(0xFFEAE6DF),
    panel: Color(0xD9FBFAF7),
    hover: Color(0x0D1A1612),
    picked: Color(0x141A1612),
    line: Color(0x241A1612),
    lineSoft: Color(0x141A1612),
    ink: Color(0xFF1A1714),
    ink2: Color(0xFF4A453E),
    muted: Color(0xFF8B8479),
    accent: Color(0xFF9A7445),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0x1F9A7445),
    badgeFill: Color(0x8C000000),
    shadow: Color(0x2E3A2A18),
  );

  static const dark = AppTokens(
    ground: Color(0xFF0C0C0D),
    surface: Color(0xFF151516),
    sunk: Color(0xFF1B1B1D),
    panel: Color(0xC7141415),
    hover: Color(0x0FFFF8EE),
    picked: Color(0x1AFFF8EE),
    line: Color(0x1FFFF8EE),
    lineSoft: Color(0x12FFF8EE),
    ink: Color(0xFFF4F0E8),
    ink2: Color(0xFFBFB9AF),
    muted: Color(0xFF7F7A72),
    accent: Color(0xFFD9B98A),
    onAccent: Color(0xFF1C160D),
    accentSoft: Color(0x24D9B98A),
    badgeFill: Color(0x8C000000),
    shadow: Color(0x99000000),
  );

  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>()!;

  @override
  AppTokens copyWith() => this;

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) =>
      t < 0.5 ? this : (other as AppTokens? ?? this);
}

/// 毛玻璃：模糊底下的内容再铺一层半透明色。返回按钮、侧栏、底栏、封面角标共用。
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = AppTokens.radiusFloating,
    this.color,
    this.border = true,
    this.blur = AppTokens.glassBlur,
    this.shape = BoxShape.rectangle,
  });

  final Widget child;
  final double radius;
  final Color? color;
  final bool border;
  final double blur;
  final BoxShape shape;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final decoration = BoxDecoration(
      color: color ?? t.panel,
      shape: shape,
      borderRadius: shape == BoxShape.circle
          ? null
          : BorderRadius.circular(radius),
      border: border ? Border.all(color: t.line, width: 0.8) : null,
    );
    // 安卓（含 Quest）上不做实时模糊：Quest 渲染分辨率高，BackdropFilter 每帧都要重算，
    // 换成更不透明的同色，看起来仍是同一种「浮在上面」的面板
    final Widget filtered = cheapGlass
        ? DecoratedBox(
            decoration: decoration.copyWith(
              color: (color ?? t.panel).withValues(alpha: 0.92),
            ),
            child: child,
          )
        : BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            child: DecoratedBox(decoration: decoration, child: child),
          );
    return shape == BoxShape.circle
        ? ClipOval(child: filtered)
        : ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: filtered,
          );
  }
}

/// 不做实时模糊的平台：安卓手机和 Quest（都是安卓版）。其他平台照常模糊。
bool get cheapGlass => defaultTargetPlatform == TargetPlatform.android;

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

/// 英文小标（页面大标题上方那行 HOME、LIBRARY）：小字号、拉开字距、淡色。
TextStyle eyebrowStyle(AppTokens t) => TextStyle(
  fontSize: 10.5,
  fontWeight: FontWeight.w600,
  letterSpacing: 2.4,
  color: t.muted,
  fontFamilyFallback: _fontFallback,
);

ThemeData buildTheme(Brightness brightness) {
  final t = brightness == Brightness.dark ? AppTokens.dark : AppTokens.light;
  final error = brightness == Brightness.dark
      ? const Color(0xFFFF6B5E)
      : const Color(0xFFB8392B);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.accent,
    onPrimary: t.onAccent,
    primaryContainer: t.accentSoft,
    onPrimaryContainer: t.ink,
    secondary: t.ink2,
    onSecondary: t.ground,
    error: error,
    onError: Colors.white,
    surface: t.ground,
    onSurface: t.ink,
    onSurfaceVariant: t.muted,
    surfaceContainerHighest: t.sunk,
    surfaceContainerHigh: t.surface,
    surfaceContainer: t.surface,
    surfaceContainerLow: t.surface,
    outline: t.line,
    outlineVariant: t.lineSoft,
  );
  const pill = StadiumBorder();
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
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppTokens.radiusControl),
    borderSide: BorderSide(color: t.line),
  );

  return base.copyWith(
    extensions: [t],
    scaffoldBackgroundColor: t.ground,
    canvasColor: t.ground,
    dividerColor: t.lineSoft,
    dividerTheme: DividerThemeData(color: t.lineSoft, thickness: 0.8),
    // 不要 Material 的水波纹：悬停和按下只铺一层淡色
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
      // 页面大标题：中文粗体，字距收一点，杂志感来自它和上方英文小标的对比
      headlineMedium: withFont(
        text.headlineMedium?.copyWith(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          height: 1.15,
        ),
      ),
      headlineSmall: withFont(
        text.headlineSmall?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      titleLarge: withFont(
        text.titleLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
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
        text.bodyMedium?.copyWith(fontSize: 13, color: t.ink2, height: 1.45),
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
        shape: const CircleBorder(),
        minimumSize: const Size(38, 38),
      ),
    ),
    // 按钮一律胶囊：主按钮是香槟金实心，次按钮是细线
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.accent,
        foregroundColor: t.onAccent,
        disabledBackgroundColor: t.picked,
        disabledForegroundColor: t.muted,
        minimumSize: const Size(0, AppTokens.controlHeight),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: pill,
        elevation: 0,
        textStyle: withFont(
          const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.ink,
        side: BorderSide(color: t.line),
        minimumSize: const Size(0, AppTokens.controlHeight),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: pill,
        textStyle: withFont(
          const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.ink2,
        shape: pill,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: withFont(
          const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: t.ink,
      disabledColor: t.surface,
      side: BorderSide(color: t.line),
      shape: pill,
      labelStyle: withFont(TextStyle(fontSize: 12, color: t.ink2)),
      secondaryLabelStyle: withFont(TextStyle(fontSize: 12, color: t.ground)),
      checkmarkColor: t.ground,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      showCheckmark: false,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(t.onAccent),
      side: BorderSide(color: t.muted, width: 1.2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.onAccent : t.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : t.sunk,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : t.line,
      ),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : t.muted,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: t.surface,
      hintStyle: TextStyle(color: t.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: t.accent, width: 1.2),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: t.shadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        side: BorderSide(color: t.line),
      ),
      textStyle: withFont(TextStyle(fontSize: 13, color: t.ink)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusPanel),
        side: BorderSide(color: t.lineSoft),
      ),
      titleTextStyle: withFont(
        TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: t.ink),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: t.line,
      dragHandleSize: const Size(36, 4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusPanel),
        ),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.accent,
      linearTrackColor: Colors.transparent,
      circularTrackColor: Colors.transparent,
    ),
    listTileTheme: ListTileThemeData(iconColor: t.ink2, shape: shapeControl),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: t.ink,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: withFont(TextStyle(fontSize: 12, color: t.ground)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: t.ink,
      contentTextStyle: withFont(TextStyle(color: t.ground, fontSize: 13)),
      behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder(),
      actionTextColor: t.accent,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(t.line),
      radius: const Radius.circular(99),
      thickness: const WidgetStatePropertyAll(5),
    ),
  );
}
