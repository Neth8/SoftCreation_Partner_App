import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api.dart';
import 'widgets/citypak_tracking_dialog.dart';
import 'widgets/local_ai_chat_button.dart';
import 'widgets/sample_requests_tab.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final isDark = prefs.getBool('spgs_dark_mode') ?? false;
  runApp(PartnerApp(initialDarkMode: isDark));
}

// -------------------------------------------------------------
// Telegram-Style Expanding Circular Reveal Clipper
// -------------------------------------------------------------
class CircleRevealClipper extends CustomClipper<Path> {
  final Offset center;
  final double fraction;
  final double maxRadius;

  CircleRevealClipper({
    required this.center,
    required this.fraction,
    required this.maxRadius,
  });

  @override
  Path getClip(Size size) {
    final path = Path();
    final radius = maxRadius * fraction;
    path.addOval(Rect.fromCircle(center: center, radius: radius));
    return path;
  }

  @override
  bool shouldReclip(covariant CircleRevealClipper oldClipper) {
    return oldClipper.fraction != fraction ||
        oldClipper.center != center ||
        oldClipper.maxRadius != maxRadius;
  }
}

// -------------------------------------------------------------
// Telegram-Style Clean Sun/Moon Theme Toggle (No outer circle)
// -------------------------------------------------------------
class ThemeRipplePainter extends CustomPainter {
  final Offset center;
  final double progress;
  final double maxRadius;
  final Color glowColor;

  ThemeRipplePainter({
    required this.center,
    required this.progress,
    required this.maxRadius,
    required this.glowColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1.0) return;
    final radius = Curves.easeOutCubic.transform(progress) * maxRadius;
    final opacity = (1.0 - progress) * 0.28;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          glowColor.withValues(alpha: opacity),
          glowColor.withValues(alpha: opacity * 0.35),
          Colors.transparent,
        ],
        stops: const [0.0, 0.65, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius.clamp(1.0, maxRadius * 1.5)));
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant ThemeRipplePainter old) {
    return old.progress != progress || old.glowColor != glowColor || old.center != center;
  }
}

class TelegramThemeToggle extends StatefulWidget {
  final bool isDark;
  final void Function([Offset? tapPosition]) onToggle;
  const TelegramThemeToggle({super.key, required this.isDark, required this.onToggle});

  @override
  State<TelegramThemeToggle> createState() => _TelegramThemeToggleState();
}

class _TelegramThemeToggleState extends State<TelegramThemeToggle> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _rotation;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
      value: widget.isDark ? 1.0 : 0.0,
    );
    _rotation = Tween<double>(begin: 0.0, end: 0.5).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutBack),
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween<double>(begin: 1.0, end: 0.70), weight: 50),
      TweenSequenceItem(tween: Tween<double>(begin: 0.70, end: 1.0), weight: 50),
    ]).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant TelegramThemeToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isDark != oldWidget.isDark) {
      if (widget.isDark) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (btnCtx) {
        return IconButton(
          tooltip: widget.isDark ? 'Switch to light mode' : 'Switch to dark mode',
          splashRadius: 22,
          onPressed: () {
            HapticFeedback.lightImpact();
            Offset? pos;
            try {
              final box = btnCtx.findRenderObject() as RenderBox?;
              if (box != null && box.hasSize) {
                pos = box.localToGlobal(box.size.center(Offset.zero));
              }
            } catch (_) {}
            widget.onToggle(pos);
          },
      icon: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Transform.rotate(
            angle: _rotation.value * 3.141592653589793 * 2,
            child: Transform.scale(
              scale: _scale.value,
              child: Icon(
                widget.isDark ? Icons.nightlight_round : Icons.wb_sunny_rounded,
                key: ValueKey(widget.isDark),
                size: 24,
                color: widget.isDark ? Colors.white : const Color(0xFF17191A),
              ),
            ),
          );
        },
      ),
    );
      },
    );
  }
}

// -------------------------------------------------------------
// Theme Definitions
// -------------------------------------------------------------
const mint = Color(0xFFE6F2EA);
const sea = Color(0xFF127E72);
const ink = Color(0xFF17191A);
final money = NumberFormat.currency(locale: 'en_LK', symbol: 'LKR ', decimalDigits: 2);

class AppTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF8FAF7),
      textTheme: GoogleFonts.dmSansTextTheme(ThemeData.light().textTheme),
      colorScheme: ColorScheme.fromSeed(
        seedColor: sea,
        brightness: Brightness.light,
        surface: const Color(0xFFF8FAF7),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0xFFE6EFE8), width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFE5ECE6), width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: sea, width: 1.6),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
          textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
      ),
    );
  }

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0F1412),
      textTheme: GoogleFonts.dmSansTextTheme(ThemeData.dark().textTheme),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF26C4AF),
        brightness: Brightness.dark,
        surface: const Color(0xFF161F1C),
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF161F1C),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0xFF24322C), width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF1B2622),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFF273832), width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFF26C4AF), width: 1.6),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF26C4AF),
          foregroundColor: const Color(0xFF0C1D18),
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
          textStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------
// Root Partner App with Telegram Theme Transition
// -------------------------------------------------------------
class PartnerApp extends StatefulWidget {
  final bool initialDarkMode;
  const PartnerApp({super.key, this.initialDarkMode = false});

  @override
  State<PartnerApp> createState() => _PartnerAppState();
}

class _PartnerAppState extends State<PartnerApp> with SingleTickerProviderStateMixin {
  late bool isDark;
  late final AnimationController _circleAnim;
  final GlobalKey _screenRepaintKey = GlobalKey();
  ui.Image? _oldThemeImage;
  Offset _toggleCenter = const Offset(360, 50);
  Color _expandingCircleColor = const Color(0xFF0F1412);
  bool _expanding = false;

  @override
  void initState() {
    super.initState();
    isDark = widget.initialDarkMode;
    _updateSystemUi(isDark);
    _circleAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
    _circleAnim.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() => _expanding = false);
        _oldThemeImage?.dispose();
        _oldThemeImage = null;
        _circleAnim.reset();
      }
    });
  }

  void _updateSystemUi(bool dark) {
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: dark ? const Color(0xFF0F1412) : const Color(0xFFF8FAF7),
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
    ));
  }

  void _toggleTheme([Offset? tapPosition]) async {
    if (_expanding) return;
    HapticFeedback.lightImpact();

    try {
      final boundary = _screenRepaintKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary != null) {
        final pixelRatio = WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
        final image = await boundary.toImage(pixelRatio: pixelRatio);
        _oldThemeImage?.dispose();
        _oldThemeImage = image;
      }
    } catch (_) {
      _oldThemeImage = null;
    }

    final nextDark = !isDark;
    final size = WidgetsBinding.instance.platformDispatcher.views.first.physicalSize /
        WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
    _toggleCenter = tapPosition ?? Offset(size.width - 42, 54);
    _expandingCircleColor = nextDark ? const Color(0xFF1E3A33) : const Color(0xFFE4F3ED);

    setState(() {
      isDark = nextDark;
      _expanding = true;
    });

    _updateSystemUi(nextDark);
    SharedPreferences.getInstance().then((p) => p.setBool('spgs_dark_mode', nextDark));
    _circleAnim.forward(from: 0.0);
  }

  @override
  void dispose() {
    _oldThemeImage?.dispose();
    _oldThemeImage = null;
    _circleAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = isDark ? AppTheme.dark() : AppTheme.light();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Softcreation Partner',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) {
        final size = MediaQuery.of(context).size;
        final d1 = math.sqrt(_toggleCenter.dx * _toggleCenter.dx + _toggleCenter.dy * _toggleCenter.dy);
        final d2 = math.sqrt(math.pow(size.width - _toggleCenter.dx, 2) + _toggleCenter.dy * _toggleCenter.dy);
        final d3 = math.sqrt(_toggleCenter.dx * _toggleCenter.dx + math.pow(size.height - _toggleCenter.dy, 2));
        final d4 = math.sqrt(math.pow(size.width - _toggleCenter.dx, 2) + math.pow(size.height - _toggleCenter.dy, 2));
        final maxRadius = math.max(math.max(d1, d2), math.max(d3, d4)) + 14.0;

        final currentChild = Theme(
          data: theme,
          child: child ?? const SizedBox.shrink(),
        );

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
            statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: isDark ? const Color(0xFF0F1412) : const Color(0xFFF8FAF7),
            systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarDividerColor: Colors.transparent,
          ),
          child: Stack(
            children: [
              if (_expanding && _oldThemeImage != null)
                Positioned.fill(
                  child: RawImage(
                    image: _oldThemeImage,
                    fit: BoxFit.cover,
                  ),
                ),
              if (_expanding && _oldThemeImage != null)
                AnimatedBuilder(
                  animation: _circleAnim,
                  child: RepaintBoundary(
                    key: _screenRepaintKey,
                    child: currentChild,
                  ),
                  builder: (context, animChild) {
                    final fraction = Curves.easeInOutCubic.transform(_circleAnim.value);
                    return ClipPath(
                      clipper: CircleRevealClipper(
                        center: _toggleCenter,
                        fraction: fraction,
                        maxRadius: maxRadius,
                      ),
                      child: animChild,
                    );
                  },
                )
              else
                RepaintBoundary(
                  key: _screenRepaintKey,
                  child: Stack(
                    children: [
                      currentChild,
                      if (_expanding)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedBuilder(
                              animation: _circleAnim,
                              builder: (context, _) {
                                return CustomPaint(
                                  painter: ThemeRipplePainter(
                                    center: _toggleCenter,
                                    progress: _circleAnim.value,
                                    maxRadius: maxRadius,
                                    glowColor: _expandingCircleColor,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
      home: Root(isDark: isDark, onToggleTheme: _toggleTheme),
    );
  }
}

class Root extends StatefulWidget {
  final bool isDark;
  final void Function([Offset? tapPosition]) onToggleTheme;
  const Root({super.key, required this.isDark, required this.onToggleTheme});

  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  final api = PartnerApi();
  bool loading = true;
  bool logged = false;

  @override
  void initState() {
    super.initState();
    api.restore().then((v) {
      if (mounted) setState(() { logged = v; loading = false; });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (logged) {
      return Home(
        api: api,
        isDark: widget.isDark,
        onToggleTheme: widget.onToggleTheme,
        onLogout: () async {
          await api.logout();
          if (mounted) setState(() => logged = false);
        },
      );
    }
    return Login(
      api: api,
      isDark: widget.isDark,
      onToggleTheme: widget.onToggleTheme,
      onLogin: () => setState(() => logged = true),
    );
  }
}

// -------------------------------------------------------------
// Login Screen (Transparent Status Bar)
// -------------------------------------------------------------
class Login extends StatefulWidget {
  final PartnerApi api;
  final bool isDark;
  final void Function([Offset? tapPosition]) onToggleTheme;
  final VoidCallback onLogin;

  const Login({
    super.key,
    required this.api,
    required this.isDark,
    required this.onToggleTheme,
    required this.onLogin,
  });

  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> with TickerProviderStateMixin {
  final user = TextEditingController();
  final pass = TextEditingController();
  final formKey = GlobalKey<FormState>();
  final ScrollController _scrollController = ScrollController();
  late final AnimationController entrance;
  late final AnimationController iconAnim;
  late final Animation<double> fade;
  late final Animation<Offset> rise;
  bool showLoginForm = false;
  bool remember = true;
  bool busy = false;
  bool hidden = true;
  String? error;

  @override
  void initState() {
    super.initState();
    entrance = AnimationController(vsync: this, duration: const Duration(milliseconds: 780));
    iconAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800))..repeat();
    fade = CurvedAnimation(parent: entrance, curve: Curves.easeOutCubic);
    rise = Tween<Offset>(begin: const Offset(0, .07), end: Offset.zero).animate(fade);
    entrance.forward();
    widget.api.rememberedUsername().then((value) {
      if (mounted) {
        user.text = value;
        setState(() => remember = value.isNotEmpty);
      }
    });
  }

  @override
  void dispose() {
    entrance.dispose();
    iconAnim.dispose();
    _scrollController.dispose();
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (busy || !(formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() { busy = true; error = null; });
    try {
      await widget.api.login(user.text.trim(), pass.text, remember);
      if (mounted) widget.onLogin();
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _productBadge(IconData icon, String name, Color color, int chipIndex) {
    return AnimatedBuilder(
      animation: iconAnim,
      builder: (context, child) {
        final t = iconAnim.value;
        final dy = math.sin((t * 2 * math.pi) + (chipIndex * 1.2)) * 1.8;
        return Transform.translate(
          offset: Offset(0, dy),
          child: child,
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .15),
          border: Border.all(color: Colors.white.withValues(alpha: .22)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Widget _hero() {
    return Container(
      height: 198,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F3D35), Color(0xFF0D7A68), Color(0xFF149C86)],
        ),
        boxShadow: const [BoxShadow(color: Color(0x22127E72), blurRadius: 24, offset: Offset(0, 12))],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -55,
            top: -105,
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: .12), width: 35),
              ),
            ),
          ),
          Positioned(
            right: 22,
            top: 36,
            child: AnimatedBuilder(
              animation: iconAnim,
              builder: (context, child) {
                final t = iconAnim.value;
                final dy = math.sin(t * 2 * math.pi) * 3.5;
                final rot = -0.11 + (math.sin(t * 2 * math.pi) * 0.02);
                return Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.rotate(
                    angle: rot,
                    child: child,
                  ),
                );
              },
              child: Container(
                width: 93,
                height: 103,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 8))],
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.qr_code_2_rounded, color: Color(0xFF153D38), size: 56),
                    SizedBox(height: 3),
                    Text(
                      'SC • LABEL',
                      style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: Color(0xFF153D38), letterSpacing: 0.6),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'APPROVED PRICES • PARTNER PORTAL',
                  style: TextStyle(color: Color(0xFFC9F4E9), fontSize: 9.5, letterSpacing: 1.15, fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 27,
                      height: 1.14,
                      letterSpacing: -.6,
                    ),
                    children: [
                      const TextSpan(
                        text: 'Your business.\nBetter connect',
                        style: TextStyle(color: Colors.white),
                      ),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                          margin: const EdgeInsets.only(left: 3),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(7),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Text(
                            'ed.',
                            style: TextStyle(
                              color: Color(0xFF17191A),
                              fontWeight: FontWeight.w900,
                              fontSize: 22,
                              letterSpacing: -.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    _productBadge(Icons.local_offer_outlined, 'Labels', const Color(0xFFC7FFDB), 0),
                    _productBadge(Icons.print_outlined, 'Printers', const Color(0xFFFFE5B8), 1),
                    _productBadge(Icons.qr_code_scanner_rounded, 'Scanners', const Color(0xFFD7E3FF), 2),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _animatedIcon({
    required int index,
    required IconData icon,
    required Color accent,
    required bool isDark,
  }) {
    return AnimatedBuilder(
      animation: iconAnim,
      builder: (context, _) {
        final t = iconAnim.value;
        Widget animatedChild;
        BoxDecoration boxDecoration;

        if (index == 0) {
          // Locked PI Unit Prices: Pulsing seal with breathing aura
          final scale = 1.0 + 0.10 * math.sin(t * 2 * math.pi);
          final glowAlpha = 0.12 + 0.12 * ((math.sin(t * 2 * math.pi) + 1) / 2);
          boxDecoration = BoxDecoration(
            color: accent.withValues(alpha: isDark ? 0.20 : 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: glowAlpha * 1.5), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: glowAlpha * 0.7),
                blurRadius: 10,
                spreadRadius: 1,
              ),
            ],
          );
          animatedChild = Transform.scale(
            scale: scale,
            child: Icon(icon, color: accent, size: 21),
          );
        } else if (index == 1) {
          // Multi-Customer Delivery Allocation: Horizontal route sway
          final dx = 3.2 * math.sin(t * 2 * math.pi);
          final rot = 0.05 * math.sin(t * 2 * math.pi);
          boxDecoration = BoxDecoration(
            color: accent.withValues(alpha: isDark ? 0.20 : 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.22), width: 1.2),
          );
          animatedChild = Transform.translate(
            offset: Offset(dx, 0),
            child: Transform.rotate(
              angle: rot,
              child: Icon(icon, color: accent, size: 21),
            ),
          );
        } else {
          // Real-Time ERP Sync: Snappy electric heartbeat pulse with periodic flash
          final pulse = math.pow((math.sin(t * 3 * math.pi) + 1) / 2, 3).toDouble();
          final scale = 1.0 + 0.18 * pulse;
          final glow = 0.12 + 0.28 * pulse;
          boxDecoration = BoxDecoration(
            color: accent.withValues(alpha: isDark ? (0.18 + 0.20 * pulse) : (0.12 + 0.18 * pulse)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.25 + 0.35 * pulse), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: glow * 0.8),
                blurRadius: 12 + 6 * pulse,
                spreadRadius: pulse * 2,
              ),
            ],
          );
          animatedChild = Transform.scale(
            scale: scale,
            child: Icon(icon, color: accent, size: 21),
          );
        }

        return Container(
          width: 44,
          height: 44,
          decoration: boxDecoration,
          alignment: Alignment.center,
          child: animatedChild,
        );
      },
    );
  }

  Widget _introFeatureCard({
    required int index,
    required IconData icon,
    required String title,
    required String desc,
    required bool isDark,
  }) {
    final cardBg = isDark ? const Color(0xFF16201D) : Colors.white;
    final borderColor = isDark ? const Color(0xFF26352F) : const Color(0xFFE5EDE8);
    final accent = isDark ? const Color(0xFF26C4AF) : sea;

    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: isDark ? const Color(0x18000000) : const Color(0x0A244A3E),
            blurRadius: 12,
            offset: const Offset(0, 4),
          )
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _animatedIcon(index: index, icon: icon, accent: accent, isDark: isDark),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: isDark ? const Color(0xFFF0F5F2) : const Color(0xFF1A2925),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: isDark ? const Color(0xFF90A39B) : const Color(0xFF6B7B74),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBranding(bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: iconAnim,
          builder: (context, child) {
            final t = iconAnim.value;
            final dy = (1.0 - math.sin(t * 2 * math.pi)) * 2.0;
            final scale = 1.0 + (math.sin(t * 2 * math.pi) * 0.025);
            return Transform.translate(
              offset: Offset(0, dy),
              child: Transform.scale(
                scale: scale,
                child: Container(
                  width: 86,
                  height: 86,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isDark ? const Color(0xFF162520) : const Color(0xFFE2F4EE),
                    border: Border.all(
                      color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .38),
                      width: 1.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: isDark ? .24 : .18),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Image.asset('assets/leaf.png', fit: BoxFit.contain),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        Center(
          child: Semantics(
            label: 'Softcreation company logo',
            child: Image.asset(
              'assets/softcreation-logo.png',
              height: 44,
              width: 210,
              fit: BoxFit.contain,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .28),
              width: 1.2,
            ),
          ),
          child: Text(
            'PARTNER PORTAL • APPROVED PRICES',
            style: TextStyle(
              color: isDark ? const Color(0xFF38D9BA) : sea,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.25,
            ),
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  Widget _buildTopBar(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          AnimatedOpacity(
            opacity: showLoginForm ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: IconButton(
              tooltip: 'Back to introduction',
              icon: Icon(
                Icons.arrow_back_rounded,
                color: isDark ? Colors.white : const Color(0xFF17191A),
                size: 24,
              ),
              onPressed: showLoginForm
                  ? () {
                      FocusScope.of(context).unfocus();
                      setState(() => showLoginForm = false);
                      _scrollController.animateTo(0.0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
                    }
                  : null,
            ),
          ),
          TelegramThemeToggle(isDark: isDark, onToggle: widget.onToggleTheme),
        ],
      ),
    );
  }

  Widget _buildIntroView(bool isDark) {
    return Column(
      key: const ValueKey('intro_content_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _hero(),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Partner Capabilities',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: isDark ? const Color(0xFFF0F5F2) : const Color(0xFF1A2925),
                  letterSpacing: -.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Direct ordering with pre-approved rates and production tracking.',
                style: TextStyle(
                  color: isDark ? const Color(0xFF90A39B) : const Color(0xFF74837D),
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _introFeatureCard(
          index: 0,
          icon: Icons.verified_outlined,
          title: 'Locked PI Unit Prices',
          desc: '100% desk parity with approved Proforma Invoices. No manual recalculations needed.',
          isDark: isDark,
        ),
        _introFeatureCard(
          index: 1,
          icon: Icons.alt_route_rounded,
          title: 'Multi-Customer Delivery Allocation',
          desc: 'Allocate quantities across primary and multiple separate recipient locations in one single order.',
          isDark: isDark,
        ),
        _introFeatureCard(
          index: 2,
          icon: Icons.bolt_rounded,
          title: 'Real-Time ERP Sync',
          desc: 'Instant dispatch straight into factory manufacturing and order management.',
          isDark: isDark,
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: () {
              setState(() => showLoginForm = true);
              _scrollController.animateTo(0.0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? const Color(0xFF26C4AF) : sea,
              foregroundColor: Colors.white,
              elevation: 4,
              shadowColor: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.login_rounded, size: 20),
                SizedBox(width: 10),
                Text('Login to Partner Portal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                SizedBox(width: 8),
                Icon(Icons.arrow_forward_rounded, size: 18),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            'SoftCreation (Pvt) Ltd • Authorized Partner Access',
            style: TextStyle(
              fontSize: 11,
              color: isDark ? const Color(0xFF6B7E76) : const Color(0xFF8B9B94),
            ),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildLoginForm(bool isDark) {
    return Form(
      key: formKey,
      child: Column(
        key: const ValueKey('login_form_content_view'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Welcome back',
                  style: TextStyle(
                    fontSize: 29,
                    height: 1.1,
                    fontWeight: FontWeight.w900,
                    color: isDark ? const Color(0xFFF0F5F2) : const Color(0xFF1A2925),
                    letterSpacing: -.8,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sign in to view approved prices and place repeat sales orders.',
                  style: TextStyle(
                    color: isDark ? const Color(0xFF90A39B) : const Color(0xFF74837D),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.fromLTRB(19, 21, 19, 19),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF17201D) : Colors.white,
              borderRadius: BorderRadius.circular(25),
              border: Border.all(color: isDark ? const Color(0xFF26352F) : const Color(0xFFE8EFEB)),
              boxShadow: [
                BoxShadow(
                  color: isDark ? const Color(0x22000000) : const Color(0x0D244A3E),
                  blurRadius: 20,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ACCOUNT ACCESS',
                  style: TextStyle(
                    color: isDark ? const Color(0xFF26C4AF) : const Color(0xFF187B6A),
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.25,
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: user,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username],
                  validator: (v) => v == null || v.trim().isEmpty ? 'Enter your partner username' : null,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 13),
                TextFormField(
                  controller: pass,
                  obscureText: hidden,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _signIn(),
                  validator: (v) => v == null || v.isEmpty ? 'Enter your password' : null,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => hidden = !hidden),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => setState(() => remember = !remember),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Checkbox(
                          value: remember,
                          activeColor: isDark ? const Color(0xFF26C4AF) : sea,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                          onChanged: (v) => setState(() => remember = v ?? true),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Remember me on this device',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? const Color(0xFFE0EBE6) : const Color(0xFF1E2824),
                                ),
                              ),
                              Text(
                                'Saves session securely for 30 days',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? const Color(0xFF8B9E96) : const Color(0xFF708078),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFECEC),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, color: Color(0xFFC92A2A), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            error!,
                            style: const TextStyle(color: Color(0xFFC92A2A), fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: busy ? null : _signIn,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isDark ? const Color(0xFF26C4AF) : sea,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: busy
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.login_rounded, size: 19),
                              SizedBox(width: 8),
                              Text('Sign In', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: TextButton.icon(
              onPressed: () {
                FocusScope.of(context).unfocus();
                setState(() => showLoginForm = false);
                _scrollController.animateTo(0.0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
              },
              icon: Icon(Icons.arrow_back_rounded, size: 16, color: isDark ? const Color(0xFF26C4AF) : sea),
              label: Text('Back to Introduction', style: TextStyle(color: isDark ? const Color(0xFF26C4AF) : sea, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final bg = isDark ? const Color(0xFF0F1412) : const Color(0xFFF8FAF7);
    final bottom = MediaQuery.of(context).viewInsets.bottom;

    return PopScope(
      canPop: !showLoginForm,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && showLoginForm) {
          setState(() => showLoginForm = false);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: bg,
          systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: bg,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 450),
                child: Column(
                  children: [
                    _buildTopBar(isDark),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        clipBehavior: Clip.none,
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(20, 4, 20, bottom > 0 ? 16 : 24),
                        child: FadeTransition(
                          opacity: fade,
                          child: SlideTransition(
                            position: rise,
                            child: Column(
                              children: [
                                _buildTopBranding(isDark),
                                AnimatedCrossFade(
                                  firstChild: _buildIntroView(isDark),
                                  secondChild: _buildLoginForm(isDark),
                                  crossFadeState: showLoginForm ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                                  duration: const Duration(milliseconds: 300),
                                  firstCurve: Curves.easeInOutCubic,
                                  secondCurve: Curves.easeInOutCubic,
                                  sizeCurve: Curves.easeInOutCubic,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------
// Main Home View with 4 Core Tabs & Reactive Customer Selection
// -------------------------------------------------------------
class Home extends StatefulWidget {
  final PartnerApi api;
  final bool isDark;
  final void Function([Offset? tapPosition]) onToggleTheme;
  final VoidCallback onLogout;

  const Home({
    super.key,
    required this.api,
    required this.isDark,
    required this.onToggleTheme,
    required this.onLogout,
  });

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  int pricePage = 0;
  int orderPage = 0;
  int requestPage = 0;
  int paymentPage = 0;
  int pendingSampleCount = 0;
  int orderSubTab = 0; // 0: Orders, 1: Payments
  static const int pageSize = 8;
  bool busy = true;
  bool switchingCustomer = false;
  bool _hasPromptedIntroducer = false;
  String? error;
  String search = '';
  String orderSearch = '';
  String requestSearch = '';
  String paymentSearch = '';
  String customerId = '';
  List<dynamic> customers = [];
  List<dynamic> items = [];
  List<dynamic> orders = [];
  List<dynamic> requests = [];
  List<dynamic> payments = [];
  List<Map<String, dynamic>> priceCategories = [];
  List<Map<String, dynamic>> devices = [];
  List<Map<String, dynamic>> supplies = [];
  Map<String, dynamic> pricing = {};
  final Map<String, int> cart = {};

  bool get isAdmin =>
      '${widget.api.user?['role']}'.toLowerCase() == 'admin';

  bool get isIntroducer =>
      widget.api.user?['isIntroducer'] == true ||
      '${widget.api.user?['companyLinkType']}'.toLowerCase() == 'introducer' ||
      (customers.isNotEmpty && !isAdmin);

  static const paletteLight = [
    Color(0xFFE3F2EC), Color(0xFFEAF0FF), Color(0xFFFFEEDC),
    Color(0xFFF4EAFE), Color(0xFFFFE9EE), Color(0xFFE2F4F7),
  ];
  static const paletteDark = [
    Color(0xFF1A332B), Color(0xFF1B2A3E), Color(0xFF38291A),
    Color(0xFF2C1C3D), Color(0xFF381B24), Color(0xFF1B3135),
  ];
  static const accentsLight = [
    Color(0xFF167B65), Color(0xFF486CC9), Color(0xFFB66A20),
    Color(0xFF8652B9), Color(0xFFC45173), Color(0xFF23869A),
  ];
  static const accentsDark = [
    Color(0xFF38D9BA), Color(0xFF6B92F2), Color(0xFFF29B43),
    Color(0xFFB684F0), Color(0xFFF4799D), Color(0xFF4AC4DB),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.api.priceCategories.isNotEmpty) {
      priceCategories = List<Map<String, dynamic>>.from(widget.api.priceCategories);
    }
    if (widget.api.devices.isNotEmpty) {
      devices = List<Map<String, dynamic>>.from(widget.api.devices);
    }
    if (widget.api.supplies.isNotEmpty) {
      supplies = List<Map<String, dynamic>>.from(widget.api.supplies);
    }
    if (widget.api.pricing.isNotEmpty) {
      pricing = Map<String, dynamic>.from(widget.api.pricing);
    }
    refresh();
  }

  Future<List<dynamic>> _fetchPaymentsSafe(String cId, String cName, List<dynamic> currentOrders) async {
    try {
      final res = await widget.api.call('payments', {'customerId': cId, 'customerName': cName});
      if (res is Map && res['payments'] is List && (res['payments'] as List).isNotEmpty) {
        return List<dynamic>.from(res['payments']);
      }
    } catch (_) {
      // Ignored: gracefully fall back if payments action is not yet deployed to cloud edge function
    }

    // Synthesize payment items from order history so UI works seamlessly even before edge function deployment
    final List<dynamic> synthesized = [];
    final Set<String> seen = {};
    for (final o in currentOrders) {
      if (o is! Map) continue;
      final soNo = _value(o['soNo'], 'Order');
      final pList = (o['payments'] is List) ? (o['payments'] as List) : [];
      for (final p in pList) {
        if (p is Map) {
          final pid = '${p['paymentId'] ?? p['paymentNo'] ?? ''}';
          if (pid.isNotEmpty && !seen.contains(pid)) {
            seen.add(pid);
            synthesized.add({
              'id': pid,
              'payment_no': p['paymentNo'] ?? pid,
              'amount': p['allocatedAmount'] ?? 0,
              'date': p['date'] ?? o['date'],
              'note': p['note'] ?? '',
              'receipt_file': p['receipt'] ?? {},
              'linked_orders': [{'orderId': o['id'], 'soNo': soNo, 'allocatedAmount': p['allocatedAmount']}],
              'created_by': 'User',
              'created_at': p['date'] ?? o['date'],
            });
          }
        }
      }
      final rList = (o['receiptAttachments'] is List) ? (o['receiptAttachments'] as List) : [];
      for (final r in rList) {
        if (r is Map && r['paymentNo'] != null) {
          final pid = '${r['paymentNo']}';
          if (!seen.contains(pid)) {
            seen.add(pid);
            synthesized.add({
              'id': r['paymentId'] ?? pid,
              'payment_no': pid,
              'amount': r['allocatedAmount'] ?? 0,
              'date': r['uploadedAt'] ?? o['date'],
              'note': r['note'] ?? '',
              'receipt_file': r,
              'linked_orders': [{'orderId': o['id'], 'soNo': soNo, 'allocatedAmount': r['allocatedAmount']}],
              'created_by': r['uploadedBy'] ?? 'User',
              'created_at': r['uploadedAt'] ?? o['date'],
            });
          }
        }
      }
    }
    return synthesized;
  }

  String _normCatalogText(dynamic raw) {
    return '${raw ?? ''}'.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _supplyCatalogLabel(Map<String, dynamic> sup) {
    final direct = '${sup['label'] ?? sup['name'] ?? ''}'.trim();
    if (direct.isNotEmpty) return direct;
    final type = '${sup['type'] ?? 'ribbon'}'.toLowerCase();
    final w = '${sup['width'] ?? ''}'.trim();
    if (type == 'paper') {
      final d = '${sup['diameter'] ?? ''}'.trim();
      final pType = '${sup['paperType'] ?? 'Thermal'}'.trim();
      final coat = '${sup['coating'] ?? 'Normal'}'.trim();
      return '${w}mm x ${d}mm $pType POS Paper Roll $coat'.trim();
    }
    final l = '${sup['length'] ?? ''}'.trim();
    final mat = '${sup['material'] ?? ''}'.trim();
    final col = '${sup['color'] ?? ''}'.trim();
    return '${w}mm x ${l}m $mat $col Ribbon'.trim();
  }

  Map<String, dynamic>? _findCatalogMatchForRepeatItem(Map<String, dynamic> item) {
    final itemId = '${item['itemId'] ?? item['sourceItemId'] ?? ''}'.trim();
    final allCatalog = <Map<String, dynamic>>[
      ...supplies,
      ...devices,
    ];
    if (itemId.isNotEmpty) {
      for (final m in allCatalog) {
        if ('${m['id'] ?? ''}'.trim() == itemId) return m;
      }
    }

    final descNorm = _normCatalogText(item['desc']);
    final sizeNorm = _normCatalogText(item['size']);
    final matNorm = _normCatalogText(item['material']);
    final combinedNorm = _normCatalogText('${item['desc'] ?? ''} ${item['size'] ?? ''} ${item['material'] ?? ''}');
    if (descNorm.isEmpty && sizeNorm.isEmpty) return null;

    for (final sup in supplies) {
      final labelNorm = _normCatalogText(_supplyCatalogLabel(sup));
      if (labelNorm.isEmpty) continue;
      if (descNorm == labelNorm || combinedNorm == labelNorm) return sup;

      final w = '${sup['width'] ?? ''}'.trim();
      final d = '${sup['diameter'] ?? ''}'.trim();
      final l = '${sup['length'] ?? ''}'.trim();
      final supSize = _normCatalogText('${w}mm x ${d.isNotEmpty ? '${d}mm' : '${l}m'}');
      final sizeMatches = supSize.isNotEmpty &&
          (sizeNorm == supSize || descNorm.contains(supSize) || combinedNorm.contains(supSize));
      if (sizeMatches) {
        final paperType = _normCatalogText(sup['paperType']);
        final coating = _normCatalogText(sup['coating']);
        final mat = _normCatalogText(sup['material']);
        final paperOk = paperType.isEmpty ||
            matNorm.contains(paperType) ||
            descNorm.contains(paperType) ||
            combinedNorm.contains(paperType);
        final coatOk = coating.isEmpty ||
            matNorm.contains(coating) ||
            descNorm.contains(coating) ||
            combinedNorm.contains(coating);
        final matOk = mat.isEmpty ||
            matNorm.contains(mat) ||
            descNorm.contains(mat) ||
            combinedNorm.contains(mat);
        if (paperOk && coatOk && matOk) {
          return sup;
        }
      }
    }

    for (final dev in devices) {
      final nameNorm = _normCatalogText(dev['name']);
      final modelNorm = _normCatalogText(dev['model']);
      final fullNorm = _normCatalogText('${dev['name'] ?? ''} ${dev['model'] ?? ''}');
      if (descNorm.isNotEmpty && (descNorm == fullNorm || descNorm == nameNorm)) return dev;
      if (sizeNorm.isNotEmpty && modelNorm.isNotEmpty && sizeNorm == modelNorm) return dev;
    }
    return null;
  }

  List<dynamic> _applyAdminTierOverridesToRepeatItems(List<dynamic> rawItems, dynamic custObj) {
    final cats = priceCategories.isNotEmpty ? priceCategories : widget.api.priceCategories;
    final custCatIds = (custObj is Map && custObj['priceCategoryIds'] is List)
        ? (custObj['priceCategoryIds'] as List).map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    final userCatIds = (widget.api.user?['priceCategoryIds'] is List)
        ? (widget.api.user!['priceCategoryIds'] as List).map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList()
        : <String>[];

    return rawItems.map((raw) {
      if (raw is! Map) return raw;
      final item = Map<String, dynamic>.from(raw);
      final basePrice = (_amount(item['price']) * 100).roundToDouble() / 100;
      item['price'] = basePrice;

      final match = _findCatalogMatchForRepeatItem(item);
      if (match != null && match['tierPrices'] is Map) {
        final tierPrices = Map<String, dynamic>.from(match['tierPrices'] as Map);
        final candidateCatIds = <String>[];

        final rawTier = _normCatalogText(item['priceTier']);
        if (rawTier.isNotEmpty) {
          for (final c in cats) {
            final cName = _normCatalogText(c['name']);
            final cClean = _normCatalogText(_cleanCategoryName('${c['name'] ?? ''}'));
            if (rawTier == cName || rawTier == cClean) {
              candidateCatIds.add('${c['id'] ?? ''}'.trim());
            }
          }
        }
        for (final id in custCatIds) {
          if (!candidateCatIds.contains(id)) candidateCatIds.add(id);
        }
        for (final id in userCatIds) {
          if (!candidateCatIds.contains(id)) candidateCatIds.add(id);
        }
        for (final c in cats) {
          final id = '${c['id'] ?? ''}'.trim();
          if (id.isNotEmpty && !candidateCatIds.contains(id)) candidateCatIds.add(id);
        }

        for (final catId in candidateCatIds) {
          final overrideRaw = tierPrices[catId];
          final overrideVal = _amount(overrideRaw);
          if (overrideVal > 0) {
            item['price'] = (overrideVal * 100).roundToDouble() / 100;
            item['isAdminOverride'] = true;
            item['priceTier'] = 'Admin Updated Price';
            break;
          }
        }
      }
      return item;
    }).toList();
  }

  Future<void> refresh() async {
    if (!mounted) return;
    setState(() { busy = true; error = null; });
    try {
      final responses = await Future.wait([
        widget.api.call('customers'),
        widget.api.call('price_categories'),
        widget.api.call('devices'),
        widget.api.call('supplies'),
      ]);
      final customersData = responses[0];
      final catsData = responses[1];
      final devsData = responses[2];
      final suppliesData = responses[3];
      if (catsData is Map && catsData['priceCategories'] is List) {
        priceCategories = (catsData['priceCategories'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        widget.api.priceCategories = priceCategories;
      }
      if (catsData is Map && catsData['pricing'] is Map) {
        pricing = Map<String, dynamic>.from(catsData['pricing'] as Map);
        widget.api.pricing = pricing;
      }
      if (devsData is Map && devsData['devices'] is List) {
        devices = (devsData['devices'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        widget.api.devices = devices;
      }
      if (suppliesData is Map && suppliesData['supplies'] is List) {
        supplies = (suppliesData['supplies'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        widget.api.supplies = supplies;
      }
      final nextCustomers = List<dynamic>.from(customersData['customers'] ?? []);
      String nextId = customerId;
      if (nextCustomers.isNotEmpty && !nextCustomers.any((c) => '${c['id']}' == nextId)) {
        nextId = '${nextCustomers.first['id']}';
      }

      final custObj = nextCustomers.firstWhere((c) => '${c['id']}' == nextId, orElse: () => null);
      final custName = custObj != null ? _value(custObj['name']) : '';

      final pricesData = nextCustomers.isEmpty
          ? <String, dynamic>{'items': []}
          : await widget.api.call('prices', {'customerId': nextId, 'customerName': custName});
      final ordersData = await widget.api.call('orders', {'customerId': nextId, 'customerName': custName});
      final requestsData = await widget.api.call('requests', {'customerId': nextId, 'customerName': custName});

      final nextOrders = List<dynamic>.from(ordersData['orders'] ?? []);
      final nextPayments = await _fetchPaymentsSafe(nextId, custName, nextOrders);

      if (!mounted) return;
      setState(() {
        customers = nextCustomers;
        customerId = nextId;
        items = _applyAdminTierOverridesToRepeatItems(
          List<dynamic>.from(pricesData['items'] ?? []),
          custObj,
        );
        orders = nextOrders;
        requests = List<dynamic>.from(requestsData['requests'] ?? []);
        payments = nextPayments;
        cart.clear();
        pricePage = orderPage = requestPage = paymentPage = 0;
      });

      // Refresh admin pending sample requests badge count
      if (isAdmin) {
        widget.api.call('sample_pending_count').then((res) {
          if (mounted && res is Map && res['pendingCount'] is num) {
            setState(() => pendingSampleCount = (res['pendingCount'] as num).toInt());
          }
        }).catchError((_) {});
      }

      // Introducer initial customer selection prompt
      if (isIntroducer && !_hasPromptedIntroducer && nextCustomers.length > 1) {
        _hasPromptedIntroducer = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _showIntroducerCustomerPicker();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // Reactive customer switcher: updates catalog, orders, and requests immediately
  Future<void> loadItems(String id) async {
    if (id == customerId && items.isNotEmpty && !switchingCustomer) return;
    setState(() {
      customerId = id;
      switchingCustomer = true;
      items = [];
      orders = [];
      requests = [];
      payments = [];
      cart.clear();
      pricePage = orderPage = requestPage = paymentPage = 0;
    });

    final selectedCust = customers.firstWhere((c) => '${c['id']}' == id, orElse: () => null);
    final custName = selectedCust != null ? _value(selectedCust['name']) : '';

    try {
      final responses = await Future.wait([
        widget.api.call('prices', {'customerId': id, 'customerName': custName}),
        widget.api.call('orders', {'customerId': id, 'customerName': custName}),
        widget.api.call('requests', {'customerId': id, 'customerName': custName}),
      ]);
      final nextOrders = List<dynamic>.from(responses[1]['orders'] ?? []);
      final nextPayments = await _fetchPaymentsSafe(id, custName, nextOrders);

      if (!mounted) return;
      setState(() {
        items = _applyAdminTierOverridesToRepeatItems(
          List<dynamic>.from(responses[0]['items'] ?? []),
          selectedCust,
        );
        orders = nextOrders;
        requests = List<dynamic>.from(responses[2]['requests'] ?? []);
        payments = nextPayments;
      });
    } catch (e) {
      _msg('Unable to switch customer: $e');
    } finally {
      if (mounted) setState(() => switchingCustomer = false);
    }
  }

  String get selectedCustomerName {
    final c = customers.firstWhere((x) => '${x['id']}' == customerId, orElse: () => null);
    return c == null ? 'No customer selected' : _value(c['name']);
  }

  // Prompts Introducers on Login to select their customer
  void _showIntroducerCustomerPicker() {
    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: widget.isDark ? const Color(0xFF161F1C) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) {
        String filter = '';
        return StatefulBuilder(
          builder: (context, setPickerState) {
            final filtered = customers.where((c) {
              final term = filter.toLowerCase().trim();
              if (term.isEmpty) return true;
              return '${c['name']} ${c['phone']} ${c['address']}'.toLowerCase().contains(term);
            }).toList();

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                  top: 20,
                  left: 20,
                  right: 20,
                ),
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.74,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 5,
                          decoration: BoxDecoration(color: Colors.grey.withValues(alpha: .3), borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.handshake_outlined, color: widget.isDark ? const Color(0xFF26C4AF) : sea, size: 24),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              'Select Customer Account',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                color: widget.isDark ? Colors.white : ink,
                              ),
                            ),
                            const Text(
                              'Introducer Partner Portal',
                              style: TextStyle(fontSize: 12, color: sea, fontWeight: FontWeight.w800),
                            ),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      const Text(
                        'Please choose which introduced customer account you want to manage prices and orders for:',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        decoration: InputDecoration(
                          hintText: 'Search customer name or phone...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: filter.isNotEmpty
                              ? IconButton(icon: const Icon(Icons.clear_rounded), onPressed: () => setPickerState(() => filter = ''))
                              : null,
                        ),
                        onChanged: (v) => setPickerState(() => filter = v),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (context, i) {
                            final c = filtered[i];
                            final isCurrent = '${c['id']}' == customerId;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              color: isCurrent
                                  ? (widget.isDark ? const Color(0xFF1E3830) : const Color(0xFFE4F3EC))
                                  : (widget.isDark ? const Color(0xFF1B2421) : Colors.white),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: isCurrent ? sea : Colors.grey.withValues(alpha: .2),
                                  child: Icon(Icons.business_outlined, color: isCurrent ? Colors.white : sea, size: 20),
                                ),
                                title: Text(_value(c['name']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                                subtitle: Text(
                                  [c['phone'], c['address']].where((s) => s != null && '$s'.trim().isNotEmpty).join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: isCurrent ? const Icon(Icons.check_circle_rounded, color: sea) : const Icon(Icons.chevron_right_rounded),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  loadItems('${c['id']}');
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ERP Search Modal matching desktop SPGS
  void _openERPCustomerSearch() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.isDark ? const Color(0xFF161F1C) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (context, setModalState) {
            final filtered = customers.where((c) {
              final term = query.toLowerCase().trim();
              if (term.isEmpty) return true;
              return '${c['name']} ${c['phone']} ${c['address']}'.toLowerCase().contains(term);
            }).toList();

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                  top: 18,
                  left: 20,
                  right: 20,
                ),
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.72,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 5,
                          decoration: BoxDecoration(color: Colors.grey.withValues(alpha: .3), borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(children: [
                        const Icon(Icons.manage_search_rounded, color: sea, size: 26),
                        const SizedBox(width: 8),
                        Text(
                          'ERP Customer Search',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: widget.isDark ? Colors.white : ink,
                          ),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      const Text(
                        'Matches existing approved-PI customers for repeat sales orders.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        autofocus: true,
                        decoration: InputDecoration(
                          hintText: 'Search by customer name, phone, address...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: query.isNotEmpty
                              ? IconButton(icon: const Icon(Icons.clear_rounded), onPressed: () => setModalState(() => query = ''))
                              : null,
                        ),
                        onChanged: (v) => setModalState(() => query = v),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: filtered.isEmpty
                            ? const Center(child: Text('No approved customers match your search.'))
                            : ListView.builder(
                                itemCount: filtered.length,
                                itemBuilder: (context, i) {
                                  final c = filtered[i];
                                  final isCurrent = '${c['id']}' == customerId;
                                  return ListTile(
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    selected: isCurrent,
                                    selectedTileColor: sea.withValues(alpha: .12),
                                    leading: CircleAvatar(
                                      backgroundColor: isCurrent ? sea : (widget.isDark ? const Color(0xFF23322C) : const Color(0xFFEAF2ED)),
                                      child: Icon(Icons.business_outlined, color: isCurrent ? Colors.white : sea, size: 20),
                                    ),
                                    title: Text(_value(c['name']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                                    subtitle: Text(
                                      [c['phone'], c['address']].where((s) => s != null && '$s'.trim().isNotEmpty).join(' • '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    trailing: isCurrent ? const Icon(Icons.check_circle_rounded, color: sea) : null,
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      loadItems('${c['id']}');
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _customerSelector() {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(4),
      child: Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            value: customerId.isEmpty ? null : customerId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: isIntroducer ? 'Introduced Customer / Company' : 'Customer / Company',
              prefixIcon: Icon(Icons.business_outlined, color: widget.isDark ? const Color(0xFF26C4AF) : sea),
            ),
            items: customers.map<DropdownMenuItem<String>>((c) => DropdownMenuItem(
              value: '${c['id']}',
              child: Text(
                c['phone'] != null && '${c['phone']}'.isNotEmpty
                    ? '${_value(c['name'])} (${c['phone']})'
                    : _value(c['name']),
                overflow: TextOverflow.ellipsis,
              ),
            )).toList(),
            onChanged: switchingCustomer ? null : (v) {
              if (v != null) loadItems(v);
            },
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: 'Search ERP Customers',
          style: IconButton.styleFrom(
            backgroundColor: widget.isDark ? const Color(0xFF202E29) : const Color(0xFFE4EFE8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            minimumSize: const Size(54, 54),
          ),
          onPressed: _openERPCustomerSearch,
          icon: Icon(Icons.search_rounded, color: widget.isDark ? const Color(0xFF26C4AF) : sea),
        ),
      ]),
    );
  }

  int get cartCount => cart.values.fold<int>(0, (sum, qty) => sum + qty);
  double get cartTotal => items.fold<double>(0, (sum, item) {
    final qty = cart['${item['key']}'] ?? 0;
    return sum + qty * _amount(item['price']);
  });
  double _amount(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  String _value(dynamic value, [String fallback = '—']) {
    final s = value == null ? '' : '$value'.trim();
    return s.isEmpty || s == 'null' ? fallback : s;
  }
  String _cleanCategoryName(String raw) {
    if (isAdmin) return raw;
    String clean = raw
        .replaceAll(RegExp(r'\s*\(\s*\d+(\.\d+)?\s*%\s*(margin)?\s*\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[\s*\d+(\.\d+)?\s*%\s*(margin)?\s*\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'(\s*[•·\-–/|:]\s*)?\d+(\.\d+)?\s*%\s*(margin)?', caseSensitive: false), '')
        .replaceAll(RegExp(r'^(margin|approved margin)\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*(margin|approved margin)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\(\s*\)'), '')
        .replaceAll(RegExp(r'\s*\[\s*\]'), '')
        .replaceAll(RegExp(r'[\s•·\-–/|:]+$'), '')
        .trim();
    if (clean.isEmpty || clean.toLowerCase() == 'margin') {
      return 'Approved Price';
    }
    return clean;
  }
  String _date(dynamic value) {
    final s = _value(value, '');
    final date = DateTime.tryParse(s);
    return date == null ? (s.isEmpty ? '—' : s) : DateFormat('dd MMM yyyy').format(date.toLocal());
  }
  List<dynamic> _page(List<dynamic> input, int page) {
    final start = page * pageSize;
    if (start >= input.length) return [];
    return input.skip(start).take(pageSize).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        backgroundColor: isDark ? const Color(0xFF0F1412) : const Color(0xFFF8FAF7),
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: isDark ? const Color(0xFF0F1412) : const Color(0xFFF8FAF7),
          systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          systemNavigationBarDividerColor: Colors.transparent,
        ),
        titleSpacing: 18,
        title: Image.asset(
          'assets/softcreation-logo.png',
          height: 48,
          width: 215,
          fit: BoxFit.contain,
          alignment: Alignment.centerLeft,
        ),
        actions: [
          LocalAiChatButton(
            isDark: isDark,
            isAdmin: isAdmin,
            userDisplayName: _value(widget.api.user?['display'], 'Partner'),
            buildLiveContext: _buildAiLiveContext,
          ),
          TelegramThemeToggle(isDark: isDark, onToggle: widget.onToggleTheme),
          const SizedBox(width: 2),
          IconButton(
            tooltip: 'Refresh',
            onPressed: busy ? null : refresh,
            icon: Icon(Icons.refresh_rounded, size: 26, color: isDark ? const Color(0xFF26C4AF) : sea),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(25),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.wifi_off_rounded, size: 42, color: isDark ? const Color(0xFF26C4AF) : sea),
                      const SizedBox(height: 12),
                      Text(error!, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      TextButton(onPressed: refresh, child: const Text('Try again')),
                    ]),
                  ),
                )
              : IndexedStack(index: tab, children: [
                  _catalog(),
                  _orders(),
                  _requests(),
                  SampleRequestsTab(
                    api: widget.api,
                    isDark: isDark,
                    active: tab == 3,
                    defaultCustomer: selectedCustomerName,
                    existingItems: items,
                    onPendingCountChanged: (count) {
                      if (mounted && pendingSampleCount != count) {
                        setState(() => pendingSampleCount = count);
                      }
                    },
                  ),
                  _profile(),
                ]),
      bottomNavigationBar: NavigationBar(
        height: 72,
        backgroundColor: isDark ? const Color(0xFF0F1412) : const Color(0xFFF8FAF7),
        indicatorColor: isDark ? const Color(0xFF223A32) : mint,
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.grid_view_outlined), selectedIcon: Icon(Icons.grid_view_rounded), label: 'Prices'),
          const NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long_rounded), label: 'Orders'),
          const NavigationDestination(icon: Icon(Icons.request_quote_outlined), selectedIcon: Icon(Icons.request_quote_rounded), label: 'Requests'),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: isAdmin && pendingSampleCount > 0,
              backgroundColor: const Color(0xFFDC2626),
              textColor: Colors.white,
              label: Text(
                pendingSampleCount > 99 ? '99+' : '$pendingSampleCount',
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900),
              ),
              child: const Icon(Icons.science_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: isAdmin && pendingSampleCount > 0,
              backgroundColor: const Color(0xFFDC2626),
              textColor: Colors.white,
              label: Text(
                pendingSampleCount > 99 ? '99+' : '$pendingSampleCount',
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900),
              ),
              child: const Icon(Icons.science_rounded),
            ),
            label: 'Samples',
          ),
          const NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Account'),
        ],
      ),
    );
  }

  Widget _hero(String eyebrow, String heading, String description, IconData icon, Color tintLight, Color tintDark) {
    final isDark = widget.isDark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark ? [tintDark, const Color(0xFF131B18)] : [tintLight, const Color(0xFFF5FAF6)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: isDark ? const Color(0xFF283630) : const Color(0xFFE2EDE6)),
      ),
      child: Stack(children: [
        Positioned(
          right: -4,
          top: 0,
          child: Icon(icon, size: 84, color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .11)),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .18),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                eyebrow,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.4,
                  color: isDark ? const Color(0xFF26C4AF) : sea,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            heading,
            style: TextStyle(
              fontSize: 24,
              height: 1.12,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : ink,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            description,
            style: TextStyle(fontSize: 12.5, color: isDark ? const Color(0xFF90A39B) : const Color(0xFF68716B)),
          ),
        ]),
      ]),
    );
  }

  Widget _searchField(String hint, ValueChanged<String> onChange) {
    return TextField(
      onChanged: onChange,
      decoration: InputDecoration(
        prefixIcon: Icon(Icons.search_rounded, color: widget.isDark ? const Color(0xFF26C4AF) : sea),
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 13),
      ),
    );
  }

  Widget _pager(int count, int page, ValueChanged<int> change) {
    final pages = (count / pageSize).ceil();
    if (pages <= 1) return const SizedBox.shrink();
    final isDark = widget.isDark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(
          onPressed: page > 0 ? () => change(page - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E2E28) : mint,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Text(
            '${page + 1} / $pages',
            style: TextStyle(fontWeight: FontWeight.w800, color: isDark ? const Color(0xFF26C4AF) : sea),
          ),
        ),
        IconButton(
          onPressed: page + 1 < pages ? () => change(page + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ]),
    );
  }

  IconData _iconFor(dynamic item) {
    final s = '${item['kind']} ${item['desc']}'.toLowerCase();
    if (s.contains('printer')) return Icons.print_rounded;
    if (s.contains('scanner')) return Icons.qr_code_scanner_rounded;
    if (s.contains('ribbon')) return Icons.layers_rounded;
    if (s.contains('paper') || s.contains('receipt')) return Icons.receipt_long_rounded;
    if (s.contains('terminal') || s.contains('pos')) return Icons.point_of_sale_rounded;
    return Icons.sell_rounded;
  }

  // -----------------------------------------------------------
  // Tab 1: Approved Prices Catalog
  // -----------------------------------------------------------
  Widget _catalog() {
    final term = search.toLowerCase().trim();
    final filtered = items.where((x) =>
        '${x['desc']} ${x['size']} ${x['material']} ${x['kind']} ${x['sourcePISerial']} ${x['sourceQuoteSerial']}'
            .toLowerCase()
            .contains(term)).toList();
    final current = _page(filtered, pricePage);

    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const PageStorageKey('prices_scroll'),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
        children: [
          _hero(
            'PI PRICE LOCKED • DESK PARITY',
            'Approved Repeat Items',
            '${items.length} repeat items from converted PIs · Approved prices locked',
            Icons.verified_outlined,
            const Color(0xFFDDF2E6),
            const Color(0xFF18332A),
          ),
          const SizedBox(height: 16),
          _customerSelector(),
          _searchField('Search size, material, item, PI number...', (v) => setState(() {
            search = v;
            pricePage = 0;
          })),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  'Previously Approved Items',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    color: widget.isDark ? Colors.white : ink,
                  ),
                ),
                Text(
                  switchingCustomer
                      ? 'Loading customer catalog...'
                      : filtered.isEmpty
                          ? 'No items found'
                          : '${filtered.length} approved items • Showing ${filtered.isEmpty ? 0 : pricePage * pageSize + 1}-${(pricePage * pageSize + current.length)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'PI PRICE LOCKED',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: widget.isDark ? const Color(0xFF26C4AF) : sea,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          if (switchingCustomer)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (filtered.isEmpty) ...[
              _empty('No previously approved items found for $selectedCustomerName.', Icons.inventory_2_outlined),
              const SizedBox(height: 12),
              Center(
                child: ElevatedButton.icon(
                  onPressed: () {
                    setState(() => tab = 2);
                    _openNewQuotationRequestModal();
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Create Quotation Request for Customer'),
                ),
              ),
            ],
            ...current.asMap().entries.map((e) => _productCard(e.value, e.key + pricePage * pageSize)),
            _pager(filtered.length, pricePage, (p) => setState(() => pricePage = p)),
            if (cartCount > 0) ...[
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: _checkout,
                icon: const Icon(Icons.shopping_bag_outlined),
                label: Text('Review Sales Order ($cartCount items)  •  ${money.format(cartTotal)}'),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildItemTemplateCard(dynamic x, Color bg, Color accent, bool isDark) {
    final rawImage = '${x['image'] ?? x['imageUrl'] ?? x['img'] ?? x['photo'] ?? ''}'.trim();
    final kind = '${x['kind'] ?? 'label'}'.toLowerCase();
    final desc = '${x['desc'] ?? ''}'.toLowerCase();
    final layout = '${x['layout'] ?? ''}'.toLowerCase();
    final sizeStr = '${x['size'] ?? ''}';

    int ups = 1;
    if (layout.contains('2up') || layout.contains('2 up') || layout.contains('2-up') || desc.contains('2up') || desc.contains('2 up') || desc.contains('2-up')) {
      ups = 2;
    } else if (layout.contains('3up') || layout.contains('3 up') || layout.contains('3-up') || desc.contains('3up') || desc.contains('3 up') || desc.contains('3-up')) {
      ups = 3;
    } else if (layout.contains('4up') || layout.contains('4 up') || layout.contains('4-up') || desc.contains('4up') || desc.contains('4 up') || desc.contains('4-up')) {
      ups = 4;
    }

    String dim = '';
    final dimMatch = RegExp(r'(\d+)\s*(?:mm)?\s*[xX*]\s*(\d+)\s*(?:mm)?').firstMatch('$sizeStr $desc');
    if (dimMatch != null) {
      dim = '${dimMatch.group(1)}×${dimMatch.group(2)}';
    }

    Widget fallbackContent() => _buildTemplateContent(kind, ups, dim, accent, isDark);

    if (rawImage.isNotEmpty) {
      Widget? imageWidget;
      if (rawImage.startsWith('data:image')) {
        try {
          final commaIndex = rawImage.indexOf(',');
          final base64Str = commaIndex != -1 ? rawImage.substring(commaIndex + 1).trim() : rawImage;
          final clean = base64Str.replaceAll(RegExp(r'\s+'), '');
          final bytes = base64Decode(clean);
          imageWidget = Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => fallbackContent(),
          );
        } catch (_) {
          imageWidget = fallbackContent();
        }
      } else if (rawImage.startsWith('http://') || rawImage.startsWith('https://')) {
        imageWidget = Image.network(
          rawImage,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => fallbackContent(),
        );
      } else if (rawImage.startsWith('assets/')) {
        imageWidget = Image.asset(
          rawImage,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => fallbackContent(),
        );
      } else {
        try {
          final clean = rawImage.replaceAll(RegExp(r'\s+'), '');
          final bytes = base64Decode(clean);
          imageWidget = Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => fallbackContent(),
          );
        } catch (_) {
          imageWidget = fallbackContent();
        }
      }

      return GestureDetector(
        onTap: () => _previewPriceItemImage(x, rawImage, isDark),
        child: Container(
          width: 64,
          height: 72,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: accent.withValues(alpha: .28), width: 1.2),
          ),
          padding: const EdgeInsets.all(4),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: imageWidget,
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: const BorderRadius.only(topLeft: Radius.circular(5)),
                  ),
                  child: const Icon(Icons.fullscreen_rounded, size: 9, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      width: 62,
      height: 70,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: accent.withValues(alpha: .22), width: 1.2),
      ),
      padding: const EdgeInsets.all(5),
      child: fallbackContent(),
    );
  }

  void _previewPriceItemImage(dynamic item, String rawImage, bool isDark) {
    showDialog(
      context: context,
      builder: (ctx) {
        Widget largeImage;
        if (rawImage.startsWith('data:image')) {
          try {
            final commaIndex = rawImage.indexOf(',');
            final base64Str = commaIndex != -1 ? rawImage.substring(commaIndex + 1).trim() : rawImage;
            final clean = base64Str.replaceAll(RegExp(r'\s+'), '');
            final bytes = base64Decode(clean);
            largeImage = Image.memory(bytes, fit: BoxFit.contain);
          } catch (_) {
            largeImage = const Icon(Icons.broken_image_rounded, size: 64, color: Colors.grey);
          }
        } else if (rawImage.startsWith('http://') || rawImage.startsWith('https://')) {
          largeImage = Image.network(rawImage, fit: BoxFit.contain);
        } else if (rawImage.startsWith('assets/')) {
          largeImage = Image.asset(rawImage, fit: BoxFit.contain);
        } else {
          try {
            final clean = rawImage.replaceAll(RegExp(r'\s+'), '');
            final bytes = base64Decode(clean);
            largeImage = Image.memory(bytes, fit: BoxFit.contain);
          } catch (_) {
            largeImage = const Icon(Icons.broken_image_rounded, size: 64, color: Colors.grey);
          }
        }

        final title = '${item['desc'] ?? item['name'] ?? 'Product Item'}';
        final specList = [item['size'], item['material'], item['layout'], item['pcs'] != null && '${item['pcs']}'.isNotEmpty ? '${item['pcs']} PCS' : null]
            .where((s) => s != null && '$s'.isNotEmpty)
            .join(' • ');

        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          clipBehavior: Clip.antiAlias,
          backgroundColor: isDark ? const Color(0xFF161F1C) : Colors.white,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                          ),
                          if (specList.isNotEmpty)
                            Text(
                              specList,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? const Color(0xFF90A39B) : Colors.black54,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Container(
                constraints: const BoxConstraints(maxHeight: 360),
                padding: const EdgeInsets.all(16),
                child: InteractiveViewer(
                  panEnabled: true,
                  minScale: 0.8,
                  maxScale: 3.5,
                  child: Center(child: largeImage),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? const Color(0xFF26C4AF) : sea,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Close Preview'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTemplateContent(String kind, int ups, String dim, Color accent, bool isDark) {
    if (kind == 'printer') {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.print_rounded, size: 28, color: accent),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
            decoration: BoxDecoration(color: accent.withValues(alpha: .18), borderRadius: BorderRadius.circular(4)),
            child: Text('PRINTER', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900, color: accent)),
          ),
        ],
      );
    }

    if (kind == 'scanner') {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.qr_code_scanner_rounded, size: 28, color: accent),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
            decoration: BoxDecoration(color: accent.withValues(alpha: .18), borderRadius: BorderRadius.circular(4)),
            child: Text('SCANNER', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900, color: accent)),
          ),
        ],
      );
    }

    if (kind == 'ribbon') {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.album_outlined, size: 28, color: accent),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
            decoration: BoxDecoration(color: accent.withValues(alpha: .18), borderRadius: BorderRadius.circular(4)),
            child: Text('RIBBON', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900, color: accent)),
          ),
        ],
      );
    }

    final stickerBg = isDark ? const Color(0xFF1E2D27) : Colors.white;
    final stickerBorder = isDark ? const Color(0xFF2C4239) : const Color(0xFFD6E3DC);

    Widget miniSticker() {
      return Expanded(
        child: Container(
          height: 26,
          decoration: BoxDecoration(
            color: stickerBg,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: stickerBorder, width: 0.9),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? .2 : .06),
                blurRadius: 2,
                offset: const Offset(0, 1),
              )
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 3),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Container(height: 1.5, color: accent.withValues(alpha: .75)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Container(width: 1.5, height: 10, color: accent.withValues(alpha: .8)),
                  Container(width: 2.5, height: 10, color: accent.withValues(alpha: .8)),
                  Container(width: 1.0, height: 10, color: accent.withValues(alpha: .8)),
                  Container(width: 2.0, height: 10, color: accent.withValues(alpha: .8)),
                ],
              ),
            ],
          ),
        ),
      );
    }

    Widget stickersRow() {
      if (ups == 1) {
        return Container(
          height: 28,
          width: 44,
          decoration: BoxDecoration(
            color: stickerBg,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: stickerBorder, width: 0.9),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? .2 : .06),
                blurRadius: 2,
                offset: const Offset(0, 1),
              )
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Container(height: 1.8, width: 28, color: accent.withValues(alpha: .8)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(width: 1.5, height: 11, color: accent.withValues(alpha: .85)),
                  const SizedBox(width: 2),
                  Container(width: 3.0, height: 11, color: accent.withValues(alpha: .85)),
                  const SizedBox(width: 1.5),
                  Container(width: 1.2, height: 11, color: accent.withValues(alpha: .85)),
                  const SizedBox(width: 2.5),
                  Container(width: 2.2, height: 11, color: accent.withValues(alpha: .85)),
                  const SizedBox(width: 1.5),
                  Container(width: 1.0, height: 11, color: accent.withValues(alpha: .85)),
                ],
              ),
            ],
          ),
        );
      } else if (ups == 2) {
        return Row(
          children: [
            miniSticker(),
            const SizedBox(width: 3),
            miniSticker(),
          ],
        );
      } else if (ups == 3) {
        return Row(
          children: [
            miniSticker(),
            const SizedBox(width: 2),
            miniSticker(),
            const SizedBox(width: 2),
            miniSticker(),
          ],
        );
      } else {
        return Column(
          children: [
            Row(children: [miniSticker(), const SizedBox(width: 2), miniSticker()]),
            const SizedBox(height: 2),
            Row(children: [miniSticker(), const SizedBox(width: 2), miniSticker()]),
          ],
        );
      }
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          dim.isNotEmpty ? dim : 'LABEL',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 7.5,
            fontWeight: FontWeight.w900,
            color: isDark ? const Color(0xFFC7DDD4) : const Color(0xFF354B42),
            letterSpacing: -.2,
          ),
        ),
        stickersRow(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.2),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: .18),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            '$ups-UP',
            style: TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.w900,
              color: accent,
              letterSpacing: .3,
            ),
          ),
        ),
      ],
    );
  }


  Widget _productCard(dynamic x, int index) {
    final isDark = widget.isDark;
    final key = '${x['key']}';
    final qty = cart[key] ?? 0;
    final i = index % (isDark ? paletteDark.length : paletteLight.length);
    final bg = isDark ? paletteDark[i] : paletteLight[i];
    final accent = isDark ? accentsDark[i] : accentsLight[i];

    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: 240 + (index % 8) * 30),
      curve: Curves.easeOutCubic,
      tween: Tween<double>(begin: 0.0, end: 1.0),
      builder: (context, anim, child) => Transform.translate(
        offset: Offset(0, 14 * (1.0 - anim)),
        child: Opacity(opacity: anim, child: child),
      ),
      child: Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _buildItemTemplateCard(x, bg, accent, isDark),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  _value(x['desc'], 'Product'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                ),
                const SizedBox(height: 3),
                Text(
                  [x['size'], x['material'], x['layout'], x['pcs'] != null && '${x['pcs']}'.isNotEmpty ? '${x['pcs']} pcs' : null]
                      .where((s) => s != null && '$s'.trim().isNotEmpty)
                      .join(' • '),
                  style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFF90A39B) : const Color(0xFF55605A)),
                ),
                const SizedBox(height: 4),
                Text(
                  'Approved from ${_value(x['sourcePISerial'])}' +
                      (x['sourceQuoteSerial'] != null && '${x['sourceQuoteSerial']}'.isNotEmpty
                          ? ' • Quote ${_value(x['sourceQuoteSerial'])}'
                          : ''),
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '${money.format(_amount(x['price']))} / ${_value(x['unit'], 'Unit')}',
                style: TextStyle(fontWeight: FontWeight.w900, color: accent, fontSize: 16),
              ),
              Text(
                x['isAdminOverride'] == true
                    ? 'Admin Updated Price'
                    : _cleanCategoryName(_value(x['priceTier'], 'Approved PI Price')),
                style: TextStyle(
                  fontSize: 10.5,
                  color: x['isAdminOverride'] == true ? accent : Colors.grey,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ]),
            const Spacer(),
            Row(children: [
              _qtyStepper(
                qty: qty,
                accent: accent,
                onMinus: () => setState(() {
                  if (qty > 1) cart[key] = qty - 1;
                  else cart.remove(key);
                }),
                onPlus: () => setState(() => cart[key] = qty + 1),
                onSetDirect: (newQty) => setState(() {
                  if (newQty <= 0) cart.remove(key);
                  else cart[key] = newQty;
                }),
              ),
            ]),
          ]),
        ]),
      ),
    ),
    );
  }

  Widget _qtyStepper({
    required int qty,
    required Color accent,
    required VoidCallback onMinus,
    required VoidCallback onPlus,
    required ValueChanged<int> onSetDirect,
  }) {
    final isDark = widget.isDark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2B26) : const Color(0xFFEDF5F0),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? const Color(0xFF2C3E37) : const Color(0xFFD6E6DC)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          icon: const Icon(Icons.remove, size: 18),
          color: qty > 0 ? (isDark ? Colors.white : ink) : Colors.grey,
          visualDensity: VisualDensity.compact,
          onPressed: qty > 0 ? onMinus : null,
        ),
        GestureDetector(
          onTap: () async {
            final ctrl = TextEditingController(text: '$qty');
            final val = await showDialog<int>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Set Quantity'),
                content: TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Order quantity'),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                  TextButton(
                    onPressed: () {
                      final n = int.tryParse(ctrl.text.trim()) ?? qty;
                      Navigator.pop(ctx, n);
                    },
                    child: const Text('Set'),
                  ),
                ],
              ),
            );
            if (val != null) onSetDirect(val);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            constraints: const BoxConstraints(minWidth: 34),
            alignment: Alignment.center,
            child: Text(
              '$qty',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 14,
                color: isDark ? Colors.white : ink,
              ),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.add, size: 18),
          color: isDark ? const Color(0xFF26C4AF) : sea,
          visualDensity: VisualDensity.compact,
          onPressed: onPlus,
        ),
      ]),
    );
  }

  // -----------------------------------------------------------
  // Tab 2: Orders & Payments Tab (Filtered to active customer)
  // -----------------------------------------------------------
  double _orderPaidAmount(dynamic order) {
    if (order is! Map) return 0.0;
    final direct = _amount(order['paidAmount'] ?? order['paid_amount'] ?? order['amount_paid']);
    if (direct > 0) return direct;

    double sum = 0.0;
    if (order['payments'] is List) {
      for (final p in (order['payments'] as List)) {
        if (p is Map) {
          sum += _amount(p['allocatedAmount'] ?? p['amount']);
        }
      }
    }
    if (sum > 0) return sum;

    final orderId = '${order['id'] ?? ''}';
    final soNo = '${order['soNo'] ?? ''}';
    if (orderId.isNotEmpty || soNo.isNotEmpty) {
      for (final p in payments) {
        if (p is Map && p['linked_orders'] is List) {
          for (final lo in (p['linked_orders'] as List)) {
            if (lo is Map) {
              final loId = '${lo['orderId'] ?? ''}';
              final loSo = '${lo['soNo'] ?? ''}';
              if ((orderId.isNotEmpty && loId == orderId) || (soNo.isNotEmpty && loSo == soNo)) {
                sum += _amount(lo['allocatedAmount']);
              }
            }
          }
        }
      }
    }
    return sum;
  }
  double _orderOutstanding(dynamic order) {
    if (order is! Map) return 0.0;
    final status = _value(order['status'] ?? order['erpStatus'], 'Confirmed');
    final isCancelled = status.toLowerCase().contains('cancel') || order['cancelledAt'] != null;
    if (isCancelled) return 0.0;
    final grandTotal = _amount(order['total']) + _amount(order['courierCharge']);
    final paid = _orderPaidAmount(order);
    final remaining = grandTotal - paid;
    return remaining > 0.01 ? remaining : 0.0;
  }

  double get totalOutstanding {
    return orders.fold<double>(0.0, (sum, o) => sum + _orderOutstanding(o));
  }

  List<dynamic> get unpaidOrders {
    return orders.where((o) => _orderOutstanding(o) > 0.01).toList();
  }

  Widget _ordersSubTabs() {
    final isDark = widget.isDark;
    final primaryColor = isDark ? const Color(0xFF26C4AF) : sea;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161F1C) : const Color(0xFFEFF4F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? Colors.white12 : Colors.black12,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => orderSubTab = 0),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: orderSubTab == 0
                      ? (isDark ? const Color(0xFF23322D) : Colors.white)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: orderSubTab == 0
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.inventory_2_outlined,
                      size: 16,
                      color: orderSubTab == 0
                          ? primaryColor
                          : (isDark ? Colors.white60 : Colors.black54),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Orders (${orders.length})',
                      style: TextStyle(
                        fontWeight: orderSubTab == 0 ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 13,
                        color: orderSubTab == 0
                            ? (isDark ? Colors.white : ink)
                            : (isDark ? Colors.white60 : Colors.black54),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => orderSubTab = 1),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: orderSubTab == 1
                      ? (isDark ? const Color(0xFF23322D) : Colors.white)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: orderSubTab == 1
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.payments_outlined,
                      size: 16,
                      color: orderSubTab == 1
                          ? primaryColor
                          : (isDark ? Colors.white60 : Colors.black54),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Payments (${payments.length})',
                      style: TextStyle(
                        fontWeight: orderSubTab == 1 ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 13,
                        color: orderSubTab == 1
                            ? (isDark ? Colors.white : ink)
                            : (isDark ? Colors.white60 : Colors.black54),
                      ),
                    ),
                    if (totalOutstanding > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFFE05638),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _orders() {
    final term = orderSearch.toLowerCase().trim();
    final filtered = orders.where((o) {
      if (term.isEmpty) return true;
      final linesList = (o['lines'] is List) ? (o['lines'] as List) : const [];
      final linesText = linesList.map((l) => (l is Map) ? '${l['desc'] ?? ''} ${l['size'] ?? ''} ${l['material'] ?? ''} ${l['code'] ?? ''}' : '').join(' ');
      final delivList = (o['deliveries'] is List) ? (o['deliveries'] as List) : const [];
      final delivText = delivList.map((d) => (d is Map) ? '${d['name'] ?? ''} ${d['line1'] ?? ''} ${d['contact1'] ?? ''} ${d['deliveryOrderNo'] ?? ''}' : '').join(' ');
      final piNo = '${o['sourcePISerial'] ?? o['source_pi_serial'] ?? o['piSerial'] ?? ''}';
      final quoteNo = '${o['sourceQuoteSerial'] ?? o['quotationSerial'] ?? ''}';
      final invNo = '${o['invoiceNo'] ?? o['invoice_no'] ?? ''}';
      final trkNo = '${o['courierTrackingNo'] ?? o['trackingNo'] ?? ''}';
      final ref = '${o['customerRef'] ?? o['customer_ref'] ?? o['branchRef'] ?? ''}';

      final searchable = '${o['id'] ?? ''} ${o['soNo'] ?? ''} ${o['erpSONo'] ?? ''} ${o['customerName'] ?? ''} ${o['erpStatus'] ?? ''} ${o['status'] ?? ''} ${o['note'] ?? ''} ${o['portalSource'] ?? ''} $ref $piNo $quoteNo $invNo $trkNo $delivText $linesText'.toLowerCase();
      return searchable.contains(term);
    }).toList();

    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const PageStorageKey('orders_scroll'),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
        children: [
          _hero(
            orderSubTab == 0 ? 'REPEAT SALES ORDERS' : 'PAYMENTS & SETTLEMENTS',
            orderSubTab == 0 ? 'Order Status & Tracking' : 'Outstandings & Payment Receipts',
            orderSubTab == 0
                ? '${orders.length} repeat orders for $selectedCustomerName · Live fulfilment updates'
                : 'Outstanding: ${money.format(totalOutstanding)} · ${payments.length} receipts recorded',
            orderSubTab == 0 ? Icons.local_shipping_outlined : Icons.account_balance_wallet_outlined,
            orderSubTab == 0 ? const Color(0xFFE8EEFF) : const Color(0xFFE3F2EC),
            orderSubTab == 0 ? const Color(0xFF172338) : const Color(0xFF142E25),
          ),
          const SizedBox(height: 16),
          _customerSelector(),
          const SizedBox(height: 14),
          _ordersSubTabs(),
          const SizedBox(height: 16),
          if (orderSubTab == 0) ...[
            _searchField('Search by order number, customer, status, PO ref...', (v) => setState(() {
              orderSearch = v;
              orderPage = 0;
            })),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: Text(
                  'Orders for $selectedCustomerName (${filtered.length})',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: widget.isDark ? Colors.white : ink),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            if (switchingCustomer)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (filtered.isEmpty) _empty('No sales orders found for $selectedCustomerName.', Icons.receipt_long_outlined),
              ..._page(filtered, orderPage).asMap().entries.map((e) => _orderCard(e.value, e.key + orderPage * pageSize)),
              _pager(filtered.length, orderPage, (p) => setState(() => orderPage = p)),
            ],
          ] else ...[
            _paymentsSection(),
          ],
        ],
      ),
    );
  }

  Widget _paymentsSection() {
    final isDark = widget.isDark;
    final term = paymentSearch.toLowerCase().trim();
    final filtered = payments.where((p) {
      if (term.isEmpty) return true;
      final pNo = '${p['payment_no'] ?? p['id'] ?? ''}'.toLowerCase();
      final pNote = '${p['note'] ?? ''}'.toLowerCase();
      final pFile = '${p['receipt_file']?['fileName'] ?? p['file_name'] ?? ''}'.toLowerCase();
      final pRef = '${p['customer_name'] ?? ''}'.toLowerCase();
      final pOrders = (p['linked_orders'] is List)
          ? (p['linked_orders'] as List).map((o) => '${o['soNo']}').join(' ').toLowerCase()
          : '';
      return pNo.contains(term) || pNote.contains(term) || pFile.contains(term) || pRef.contains(term) || pOrders.contains(term);
    }).toList();

    final outstanding = totalOutstanding;
    final pendingCount = unpaidOrders.length;
    final totalOrdersValue = orders.fold<double>(0.0, (sum, o) {
      if (o is! Map) return sum;
      final status = _value(o['status'] ?? o['erpStatus'], 'Confirmed').toLowerCase();
      if (status.contains('cancel') || o['cancelledAt'] != null) return sum;
      return sum + _amount(o['total']) + _amount(o['courierCharge']);
    });
    final totalSettled = totalOrdersValue - outstanding;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Outstandings Summary Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? [const Color(0xFF1B2A3E), const Color(0xFF132030)]
                  : [const Color(0xFFEAF2FF), const Color(0xFFDCE8FC)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: const Color(0xFF3B82F6).withValues(alpha: isDark ? 0.35 : 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF3B82F6), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TOTAL OUTSTANDING',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          money.format(outstanding),
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    pendingCount > 0 ? Icons.info_outline_rounded : Icons.check_circle_outline_rounded,
                    size: 15,
                    color: pendingCount > 0 ? const Color(0xFFE05638) : const Color(0xFF087B62),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      pendingCount > 0
                          ? '$pendingCount orders pending payment settlement'
                          : 'All orders are fully settled',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                      ),
                    ),
                  ),
                ],
              ),
              if (totalOrdersValue > 0) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Total Orders: ${money.format(totalOrdersValue)}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF087B62).withValues(alpha: isDark ? 0.2 : 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Settled: ${money.format(totalSettled > 0 ? totalSettled : 0.0)}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF087B62)),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _openAttachReceiptPaymentModal(),
                  icon: const Icon(Icons.add_photo_alternate_rounded, size: 18),
                  label: const Text('Attach Receipt & Record Payment', style: TextStyle(fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Breakdown: Orders with Outstanding Balance
        if (unpaidOrders.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1B2320) : const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFFF97316).withValues(alpha: isDark ? 0.35 : 0.3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.pending_actions_rounded, color: Color(0xFFEA580C), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Orders with Outstanding Balance (${unpaidOrders.length})',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: isDark ? const Color(0xFFFED7AA) : const Color(0xFF9A3412),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...unpaidOrders.take(6).map((o) {
                  final soNo = _value(o['soNo'], 'Order');
                  final ordDate = _date(o['date'] ?? o['orderDate']);
                  final grandTotal = _amount(o['total']) + _amount(o['courierCharge']);
                  final paid = _orderPaidAmount(o);
                  final due = _orderOutstanding(o);
                  final ordId = '${o['id']}';

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF131A17) : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: isDark ? Colors.white10 : const Color(0xFFE5E7EB)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top row: SO Number and Date (wrapped with auto-safety) + Due Amount Badge
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 6,
                                runSpacing: 2,
                                children: [
                                  Text(
                                    soNo,
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                  ),
                                  if (ordDate.isNotEmpty)
                                    Text(
                                      '($ordDate)',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: isDark ? Colors.white54 : const Color(0xFF6B7280),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEA580C).withValues(alpha: isDark ? 0.2 : 0.1),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFEA580C).withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                'Due: ${money.format(due)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: Color(0xFFEA580C),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Bottom row: Total amount on left, Pay / Attach button on right
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                'Total: ${money.format(grandTotal)}${paid > 0 ? ' · Paid: ${money.format(paid)}' : ''}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isDark ? Colors.white70 : const Color(0xFF4B5563),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => _openAttachReceiptPaymentModal(preselectedOrderId: ordId),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: 0.6)),
                                ),
                                child: Text(
                                  'Pay / Attach',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: isDark ? const Color(0xFF26C4AF) : sea,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
                if (unpaidOrders.length > 6)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '+ ${unpaidOrders.length - 6} more orders with pending balance',
                      style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: isDark ? Colors.white54 : Colors.black54),
                    ),
                  ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),
        _searchField('Search by payment #, receipt name, linked SO...', (v) => setState(() {
          paymentSearch = v;
          paymentPage = 0;
        })),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                'Payment Records for $selectedCustomerName (${filtered.length})',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: widget.isDark ? Colors.white : ink),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (switchingCustomer)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          if (filtered.isEmpty) _empty('No payment receipts recorded yet for $selectedCustomerName.', Icons.receipt_long_outlined),
          ..._page(filtered, paymentPage).asMap().entries.map((e) => _paymentCard(e.value, e.key + paymentPage * pageSize)),
          _pager(filtered.length, paymentPage, (p) => setState(() => paymentPage = p)),
        ],
      ],
    );
  }

    Widget _paymentCard(dynamic data, int index) {
    final isDark = widget.isDark;
    final paymentNo = _value(data['payment_no'] ?? data['id'], 'Payment Receipt');
    final amount = _amount(data['amount']);
    final date = _date(data['date'] ?? data['created_at']);
    final note = _value(data['note']);
    final receiptFile = data['receipt_file'] is Map ? data['receipt_file'] as Map : null;
    final fileName = _value(receiptFile?['fileName'] ?? data['file_name'], 'Receipt Attached');
    final linkedOrders = (data['linked_orders'] is List) ? (data['linked_orders'] as List) : [];
    final primaryColor = isDark ? const Color(0xFF26C4AF) : sea;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: const Color(0xFF087B62).withValues(alpha: isDark ? 0.25 : 0.12),
                  child: const Icon(Icons.receipt_rounded, color: Color(0xFF087B62), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        paymentNo,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Date: $date • Recorded by ${_value(data['created_by'], 'User')}',
                        style: TextStyle(fontSize: 11, color: isDark ? const Color(0xFFA0B3AB) : Colors.black54),
                      ),
                    ],
                  ),
                ),
                Text(
                  money.format(amount),
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                    color: isDark ? const Color(0xFF26C4AF) : sea,
                  ),
                ),
              ],
            ),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: isDark ? 0.15 : 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('Note: $note', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
              ),
            ],
            if (linkedOrders.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'LINKED SALES ORDERS (${linkedOrders.length})',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.0,
                  fontWeight: FontWeight.w900,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: linkedOrders.map((link) {
                  final soNo = _value(link['soNo'], 'Order');
                  final alloc = _amount(link['allocatedAmount']);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: isDark ? 0.18 : 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.inventory_2_outlined, size: 12, color: primaryColor),
                        const SizedBox(width: 4),
                        Text(
                          '$soNo: ${money.format(alloc)}',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: primaryColor),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () => _viewPaymentReceiptFile(data),
                  icon: const Icon(Icons.visibility_outlined, size: 15),
                  label: Text('View Receipt ($fileName)', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _viewPaymentReceiptFile(dynamic payment) async {
    try {
      final rf = payment['receipt_file'] is Map ? payment['receipt_file'] as Map : null;
      String rawUrl = '${rf?['publicUrl'] ?? rf?['url'] ?? ''}';
      final fileName = '${rf?['fileName'] ?? payment['file_name'] ?? 'receipt'}'.toLowerCase();
      final isImage = fileName.endsWith('.png') ||
          fileName.endsWith('.jpg') ||
          fileName.endsWith('.jpeg') ||
          fileName.endsWith('.webp') ||
          fileName.endsWith('.gif');

      if (rawUrl.isEmpty && rf?['path'] != null) {
        final res = await widget.api.call('attachment_url', {
          'bucket': rf!['bucket'] ?? 'sales-order-payment-receipts',
          'path': rf['path'],
        });
        rawUrl = '${res['url'] ?? res['signedUrl'] ?? res['publicUrl'] ?? ''}';
      }

      if (rawUrl.isEmpty) throw Exception('Receipt file URL is not available');

      if (isImage) {
        if (!mounted) return;
        showDialog(
          context: context,
          builder: (ctx) => Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            clipBehavior: Clip.antiAlias,
            backgroundColor: widget.isDark ? const Color(0xFF161F1C) : Colors.white,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  color: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .14),
                  child: Row(
                    children: [
                      Icon(Icons.credit_card_rounded, color: widget.isDark ? const Color(0xFF26C4AF) : sea),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          rf?['fileName'] ?? payment['payment_no'] ?? 'Payment Receipt',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Container(
                  constraints: const BoxConstraints(maxHeight: 400),
                  padding: const EdgeInsets.all(12),
                  child: InteractiveViewer(
                    panEnabled: true,
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Center(
                      child: Image.network(
                        rawUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Center(
                          child: Icon(Icons.broken_image_rounded, size: 64, color: Colors.grey),
                        ),
                      ),
                    ),
                  ),
                ),
                if (payment['note'] != null && '${payment['note']}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Text('Note: ${payment['note']}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final uri = Uri.tryParse(rawUrl);
                            if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
                          },
                          icon: const Icon(Icons.download_rounded, size: 16),
                          label: const Text('Download / Open'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        final uri = Uri.tryParse(rawUrl);
        if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          throw Exception('Unable to open receipt: $rawUrl');
        }
      }
    } catch (e) {
      _msg('Failed to view receipt: $e');
    }
  }

  void _openAttachReceiptPaymentModal({String? preselectedOrderId}) {
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    PlatformFile? pickedReceipt;
    final Map<String, double> allocated = {};
    final Map<String, TextEditingController> allocControllers = {};
    bool isSubmitting = false;

    // Filter candidate orders: non-cancelled orders for this customer with remaining due balance
    // Fully paid orders (due <= 0.01) disappear from candidate list
    final candidateOrders = orders.where((o) {
      final status = _value(o['status'] ?? o['erpStatus'], 'Confirmed').toLowerCase();
      final isCancelled = status.contains('cancel') || o['cancelledAt'] != null;
      if (isCancelled) return false;
      final due = _orderOutstanding(o);
      final isPreselected = preselectedOrderId != null && '${o['id']}' == preselectedOrderId;
      return due > 0.01 || isPreselected;
    }).toList();

    // Sort: preselected first, then highest unpaid orders
    candidateOrders.sort((a, b) {
      if (preselectedOrderId != null) {
        if ('${a['id']}' == preselectedOrderId) return -1;
        if ('${b['id']}' == preselectedOrderId) return 1;
      }
      final remA = _orderOutstanding(a);
      final remB = _orderOutstanding(b);
      return remB.compareTo(remA);
    });

    if (preselectedOrderId != null) {
      final preOrd = candidateOrders.where((o) => '${o['id']}' == preselectedOrderId).firstOrNull;
      if (preOrd != null) {
        final due = _orderOutstanding(preOrd);
        if (due > 0.01) {
          allocated[preselectedOrderId] = due;
          allocControllers[preselectedOrderId] = TextEditingController(text: due.toStringAsFixed(2));
          amountCtrl.text = due.toStringAsFixed(2);
        }
      }
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.isDark ? const Color(0xFF131A17) : const Color(0xFFF9FBF9),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
          final topPadding = MediaQuery.paddingOf(ctx).top;
          final receiptAmount = double.tryParse(amountCtrl.text.replaceAll(',', '').trim()) ?? 0.0;
          final totalAllocated = allocated.values.fold<double>(0.0, (s, a) => s + a);
          final remainingReceipt = receiptAmount - totalAllocated;
          final exceedsReceipt = totalAllocated > (receiptAmount + 0.009);

          String? validationWarning;
          if (receiptAmount <= 0) {
            validationWarning = 'Please enter a valid receipt amount.';
          } else if (pickedReceipt == null) {
            validationWarning = 'Please select a receipt document or image.';
          } else if (allocated.isEmpty || totalAllocated <= 0) {
            validationWarning = 'Please select and allocate payment to at least one sales order.';
          } else if (exceedsReceipt) {
            validationWarning = 'Total allocated (${money.format(totalAllocated)}) exceeds receipt amount (${money.format(receiptAmount)}) by ${money.format(totalAllocated - receiptAmount)}! You cannot exceed the receipt amount.';
          }

          final canSubmit = !isSubmitting && validationWarning == null;

          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: keyboard,
                top: math.max(30.0, topPadding + 16.0),
                left: 18,
                right: 18,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: widget.isDark ? Colors.white24 : Colors.black26,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .2),
                                child: Icon(Icons.receipt_long_rounded, color: widget.isDark ? const Color(0xFF26C4AF) : sea),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Attach Payment Receipt', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                                    Text(
                                      'Allocate payment across orders for $selectedCustomerName',
                                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Receipt Amount Field (Manual entry)
                          TextField(
                            controller: amountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            enabled: !isSubmitting,
                            onChanged: (_) => setModalState(() {}),
                            decoration: InputDecoration(
                              labelText: 'Receipt Amount (LKR) *',
                              hintText: 'e.g. 50000.00',
                              prefixIcon: const Icon(Icons.attach_money_rounded),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // File Picker Button
                          OutlinedButton.icon(
                            onPressed: isSubmitting ? null : () async {
                              try {
                                final result = await FilePicker.platform.pickFiles(
                                  type: FileType.custom,
                                  allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'gif'],
                                  withData: true,
                                );
                                if (result != null && result.files.isNotEmpty) {
                                  final f = result.files.single;
                                  if (f.size > 15 * 1024 * 1024 || f.bytes == null) {
                                    throw Exception('File size must be below 15 MB');
                                  }
                                  setModalState(() {
                                    pickedReceipt = f;
                                  });
                                }
                              } catch (err) {
                                _msg('File selection error: $err');
                              }
                            },
                            icon: const Icon(Icons.add_photo_alternate_outlined),
                            label: Text(
                              pickedReceipt == null
                                  ? 'Select Receipt File (PDF or Image) *'
                                  : 'Selected: ${pickedReceipt!.name} (${(pickedReceipt!.size / 1024).toStringAsFixed(1)} KB)',
                              overflow: TextOverflow.ellipsis,
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Reference / Note Field
                          TextField(
                            controller: noteCtrl,
                            enabled: !isSubmitting,
                            decoration: InputDecoration(
                              labelText: 'Payment Reference / Bank Slip No',
                              hintText: 'e.g. Bank Transfer Ref #9281, Cheque #00291',
                              prefixIcon: const Icon(Icons.note_alt_outlined),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Order Linking Section Header
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'LINK SALES ORDERS (${candidateOrders.length})',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  letterSpacing: 1.0,
                                  color: widget.isDark ? Colors.white70 : Colors.black87,
                                ),
                              ),
                              if (receiptAmount > 0)
                                TextButton.icon(
                                  onPressed: () {
                                    setModalState(() {
                                      double available = receiptAmount;
                                      allocated.clear();
                                      allocControllers.clear();
                                      for (final o in candidateOrders) {
                                        if (available <= 0) break;
                                        final orderId = '${o['id']}';
                                        final due = _orderOutstanding(o);
                                        if (due > 0.01) {
                                          final toAlloc = math.min(available, due);
                                          allocated[orderId] = toAlloc;
                                          allocControllers[orderId] = TextEditingController(text: toAlloc.toStringAsFixed(2));
                                          available -= toAlloc;
                                        }
                                      }
                                    });
                                  },
                                  icon: const Icon(Icons.auto_awesome, size: 14),
                                  label: const Text('Auto-Allocate', style: TextStyle(fontSize: 11)),
                                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),

                          if (candidateOrders.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.grey.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text('All sales orders are fully paid. No outstanding orders to link.', style: TextStyle(fontSize: 12)),
                            )
                          else
                            ...candidateOrders.map((ord) {
                              final orderId = '${ord['id']}';
                              final isLinked = allocated.containsKey(orderId);
                              final soNo = _value(ord['soNo'], 'Order');
                              final grandTotal = _amount(ord['total']) + _amount(ord['courierCharge']);
                              final paid = _orderPaidAmount(ord);
                              final due = _orderOutstanding(ord);

                              if (!allocControllers.containsKey(orderId)) {
                                allocControllers[orderId] = TextEditingController(
                                  text: isLinked ? (allocated[orderId]?.toStringAsFixed(2) ?? '') : '',
                                );
                              }

                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: isLinked
                                      ? (widget.isDark ? const Color(0xFF1F2F29) : const Color(0xFFF0FDF4))
                                      : (widget.isDark ? const Color(0xFF161F1C) : Colors.white),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isLinked
                                        ? (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: 0.5)
                                        : (widget.isDark ? Colors.white12 : Colors.black12),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Checkbox(
                                          value: isLinked,
                                          visualDensity: VisualDensity.compact,
                                          onChanged: (val) {
                                            setModalState(() {
                                              if (val == true) {
                                                final curAlloc = allocated.values.fold<double>(0.0, (s, a) => s + a);
                                                final curRem = math.max(0.0, receiptAmount - curAlloc);
                                                final initial = math.min(curRem, due > 0 ? due : curRem);
                                                allocated[orderId] = initial;
                                                allocControllers[orderId]?.text = initial > 0 ? initial.toStringAsFixed(2) : '';
                                              } else {
                                                allocated.remove(orderId);
                                                allocControllers[orderId]?.text = '';
                                              }
                                            });
                                          },
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(soNo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                                              Text(
                                                'Total: ${money.format(grandTotal)} · Paid: ${money.format(paid)} · Due: ${money.format(due)}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: due > 0 ? const Color(0xFFE05638) : const Color(0xFF087B62),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (isLinked && due > 0)
                                          TextButton(
                                            onPressed: () {
                                              setModalState(() {
                                                allocated[orderId] = due;
                                                allocControllers[orderId]?.text = due.toStringAsFixed(2);
                                              });
                                            },
                                            child: const Text('Full Due', style: TextStyle(fontSize: 11)),
                                          ),
                                      ],
                                    ),
                                    if (isLinked) ...[
                                      const SizedBox(height: 6),
                                      Padding(
                                        padding: const EdgeInsets.only(left: 36, right: 6),
                                        child: TextField(
                                          controller: allocControllers[orderId],
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          enabled: !isSubmitting,
                                          onChanged: (val) {
                                            final parsed = double.tryParse(val.replaceAll(',', '').trim()) ?? 0.0;
                                            setModalState(() {
                                              allocated[orderId] = parsed;
                                            });
                                          },
                                          decoration: InputDecoration(
                                            labelText: 'Allocated Amount for $soNo (LKR)',
                                            hintText: '0.00',
                                            prefixText: 'LKR ',
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                            isDense: true,
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            }),

                          const SizedBox(height: 12),

                          // Allocation Summary Box
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: exceedsReceipt
                                  ? const Color(0xFFC92A2A).withValues(alpha: 0.12)
                                  : (widget.isDark ? const Color(0xFF1B2823) : const Color(0xFFF0FDF4)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: exceedsReceipt
                                    ? const Color(0xFFC92A2A)
                                    : (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: 0.4),
                              ),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Receipt Total:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                    Text(money.format(receiptAmount), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Total Allocated:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                    Text(
                                      money.format(totalAllocated),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: exceedsReceipt ? const Color(0xFFC92A2A) : (widget.isDark ? const Color(0xFF26C4AF) : sea),
                                      ),
                                    ),
                                  ],
                                ),
                                const Divider(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      exceedsReceipt ? 'Exceeds By:' : 'Unallocated Balance:',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: exceedsReceipt ? const Color(0xFFC92A2A) : null,
                                      ),
                                    ),
                                    Text(
                                      money.format(remainingReceipt.abs()),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: exceedsReceipt ? const Color(0xFFC92A2A) : null,
                                      ),
                                    ),
                                  ],
                                ),
                                if (validationWarning != null) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        exceedsReceipt ? Icons.error_outline_rounded : Icons.info_outline_rounded,
                                        size: 14,
                                        color: exceedsReceipt ? const Color(0xFFC92A2A) : Colors.orange,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          validationWarning,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: exceedsReceipt ? const Color(0xFFC92A2A) : Colors.orange,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),

                          // Submit Button
                          ElevatedButton(
                            onPressed: !canSubmit
                                ? null
                                : () async {
                                    setModalState(() => isSubmitting = true);
                                    try {
                                      final bytes = pickedReceipt!.bytes;
                                      if (bytes == null) throw Exception('File content not readable');
                                      final fileBase64 = base64Encode(bytes);

                                      final linkedList = allocated.entries.where((e) => e.value > 0).map((e) {
                                        final ord = orders.firstWhere((o) => '${o['id']}' == e.key, orElse: () => <String, dynamic>{});
                                        final grandTotal = _amount(ord['total']) + _amount(ord['courierCharge']);
                                        return {
                                          'orderId': e.key,
                                          'soNo': _value(ord['soNo']),
                                          'allocatedAmount': e.value,
                                          'orderTotal': grandTotal,
                                        };
                                      }).toList();

                                      try {
                                        await widget.api.call('record_payment', {
                                          'customerId': customerId,
                                          'customerName': selectedCustomerName,
                                          'amount': receiptAmount,
                                          'note': noteCtrl.text.trim(),
                                          'fileName': pickedReceipt!.name,
                                          'contentBase64': fileBase64,
                                          'linkedOrders': linkedList,
                                        });
                                      } catch (err) {
                                        if (err.toString().toLowerCase().contains('unknown action')) {
                                          for (final link in linkedList) {
                                            await widget.api.call('attach_order_receipt', {
                                              'orderId': link['orderId'],
                                              'fileName': pickedReceipt!.name,
                                              'contentBase64': fileBase64,
                                              'note': '${noteCtrl.text.trim()}${noteCtrl.text.trim().isNotEmpty ? ' · ' : ''}Allocated: ${money.format(link['allocatedAmount'])}',
                                            });
                                          }
                                        } else {
                                          rethrow;
                                        }
                                      }

                                      if (!mounted) return;
                                      Navigator.pop(ctx);
                                      _msg('Payment receipt recorded and allocated successfully!');
                                      await refresh();
                                    } catch (e) {
                                      setModalState(() => isSubmitting = false);
                                      _msg('Failed to record payment: $e');
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: isSubmitting
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Text('Record & Link Payment', style: TextStyle(fontWeight: FontWeight.w900)),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

    Color _orderStatusColor(String status) {
    final s = status.toLowerCase();
    if (s.contains('cancel')) return const Color(0xFFC92A2A);
    if (s.contains('delivered') || s.contains('complete')) return const Color(0xFF087B62);
    if (s.contains('transit') || s.contains('courier') || s.contains('dispatch')) return const Color(0xFF2862C4);
    if (s.contains('ready') || s.contains('awaiting')) return const Color(0xFFB5701B);
    return const Color(0xFF1E8276);
  }

  Future<void> _openAttachedInvoice(dynamic data) async {
    final att = data['invoiceAttachment'];
    if (att is! Map) {
      _msg('No invoice file is attached to this order yet.');
      return;
    }
    final url = '${att['url'] ?? ''}'.trim();
    final dataUrl = '${att['dataUrl'] ?? ''}'.trim();
    final fileName = '${att['fileName'] ?? 'Invoice'}'.trim();

    if (url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    }

    if (dataUrl.startsWith('data:image/') && dataUrl.contains(',')) {
      try {
        final b64 = dataUrl.split(',').last;
        final bytes = base64Decode(b64);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
            insetPadding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
                  child: Row(
                    children: [
                      const Icon(Icons.receipt_long_rounded, color: Color(0xFF0F766E)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.72),
                  child: InteractiveViewer(
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        );
        return;
      } catch (e) {
        _msg('Could not preview invoice image: $e');
        return;
      }
    }

    if (dataUrl.startsWith('data:application/pdf') && dataUrl.contains(',')) {
      try {
        final b64 = dataUrl.split(',').last;
        final bytes = base64Decode(b64);
        final safeName = fileName.toLowerCase().endsWith('.pdf') ? fileName : '$fileName.pdf';
        final outFile = File('${Directory.systemTemp.path}${Platform.pathSeparator}$safeName');
        await outFile.writeAsBytes(bytes, flush: true);
        _msg('Invoice PDF saved locally: $safeName');
        return;
      } catch (e) {
        _msg('Could not open invoice PDF: $e');
        return;
      }
    }

    _msg('Invoice file link is unavailable for this order.');
  }

  Widget _orderCard(dynamic data, int index) {
    final isDark = widget.isDark;
    final status = _value(data['status'] ?? data['erpStatus'], 'Confirmed');
    final isCancelled = status.toLowerCase().contains('cancel') || data['cancelledAt'] != null;
    final statusColor = _orderStatusColor(status);
    final soNo = _value(data['soNo'], 'Sales Order');
    final receiptList = (data['receiptAttachments'] is List && (data['receiptAttachments'] as List).isNotEmpty)
        ? (data['receiptAttachments'] as List)
        : (data['receiptAttachment'] is Map ? [data['receiptAttachment']] : []);
    final itemTotal = _amount(data['total']);
    final courierCharge = _amount(data['courierCharge']);
    final grandTotal = itemTotal + courierCharge;
    final courierTracking = _value(data['courierTrackingNo']);
    final courierName = _value(data['courierName']);
    final hasCourierCharge = courierCharge > 0;
    final invoiceNo = _value(data['invoiceNo'] ?? data['invoice_no']);
    final hasInvoiceFile = data['invoiceAttachment'] is Map &&
        ('${data['invoiceAttachment']['url'] ?? ''}'.trim().isNotEmpty ||
            '${data['invoiceAttachment']['dataUrl'] ?? ''}'.trim().isNotEmpty);

    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: 280 + (index % 8) * 35),
      curve: Curves.easeOutCubic,
      tween: Tween<double>(begin: 0.0, end: 1.0),
      builder: (context, anim, child) => Transform.translate(
        offset: Offset(0, 16 * (1.0 - anim)),
        child: Opacity(opacity: anim, child: child),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showOrderDetails(data),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            color: statusColor.withValues(alpha: isDark ? .24 : .13),
            child: Row(children: [
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(right: 7),
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: statusColor.withValues(alpha: 0.7), blurRadius: 4, spreadRadius: 1),
                  ],
                ),
              ),
              Text(
                'ORDER STATUS: ',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w900,
                  color: statusColor,
                ),
              ),
              Text(
                status.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: statusColor,
                ),
              ),
              const Spacer(),
              Text(
                _date(data['updatedAt'] ?? data['date']),
                style: TextStyle(fontSize: 11, color: isDark ? const Color(0xFFA0B3AB) : Colors.black54),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(15),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(
                    soNo,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                  ),
                ),
                Builder(builder: (_) {
                  final rawStatus = _value(data['status'], isCancelled ? 'Cancelled' : 'Confirmed');
                  final sLow = rawStatus.toLowerCase();
                  Color bg = const Color(0xFF0F766E);
                  if (isCancelled || sLow.contains('cancel')) {
                    bg = const Color(0xFFC92A2A);
                  } else if (sLow.contains('deliver') || sLow.contains('complet')) {
                    bg = const Color(0xFF15803D);
                  } else if (sLow.contains('dispatch')) {
                    bg = const Color(0xFF0284C7);
                  } else if (sLow.contains('prod') || sLow.contains('hold') || sLow.contains('pend')) {
                    bg = const Color(0xFFD97706);
                  } else if (sLow.contains('ready')) {
                    bg = const Color(0xFF7C3AED);
                  }
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      rawStatus.toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900),
                    ),
                  );
                }),
              ]),
              const SizedBox(height: 5),
              Text(
                '${_date(data['date'])} • ${_value(data['customerName'])} • ${NumberFormat.compact().format((data['lines'] as List?)?.length ?? 1)} items',
                style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFF90A39B) : Colors.black54),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Text(
                  money.format(grandTotal),
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: isDark ? const Color(0xFF26C4AF) : sea),
                ),
                if (courierCharge > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '(Incl. Courier ${money.format(courierCharge)})',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isDark ? const Color(0xFF26C4AF) : sea),
                  ),
                ],
                if (_amount(data['paidAmount']) > 0) ...[
                  const SizedBox(width: 8),
                  Text(
                    '• Paid: ${money.format(_amount(data['paidAmount']))}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF087B62)),
                  ),
                ],
                if (_orderOutstanding(data) > 0 && _amount(data['paidAmount']) > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '• Due: ${money.format(_orderOutstanding(data))}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFE05638)),
                  ),
                ],
                if (data['customerRef'] != null && '${data['customerRef']}'.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text('• PO: ${_value(data['customerRef'])}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
                if (data['erpSONo'] != null && '${data['erpSONo']}'.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text('• ERP: ${_value(data['erpSONo'])}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ]),
              if (invoiceNo.isNotEmpty || data['invoiceAttachment'] is Map || courierCharge > 0 || courierTracking.isNotEmpty || receiptList.isNotEmpty || data['poAttachment'] is Map) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  if (invoiceNo.isNotEmpty || hasInvoiceFile)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: hasInvoiceFile ? () => _openAttachedInvoice(data) : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F766E),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_circle_rounded, size: 13, color: Colors.white),
                            const SizedBox(width: 4),
                            Text(
                              invoiceNo.isNotEmpty ? 'Invoice Details - Attached (#$invoiceNo)' : 'Invoice Details - Attached',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                            if (hasInvoiceFile) ...[
                              const SizedBox(width: 5),
                              const Icon(Icons.download_rounded, size: 13, color: Colors.white),
                            ],
                          ],
                        ),
                      ),
                    ),
                  if (courierCharge > 0 || courierTracking.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.local_shipping_rounded, size: 13, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            courierCharge > 0 ? 'Courier Fee - Added (${money.format(courierCharge)})' : 'Courier Fee - Added',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  if (receiptList.isNotEmpty)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _viewOrderReceipt(data, 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF15803D),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.verified_rounded, size: 13, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            'Receipt - Attached${receiptList.length > 1 ? ' (${receiptList.length})' : ''}',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.visibility_rounded, size: 12, color: Colors.white),
                        ]),
                      ),
                    ),
                  if (data['poAttachment'] is Map)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF475569),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.attach_file, size: 13, color: Colors.white),
                        const SizedBox(width: 4),
                        Text('PO - Attached', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                      ]),
                    ),
                ]),
              ],
              if (courierTracking.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(children: [
                  Icon(Icons.local_shipping_outlined, size: 13, color: isDark ? const Color(0xFF26C4AF) : sea),
                  const SizedBox(width: 4),
                  Text(
                    '${courierName.isNotEmpty ? courierName : 'Courier'}: $courierTracking',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: isDark ? const Color(0xFF26C4AF) : sea),
                  ),
                ]),
              ],
              const SizedBox(height: 12),
              Row(children: [
                OutlinedButton.icon(
                  onPressed: () => _showOrderDetails(data),
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: const Text('View Details'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                if (hasInvoiceFile) ...[
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => _openAttachedInvoice(data),
                    icon: const Icon(Icons.receipt_long_rounded, size: 14),
                    label: const Text('Get Invoice', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 34),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
                // Tracking button (strictly shown only when tracking number is assigned)
                if (courierTracking.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => CityPakTrackingDialog.show(
                      context,
                      trackingNumber: courierTracking,
                      orderNo: soNo,
                      customerName: _value(data['customerName']),
                      courierName: courierName.isNotEmpty ? courierName : 'CityPak Courier',
                      courierCharge: courierCharge > 0 ? courierCharge : null,
                      deliveryAddress: _value(data['shipTo'] is Map ? data['shipTo']['address'] : ''),
                    ),
                    icon: const Icon(Icons.near_me_rounded, size: 14),
                    label: const Text('Tracking', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                if (isAdmin && !isCancelled) ...[
                  IconButton(
                    tooltip: 'Reprint Stores Thermal Receipt',
                    icon: const Icon(Icons.print_outlined, size: 20),
                    onPressed: () async {
                      try {
                        _msg('Queueing thermal receipt for Stores printer...');
                        await widget.api.call('reprint_order', {
                          'soId': data['id'],
                          'sequence': 1,
                        });
                        _msg('Stores receipt reprint queued successfully');
                      } catch (e) {
                        _msg('Reprint request failed: $e');
                      }
                    },
                  ),
                ],
                if (!isCancelled && !hasCourierCharge) ...[
                  TextButton.icon(
                    onPressed: () => _promptCancelOrder(data),
                    icon: const Icon(Icons.cancel_outlined, size: 16, color: const Color(0xFFC92A2A)),
                    label: const Text('Cancel Order', style: TextStyle(color: Color(0xFFC92A2A), fontSize: 12)),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                ] else if (!isCancelled && hasCourierCharge) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: .2)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.lock_outline, size: 13, color: Color(0xFF0284C7)),
                        SizedBox(width: 4),
                        Text(
                          'Cancellation Locked',
                          style: TextStyle(color: Color(0xFF0284C7), fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ]),
            ]),
          ),
        ]),
      ),
    ),
            // Prominent Tracking button outside the card when tracking is added
            if (courierTracking.isNotEmpty) ...[
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => CityPakTrackingDialog.show(
                    context,
                    trackingNumber: courierTracking,
                    orderNo: soNo,
                    customerName: _value(data['customerName']),
                    courierName: courierName.isNotEmpty ? courierName : 'CityPak Courier',
                    courierCharge: courierCharge > 0 ? courierCharge : null,
                    deliveryAddress: _value(data['shipTo'] is Map ? data['shipTo']['address'] : ''),
                  ),
                  icon: const Icon(Icons.local_shipping_rounded, size: 17),
                  label: Text(
                    'Track Delivery • ${courierName.isNotEmpty ? courierName : 'CityPak'} (#$courierTracking)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    elevation: 1,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // -----------------------------------------------------------
  // Tab 3: Quotation Request Workflow (Filtered to active customer)
  // -----------------------------------------------------------
  Widget _requests() {
    final term = requestSearch.toLowerCase().trim();
    final filtered = requests.where((r) =>
        '${r['requestNo']} ${r['customerName']} ${r['description']} ${r['status']} ${r['category']}'
            .toLowerCase()
            .contains(term)).toList();

    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const PageStorageKey('requests_scroll'),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
        children: [
          _hero(
            'QUOTATION WORKFLOW',
            'New Quotation Request',
            '${requests.length} requests for $selectedCustomerName · Custom labels, printers, scanners',
            Icons.request_quote_rounded,
            const Color(0xFFFFECDD),
            const Color(0xFF352618),
          ),
          const SizedBox(height: 16),
          _customerSelector(),
          ElevatedButton.icon(
            onPressed: _openNewQuotationRequestModal,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Create New Quotation Request'),
          ),
          const SizedBox(height: 16),
          _searchField('Search requests, category, specifications...', (v) => setState(() {
            requestSearch = v;
            requestPage = 0;
          })),
          const SizedBox(height: 16),
          Text(
            'Requests for $selectedCustomerName (${filtered.length})',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: widget.isDark ? Colors.white : ink),
          ),
          const SizedBox(height: 12),
          if (switchingCustomer)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (filtered.isEmpty) _empty('No quotation requests found for $selectedCustomerName.', Icons.request_quote_outlined),
            ..._page(filtered, requestPage).asMap().entries.map((e) => _requestCard(e.value, e.key + requestPage * pageSize)),
            _pager(filtered.length, requestPage, (p) => setState(() => requestPage = p)),
          ],
        ],
      ),
    );
  }

  Widget _requestCard(dynamic data, int index) {
    final isDark = widget.isDark;
    final status = _value(data['status'], 'Pending');
    final color = _orderStatusColor(status);
    final reqNo = _value(data['requestNo'], 'Quotation Request');
    final total = _amount(data['total']);

    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: 280 + (index % 8) * 35),
      curve: Curves.easeOutCubic,
      tween: Tween<double>(begin: 0.0, end: 1.0),
      builder: (context, anim, child) => Transform.translate(
        offset: Offset(0, 16 * (1.0 - anim)),
        child: Opacity(opacity: anim, child: child),
      ),
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => _showRequestDetails(data),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 52,
                height: 58,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark ? const [Color(0xFF0F5752), Color(0xFF073B4C)] : const [Color(0xFFE0F3EC), Color(0xFFC7EBDD)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(Icons.request_quote_rounded, color: isDark ? const Color(0xFF26C4AF) : sea, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(reqNo, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: .15),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: color.withValues(alpha: .35)),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.only(right: 5),
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: color.withValues(alpha: .7), blurRadius: 4, spreadRadius: 1)],
                          ),
                        ),
                        Text(
                          status.toUpperCase(),
                          style: TextStyle(color: color, fontSize: 9.5, fontWeight: FontWeight.w900),
                        ),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    _value(data['description']),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: Text(
                        '${_value(data['customerName'])} • Qty: ${_value(data['quantity'])} • ${_date(data['createdAt'])}',
                        style: TextStyle(fontSize: 11, color: isDark ? const Color(0xFF90A39B) : Colors.black54),
                      ),
                    ),
                    if (total > 0)
                      Text(
                        'LKR ${money.format(total)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: isDark ? const Color(0xFF26C4AF) : sea,
                        ),
                      ),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  static const String _partnerAppVersion = '1.0.11';
  static const String _githubRepoSlug = 'Neth8/softcreation-partner-releases';
  static const MethodChannel _appUpdaterChannel = MethodChannel('app_updater');
  bool _checkingUpdate = false;

  String _buildAiLiveContext() {
    final user = widget.api.user;
    final activeOrders = orders.where((o) => o['status'] != 'Cancelled' && o['cancelledAt'] == null).toList();
    double totalDue = 0;
    for (final o in activeOrders) {
      final grand = _amount(o['total']) + _amount(o['courierCharge']);
      final paid = _amount(o['paidAmount']);
      if (grand > paid) totalDue += (grand - paid);
    }
    final pendingReqs = requests.where((r) => '${r['status'] ?? 'Pending'}' == 'Pending').toList();
    return [
      'User: ${_value(user?['display'])} (@${_value(user?['username'])}, Role: ${_value(user?['role'])})',
      'Selected Customer: $selectedCustomerName',
      'Approved Price Items: ${items.length}',
      'Active Orders: ${activeOrders.length} | Total Outstanding Balance: LKR ${money.format(totalDue)}',
      'Pending Quotation Requests: ${pendingReqs.length}',
      if (activeOrders.isNotEmpty)
        'Recent Orders:\n${activeOrders.take(8).map((o) => '- ${o['soNo']} | ${o['customerName']} | Total LKR ${money.format(_amount(o['total']) + _amount(o['courierCharge']))} | Paid LKR ${money.format(_amount(o['paidAmount']))} | Status: ${o['status']}').join('\n')}',
      if (pendingReqs.isNotEmpty)
        'Pending Requests:\n${pendingReqs.take(8).map((r) => '- ${r['requestNo']} | ${r['customerName']} | LKR ${money.format(_amount(r['total']))}').join('\n')}',
    ].join('\n');
  }

  int _compareSemver(String a, String b) {
    final pa = a.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final pb = b.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (int i = 0; i < 3; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  Future<void> _checkForGithubUpdate() async {
    setState(() => _checkingUpdate = true);
    try {
      final resp = await http.get(
        Uri.parse('https://api.github.com/repos/$_githubRepoSlug/releases/latest'),
        headers: const {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 12));

      if (!mounted) return;
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final tag = '${data['tag_name'] ?? ''}'.trim();
        final notes = '${data['body'] ?? ''}'.trim();
        final htmlUrl = '${data['html_url'] ?? 'https://github.com/$_githubRepoSlug/releases'}';
        String downloadUrl = htmlUrl;
        if (data['assets'] is List) {
          for (final asset in (data['assets'] as List)) {
            if (asset is Map && '${asset['name'] ?? ''}'.toLowerCase().endsWith('.apk')) {
              downloadUrl = '${asset['browser_download_url'] ?? htmlUrl}';
              break;
            }
          }
        }
        final hasNewer = tag.isNotEmpty && _compareSemver(tag, _partnerAppVersion) > 0;
        bool downloading = false;
        double progress = 0.0;
        String statusText = '';
        String? downloadedApkPath;
        String? dlError;

        await showDialog<void>(
          context: context,
          barrierDismissible: true,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDlg) {
              Future<void> triggerInstall(String path) async {
                try {
                  final res = await _appUpdaterChannel.invokeMethod<String>(
                    'installApk',
                    {'path': path},
                  );
                  if (res == 'PERMISSION_REQUIRED') {
                    setDlg(() {
                      statusText =
                          'Enable "Allow from this source" for SoftCreation Partner, then tap "Install Update" again.';
                    });
                  } else {
                    setDlg(() {
                      statusText = 'Installer opened. Follow the prompt to finish updating.';
                    });
                  }
                } catch (e) {
                  setDlg(() => dlError = 'Could not open installer: $e');
                }
              }

              Future<void> downloadAndInstall() async {
                if (!downloadUrl.toLowerCase().endsWith('.apk') || !Platform.isAndroid) {
                  await launchUrl(Uri.parse(downloadUrl), mode: LaunchMode.externalApplication);
                  return;
                }
                if (downloadedApkPath != null && await File(downloadedApkPath!).exists()) {
                  await triggerInstall(downloadedApkPath!);
                  return;
                }
                setDlg(() {
                  downloading = true;
                  progress = 0.0;
                  dlError = null;
                  statusText = 'Starting download...';
                });
                final client = http.Client();
                IOSink? sink;
                try {
                  final res = await client
                      .send(http.Request('GET', Uri.parse(downloadUrl)))
                      .timeout(const Duration(seconds: 30));
                  if (res.statusCode != 200) {
                    throw Exception('HTTP ${res.statusCode}');
                  }
                  final total = res.contentLength ?? 0;
                  final path =
                      '${Directory.systemTemp.path}${Platform.pathSeparator}SoftCreation-Partner-$tag.apk';
                  final file = File(path);
                  if (await file.exists()) await file.delete();
                  sink = file.openWrite();
                  int received = 0;
                  await for (final chunk in res.stream) {
                    sink.add(chunk);
                    received += chunk.length;
                    final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
                    final mbTot = total > 0 ? (total / (1024 * 1024)).toStringAsFixed(1) : '?';
                    setDlg(() {
                      progress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
                      statusText = total > 0
                          ? 'Downloading... ${(progress * 100).toStringAsFixed(0)}% ($mbDone / $mbTot MB)'
                          : 'Downloading... $mbDone MB';
                    });
                  }
                  await sink.flush();
                  await sink.close();
                  sink = null;
                  setDlg(() {
                    downloadedApkPath = path;
                    downloading = false;
                    progress = 1.0;
                    statusText = 'Download complete. Opening installer...';
                  });
                  await triggerInstall(path);
                } catch (e) {
                  try {
                    await sink?.close();
                  } catch (_) {}
                  setDlg(() {
                    downloading = false;
                    dlError = 'Download failed: $e';
                  });
                } finally {
                  client.close();
                }
              }

              return AlertDialog(
                title: Text(hasNewer ? 'Update Available ($tag)' : 'App is Up to Date'),
                content: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Installed version: v$_partnerAppVersion'),
                      Text('Latest GitHub release: ${tag.isNotEmpty ? tag : 'v$_partnerAppVersion'}'),
                      if (notes.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        const Text('Release Notes:', style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(notes, style: const TextStyle(fontSize: 12.5)),
                      ],
                      if (downloading || statusText.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        if (downloading)
                          LinearProgressIndicator(value: progress > 0 ? progress : null),
                        const SizedBox(height: 6),
                        Text(statusText, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                      if (dlError != null) ...[
                        const SizedBox(height: 8),
                        Text(dlError!, style: const TextStyle(fontSize: 12, color: Color(0xFFC92A2A))),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: downloading ? null : () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                  if (!downloading)
                    ElevatedButton.icon(
                      onPressed: downloadAndInstall,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                      icon: Icon(
                        downloadedApkPath != null ? Icons.install_mobile_rounded : Icons.download_rounded,
                        size: 18,
                      ),
                      label: Text(
                        downloadedApkPath != null
                            ? 'Install Update'
                            : (hasNewer ? 'Update Now' : 'Reinstall $tag'),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('GitHub Update Check'),
            content: Text(
              'Installed version: v$_partnerAppVersion.\nNo published GitHub Release tag found yet on $_githubRepoSlug (HTTP ${resp.statusCode}).',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await launchUrl(
                    Uri.parse('https://github.com/$_githubRepoSlug/releases'),
                    mode: LaunchMode.externalApplication,
                  );
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open GitHub'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) _msg('Update check failed: $e');
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  // -----------------------------------------------------------
  // Tab 4: Account / Profile
  // -----------------------------------------------------------
  Widget _profile() {
    final isDark = widget.isDark;
    final user = widget.api.user;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _hero(
          'PARTNER PROFILE',
          _value(user?['display'], 'Partner User'),
          'Signed in as ${_value(user?['username'])}',
          Icons.person_outline_rounded,
          const Color(0xFFF1E9FF),
          const Color(0xFF2A1C3E),
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(children: [
              Center(
                child: CircleAvatar(
                  radius: 38,
                  backgroundColor: isDark ? const Color(0xFF1E352E) : mint,
                  child: Icon(Icons.person_rounded, size: 40, color: isDark ? const Color(0xFF26C4AF) : sea),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _value(user?['display']),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
              Text(
                '@${_value(user?['username'])}',
                style: TextStyle(color: isDark ? const Color(0xFF90A39B) : Colors.black54),
              ),
              const SizedBox(height: 18),
              const Divider(),
              _detailLine('Role / Permissions', '${_value(user?['role'])} • Branch Portal Active'),
              _detailLine('Linked Entity', '${_value(user?['companyLinkType'])}: ${_value(user?['companyLinkId'])}'),
              _detailLine('Active Theme', isDark ? 'Dark Mode (Telegram)' : 'Light Mode (Mint/Ivory)'),
              _detailLine('App Version', 'v$_partnerAppVersion'),
              if (isIntroducer) ...[
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: _showIntroducerCustomerPicker,
                  icon: const Icon(Icons.switch_account_outlined),
                  label: const Text('Switch Active Customer'),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _checkingUpdate ? null : _checkForGithubUpdate,
                  icon: _checkingUpdate
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.system_update_rounded),
                  label: Text(
                    _checkingUpdate ? 'Checking GitHub for updates...' : 'Check for Update',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Sign out?'),
                      content: const Text('Are you sure you want to sign out of the Partner Portal?'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign Out')),
                      ],
                    ),
                  );
                  if (ok == true) widget.onLogout();
                },
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Sign out'),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  // -----------------------------------------------------------
  // Action Handlers: Attachments, Details, Cancellation, Checkout
  // -----------------------------------------------------------
  Future<void> _openOrderAttachment(dynamic order, String kind, [int receiptIndex = 0]) async {
    try {
      final response = await widget.api.call('attachment_url', {
        'orderId': '${order['id']}',
        'kind': kind,
        'receiptIndex': receiptIndex,
      });
      final rawUrl = '${response['url'] ?? response['signedUrl'] ?? response['publicUrl'] ?? ''}';
      if (rawUrl.isEmpty) throw Exception('Attachment URL not found');
      final uri = Uri.tryParse(rawUrl);
      if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Unable to open document: $rawUrl');
      }
    } catch (e) {
      _msg('Document preview error: $e');
    }
  }

  Future<void> _viewOrderReceipt(dynamic order, int receiptIndex) async {
    try {
      final list = (order['receiptAttachments'] is List && (order['receiptAttachments'] as List).isNotEmpty)
          ? (order['receiptAttachments'] as List)
          : (order['receiptAttachment'] is Map ? [order['receiptAttachment']] : []);
      final r = (receiptIndex >= 0 && receiptIndex < list.length) ? list[receiptIndex] : (list.isNotEmpty ? list[0] : null);
      final fileName = '${r?['fileName'] ?? r?['name'] ?? 'receipt'}'.toLowerCase();
      final isImage = fileName.endsWith('.png') || fileName.endsWith('.jpg') || fileName.endsWith('.jpeg') || fileName.endsWith('.webp') || fileName.endsWith('.gif');

      final response = await widget.api.call('attachment_url', {
        'orderId': '${order['id']}',
        'kind': 'receipt',
        'receiptIndex': receiptIndex,
      });
      final rawUrl = '${response['url'] ?? response['signedUrl'] ?? response['publicUrl'] ?? ''}';
      if (rawUrl.isEmpty) throw Exception('Receipt URL not available');

      if (isImage) {
        showDialog(
          context: context,
          builder: (ctx) => Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            clipBehavior: Clip.antiAlias,
            backgroundColor: widget.isDark ? const Color(0xFF161F1C) : Colors.white,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  color: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .14),
                  child: Row(
                    children: [
                      Icon(Icons.credit_card_rounded, color: widget.isDark ? const Color(0xFF26C4AF) : sea),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          r?['fileName'] ?? 'Payment Receipt',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Container(
                  constraints: const BoxConstraints(maxHeight: 400),
                  padding: const EdgeInsets.all(12),
                  child: InteractiveViewer(
                    panEnabled: true,
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Center(
                      child: Image.network(
                        rawUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Center(
                          child: Icon(Icons.broken_image_rounded, size: 64, color: Colors.grey),
                        ),
                      ),
                    ),
                  ),
                ),
                if (r?['note'] != null && '${r['note']}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Text('Note: ${r['note']}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final uri = Uri.tryParse(rawUrl);
                            if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
                          },
                          icon: const Icon(Icons.download_rounded, size: 16),
                          label: const Text('Download / Open'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        final uri = Uri.tryParse(rawUrl);
        if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          throw Exception('Unable to open receipt: $rawUrl');
        }
      }
    } catch (e) {
      _msg('Receipt preview error: $e');
    }
  }

  Future<void> _downloadOrderReceipt(dynamic order, int receiptIndex) async {
    try {
      final response = await widget.api.call('attachment_url', {
        'orderId': '${order['id']}',
        'kind': 'receipt',
        'receiptIndex': receiptIndex,
      });
      final rawUrl = '${response['url'] ?? response['signedUrl'] ?? response['publicUrl'] ?? ''}';
      if (rawUrl.isEmpty) throw Exception('Receipt URL not available');
      final uri = Uri.tryParse(rawUrl);
      if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Unable to open / download receipt: $rawUrl');
      }
    } catch (e) {
      _msg('Receipt download error: $e');
    }
  }

  void _openAttachReceiptModal(dynamic order) {
    PlatformFile? pickedReceipt;
    final noteCtrl = TextEditingController();
    bool isUploading = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.isDark ? const Color(0xFF131A17) : const Color(0xFFF9FBF9),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
          final existingList = (order['receiptAttachments'] is List && (order['receiptAttachments'] as List).isNotEmpty)
              ? (order['receiptAttachments'] as List)
              : (order['receiptAttachment'] is Map ? [order['receiptAttachment']] : []);

          return Padding(
            padding: EdgeInsets.only(bottom: keyboard),
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 5,
                        decoration: BoxDecoration(color: Colors.grey.withValues(alpha: .3), borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .18),
                          child: Icon(Icons.receipt_long_rounded, color: widget.isDark ? const Color(0xFF26C4AF) : sea),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Attach Payment Receipt', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                              Text(
                                '${order['soNo']} • ${order['customerName']}',
                                style: const TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: isUploading ? null : () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (widget.isDark ? const Color(0xFF1B2823) : const Color(0xFFF0FDF4)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .3)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Order Items Subtotal:', style: TextStyle(fontSize: 12)),
                              Text(money.format(_amount(order['total'])), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            ],
                          ),
                          if (_amount(order['courierCharge']) > 0) ...[
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Courier Fee (${_value(order['courierName'], 'Courier')}):', style: const TextStyle(fontSize: 12)),
                                Text(money.format(_amount(order['courierCharge'])), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ],
                          const Divider(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Total to Pay:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                              Text(
                                money.format(_amount(order['total']) + _amount(order['courierCharge'])),
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: widget.isDark ? const Color(0xFF26C4AF) : sea),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (existingList.isNotEmpty) ...[
                      Text('Already Attached (${existingList.length}):', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      const SizedBox(height: 6),
                      ...existingList.asMap().entries.map((e) {
                        final item = e.value;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.grey.withValues(alpha: .1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.receipt_rounded, size: 16),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  item['fileName'] ?? 'Receipt',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              TextButton(
                                onPressed: () => _viewOrderReceipt(order, e.key),
                                child: const Text('View', style: TextStyle(fontSize: 11)),
                              ),
                              IconButton(
                                tooltip: 'Download',
                                icon: const Icon(Icons.download_rounded, size: 16),
                                onPressed: () => _downloadOrderReceipt(order, e.key),
                              ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 12),
                    ],
                    OutlinedButton.icon(
                      onPressed: isUploading ? null : () async {
                        try {
                          final result = await FilePicker.platform.pickFiles(
                            type: FileType.custom,
                            allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'gif'],
                            withData: true,
                          );
                          if (result != null && result.files.isNotEmpty) {
                            final f = result.files.single;
                            if (f.size > 15 * 1024 * 1024 || f.bytes == null) {
                              throw Exception('File size must be below 15 MB');
                            }
                            setModalState(() => pickedReceipt = f);
                          }
                        } catch (err) {
                          _msg('File selection error: $err');
                        }
                      },
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(
                        pickedReceipt == null
                            ? 'Select Receipt File (PDF or Image) *'
                            : 'Selected: ${pickedReceipt!.name} (${(pickedReceipt!.size / 1024).toStringAsFixed(1)} KB)',
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    if (pickedReceipt != null) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: noteCtrl,
                        enabled: !isUploading,
                        decoration: InputDecoration(
                          labelText: 'Payment / Transfer Reference Note',
                          hintText: 'e.g. Bank Transfer Ref 88291, Cheque #4928',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    ElevatedButton(
                      onPressed: (pickedReceipt == null || isUploading) ? null : () async {
                        setModalState(() => isUploading = true);
                        try {
                          await widget.api.call('attach_order_receipt', {
                            'orderId': '${order['id']}',
                            'fileName': pickedReceipt!.name,
                            'contentBase64': base64Encode(pickedReceipt!.bytes!),
                            'note': noteCtrl.text.trim(),
                          });
                          if (!mounted) return;
                          Navigator.pop(ctx);
                          _msg('Payment receipt attached to ${order['soNo']}');
                          await refresh();
                        } catch (err) {
                          _msg('Upload failed: $err');
                          setModalState(() => isUploading = false);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: widget.isDark ? const Color(0xFF26C4AF) : sea,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: isUploading
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Text('Upload & Save Receipt', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showOrderDetails(dynamic data) {
    final soNo = _value(data['soNo'], 'Sales Order');
    final status = _value(data['status'] ?? data['erpStatus'], 'Confirmed');
    final isCancelled = status.toLowerCase().contains('cancel') || data['cancelledAt'] != null;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.isDark ? const Color(0xFF131A17) : const Color(0xFFF9FBF9),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .88,
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(color: Colors.grey.withValues(alpha: .3), borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('REPEAT SALES ORDER', style: TextStyle(color: sea, letterSpacing: 1.3, fontSize: 11, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(soNo, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _orderStatusColor(status).withValues(alpha: .18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    style: TextStyle(color: _orderStatusColor(status), fontWeight: FontWeight.w900, fontSize: 11),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              _detailLine('Customer', _value(data['customerName'])),
              _detailLine('Order Date', _date(data['date'])),
              if (data['needDate'] != null && '${data['needDate']}'.isNotEmpty) _detailLine('Required By', _date(data['needDate'])),
              if (data['customerRef'] != null && '${data['customerRef']}'.isNotEmpty) _detailLine('Customer PO / Ref', _value(data['customerRef'])),
              if (_value(data['invoiceNo'] ?? data['invoice_no']).isNotEmpty)
                _detailLine('Invoice Number', '#${_value(data['invoiceNo'] ?? data['invoice_no'])}'),
              _detailLine('Items Subtotal', money.format(_amount(data['total']))),
              if (_amount(data['courierCharge']) > 0 || (data['courierName'] != null && '${data['courierName']}'.isNotEmpty)) ...[
                _detailLine(
                  'Courier Delivery Fee',
                  _amount(data['courierCharge']) > 0
                      ? money.format(_amount(data['courierCharge']))
                      : 'Pending Quote',
                ),
                if (data['courierName'] != null && '${data['courierName']}'.isNotEmpty)
                  _detailLine('Courier Service', _value(data['courierName'])),
                if (data['courierTrackingNo'] != null && '${data['courierTrackingNo']}'.isNotEmpty)
                  _detailLine('Courier Waybill / Tracking', _value(data['courierTrackingNo'])),
              ],
              if (_value(data['courierTrackingNo']).isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 1,
                    ),
                    icon: const Icon(Icons.near_me_rounded, size: 16),
                    label: const Text('Track CityPak Live Delivery', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                    onPressed: () => CityPakTrackingDialog.show(
                      context,
                      trackingNumber: _value(data['courierTrackingNo']),
                      orderNo: soNo,
                      customerName: _value(data['customerName']),
                      courierName: _value(data['courierName']).isNotEmpty ? _value(data['courierName']) : 'CityPak Courier',
                      courierCharge: _amount(data['courierCharge']) > 0 ? _amount(data['courierCharge']) : null,
                      deliveryAddress: _value(data['shipTo'] is Map ? data['shipTo']['address'] : ''),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              _detailLine(
                'Total Amount to Pay',
                money.format(_amount(data['total']) + _amount(data['courierCharge'])),
              ),
              if (data['note'] != null && '${data['note']}'.isNotEmpty) _detailLine('Instructions', _value(data['note'])),
              if (data['erpStatus'] != null) _detailLine('ERP Status', _value(data['erpStatus'])),

              if (data['poAttachment'] is Map)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.attach_file, color: sea),
                  title: Text(_value(data['poAttachment']['fileName'], 'PO File')),
                  subtitle: const Text('Open Customer PO Document'),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => _openOrderAttachment(data, 'po'),
                ),
              if (data['invoiceAttachment'] is Map)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.picture_as_pdf_outlined, color: sea),
                  title: Text(_value(data['invoiceAttachment']['fileName'], 'Invoice PDF')),
                  subtitle: const Text('Open Invoice PDF'),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => _openOrderAttachment(data, 'invoice'),
                ),

              Builder(builder: (context) {
                final receipts = (data['receiptAttachments'] is List && (data['receiptAttachments'] as List).isNotEmpty)
                    ? (data['receiptAttachments'] as List)
                    : (data['receiptAttachment'] is Map ? [data['receiptAttachment']] : []);

                if (receipts.isNotEmpty) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 14),
                      Row(children: [
                        const Text('Payment Receipts', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _openAttachReceiptModal(data);
                          },
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add Another'),
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      ...receipts.asMap().entries.map((entry) {
                        final r = entry.value;
                        if (r is! Map) return const SizedBox.shrink();
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            leading: CircleAvatar(
                              backgroundColor: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .18),
                              child: Icon(Icons.receipt_rounded, color: widget.isDark ? const Color(0xFF26C4AF) : sea, size: 20),
                            ),
                            title: Text(_value(r['fileName'], 'Payment Receipt'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (r['note'] != null && '${r['note']}'.isNotEmpty)
                                  Text('Ref: ${r['note']}', style: const TextStyle(fontSize: 11)),
                                Text(
                                  'Uploaded by ${_value(r['uploadedBy'] ?? r['attached_by'], 'User')}${r['uploadedAt'] != null ? ' • ${_date(r['uploadedAt'])}' : ''}',
                                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                                ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => _viewOrderReceipt(data, entry.key),
                                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                  icon: const Icon(Icons.visibility_outlined, size: 14),
                                  label: const Text('View', style: TextStyle(fontSize: 12)),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: 'Download Receipt',
                                  icon: const Icon(Icons.download_rounded, size: 18),
                                  onPressed: () => _downloadOrderReceipt(data, entry.key),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  );
                } else {
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        _openAttachReceiptModal(data);
                      },
                      icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                      label: const Text('Attach Payment Receipt to Order'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: widget.isDark ? const Color(0xFF26C4AF) : sea,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  );
                }
              }),

              if (data['deliveries'] is List && (data['deliveries'] as List).isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('Delivery Allocations', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 8),
                ...(data['deliveries'] as List).asMap().entries.map((entry) {
                  final del = entry.value;
                  if (del is! Map) return const SizedBox.shrink();
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Destination ${entry.key + 1}: ${_value(del['name'])}', style: const TextStyle(fontWeight: FontWeight.w900)),
                        const SizedBox(height: 3),
                        Text('${_value(del['line1'])}, ${_value(del['line2'])}', style: const TextStyle(fontSize: 12)),
                        Text('Contact: ${_value(del['contact1'])}', style: const TextStyle(fontSize: 12)),
                        if (del['allocations'] is List)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Wrap(
                              spacing: 8,
                              children: (del['allocations'] as List).map<Widget>((a) => Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text('Line ${(a['lineIndex'] ?? 0) + 1}: ${a['qty']} units', style: const TextStyle(fontSize: 11)),
                              )).toList(),
                            ),
                          ),
                      ]),
                    ),
                  );
                }),
              ],

              if (data['lines'] is List && (data['lines'] as List).isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('Ordered Items Breakdown', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 8),
                ...(data['lines'] as List).map<Widget>((l) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_value(l['desc'], 'Item'), style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text(
                            [l['size'], l['material'], l['layout']].where((s) => s != null && '$s'.isNotEmpty).join(' • '),
                            style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                          ),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('Qty: ${_value(l['qty'])}', style: const TextStyle(fontWeight: FontWeight.w900)),
                        Text(money.format(_amount(l['price'])), style: const TextStyle(fontSize: 11.5, color: sea)),
                      ]),
                    ]),
                  ),
                )),
              ],

              const SizedBox(height: 16),
              if (isAdmin && !isCancelled) ...[
                ElevatedButton.icon(
                  onPressed: () async {
                    try {
                      _msg('Queueing thermal receipt for Stores printer...');
                      await widget.api.call('reprint_order', {
                        'soId': data['id'],
                        'sequence': 1,
                      });
                      _msg('Stores receipt reprint queued successfully');
                    } catch (e) {
                      _msg('Reprint request failed: $e');
                    }
                  },
                  icon: const Icon(Icons.print_rounded),
                  label: const Text('Reprint Stores Thermal Receipt'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFB5701B),
                    foregroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (!isCancelled && _amount(data['courierCharge']) <= 0) ...[
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _promptCancelOrder(data);
                  },
                  icon: const Icon(Icons.cancel_outlined, color: Color(0xFFC92A2A)),
                  label: const Text('Cancel Sales Order', style: TextStyle(color: Color(0xFFC92A2A))),
                ),
              ] else if (!isCancelled && _amount(data['courierCharge']) > 0) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: .08),
                    border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: .25)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: const [
                      Icon(Icons.lock_outline, size: 18, color: Color(0xFF0284C7)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Order cannot be cancelled: Courier delivery fee has been added and dispatch is in progress.',
                          style: TextStyle(fontSize: 12, color: Color(0xFF0369A1), fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _promptCancelOrder(dynamic order) async {
    if (_amount(order['courierCharge']) > 0) {
      _msg('This order cannot be cancelled because a courier charge has already been added.');
      return;
    }
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Sales Order'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Are you sure you want to cancel order ${order['soNo']}? Original receipts stay in the SPGS audit trail.'),
          const SizedBox(height: 12),
          TextField(
            controller: reasonCtrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Cancellation reason (required) *'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep Order')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFC92A2A)),
            onPressed: () {
              if (reasonCtrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Confirm Cancellation'),
          ),
        ],
      ),
    );

    if (ok == true && reasonCtrl.text.trim().isNotEmpty) {
      try {
        await widget.api.call('cancel_order', {
          'orderId': '${order['id']}',
          'reason': reasonCtrl.text.trim(),
        });
        _msg('Sales Order ${order['soNo']} has been cancelled.');
        await refresh();
      } catch (e) {
        _msg('Cancellation failed: $e');
      }
    }
  }

  void _showRequestDetails(dynamic data) {
    final isDark = widget.isDark;
    final status = _value(data['status'], 'Pending Review');
    final color = _orderStatusColor(status);
    final reqNo = _value(data['requestNo'], 'Quotation Request');
    final lines = (data['lines'] as List?) ?? (data['items'] as List?) ?? [];
    final customer = data['customer'] is Map ? data['customer'] : null;
    final isSeparate = customer?['separateDelivery'] == true || data['separateDelivery'] == true;
    final total = _amount(data['total']);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF131A17) : const Color(0xFFF9FBF9),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: ListView(
            shrinkWrap: true,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(color: Colors.grey.withValues(alpha: .3), borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('BRANCH QUOTATION REQUEST', style: TextStyle(color: isDark ? const Color(0xFF26C4AF) : sea, letterSpacing: 1.3, fontSize: 11, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(reqNo, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: color.withValues(alpha: .4)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: color.withValues(alpha: .6), blurRadius: 4, spreadRadius: 1)],
                      ),
                    ),
                    Text(status.toUpperCase(), style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w900)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              _detailLine('Customer', _value(data['customerName'])),
              if (customer != null && customer['phone'] != null)
                _detailLine('Contact Phone', _value(customer['phone'])),
              if (customer != null && customer['email'] != null && '${customer['email']}'.isNotEmpty)
                _detailLine('Email', _value(customer['email'])),
              if (customer != null && customer['address'] != null && '${customer['address']}'.isNotEmpty)
                _detailLine('Customer Address', _value(customer['address'])),
              if (isSeparate) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (isDark ? const Color(0xFF23322B) : const Color(0xFFEAF5EF)).withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('SEPARATE DELIVERY LOCATION', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: sea)),
                    const SizedBox(height: 4),
                    Text('Receiver: ${_value(customer?['deliveryCustomerName'] ?? customer?['receiverName'] ?? data['customerName'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    Text('${_value(customer?['deliveryLine1'])}, ${_value(customer?['deliveryLine2'])}', style: const TextStyle(fontSize: 12)),
                    Text('Contact: ${_value(customer?['deliveryContact'])} ${customer?['deliveryContact2'] != null ? '• ' + _value(customer?['deliveryContact2']) : ''}', style: const TextStyle(fontSize: 12)),
                  ]),
                ),
              ],
              const SizedBox(height: 8),
              _detailLine('Payment Mode', _value(data['payMode'], 'Credit')),
              _detailLine('VAT Requirement', _value(data['vatMode']) == 'vat18' ? 'VAT Breakdown (18%)' : 'No VAT Breakdown'),
              if (total > 0)
                _detailLine('Estimated Total', 'LKR ${money.format(total)}'),
              _detailLine('Submitted Date', _date(data['createdAt'])),
              if (data['note'] != null && '${data['note']}'.isNotEmpty)
                _detailLine('Request Notes', _value(data['note'])),
              const SizedBox(height: 12),
              if (lines.isNotEmpty) ...[
                Text('Requested Items (${lines.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                const SizedBox(height: 8),
                for (int i = 0; i < lines.length; i++) ...[
                  Builder(builder: (ctx) {
                    final it = lines[i];
                    final desc = _value(it['desc'] ?? it['item'] ?? 'ELP');
                    final size = _value(it['size']);
                    final mat = _value(it['material']);
                    final layout = _value(it['layout']);
                    final pcs = it['pcs'] != null && '${it['pcs']}'.isNotEmpty ? '${it['pcs']} pcs' : '';
                    final specs = [size, mat, layout, pcs].where((s) => s.isNotEmpty).join(' • ');
                    final tier = _cleanCategoryName(_value(it['priceTier'] ?? it['tier']));
                    final qty = it['qty'] ?? 1;
                    final unit = _value(it['unit'], 'Rolls');
                    final price = _amount(it['price']);
                    final amount = price * (qty as num);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E2824) : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: isDark ? const Color(0xFF283A33) : const Color(0xFFE2EBE5)),
                      ),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(desc, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
                            if (specs.isNotEmpty)
                              Text(specs, style: TextStyle(fontSize: 11.5, color: isDark ? const Color(0xFF90A39B) : Colors.black54)),
                            if (tier.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text('Tier: $tier', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: isDark ? const Color(0xFF26C4AF) : sea)),
                              ),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('$qty $unit', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                          if (price > 0) ...[
                            Text('@ LKR ${money.format(price)}', style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                            Text('LKR ${money.format(amount)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: sea)),
                          ],
                        ]),
                      ]),
                    );
                  }),
                ],
              ],
              const SizedBox(height: 16),
              ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          ),
        ),
      ),
    );
  }

  void _openNewQuotationRequestModal() async {
    final selectedCustomer = selectedCustomerName;
    final selectedCust = customers.firstWhere((c) => '${c['id']}' == customerId, orElse: () => null);
    final initialPhone = selectedCust != null ? _value(selectedCust['phone']) : '';
    final initialEmail = selectedCust != null ? _value(selectedCust['email']) : '';
    final initialAddress = selectedCust != null ? _value(selectedCust['address']) : '';
    final initialDelivery = selectedCust != null ? _value(selectedCust['delivery']) : '';

    final custPriceCatIds = (selectedCust != null && selectedCust['priceCategoryIds'] is List)
        ? (selectedCust['priceCategoryIds'] as List).map((e) => '$e').where((e) => e.isNotEmpty).toList()
        : <String>[];

    final res = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: widget.isDark ? const Color(0xFF141D19) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => BranchQuotationRequestDeskSheet(
        customerName: selectedCustomer,
        initialPhone: initialPhone,
        initialEmail: initialEmail,
        initialAddress: initialAddress.isNotEmpty ? initialAddress : initialDelivery,
        existingItems: items,
        isDark: widget.isDark,
        isAdmin: isAdmin,
        priceCategories: priceCategories.isNotEmpty ? priceCategories : widget.api.priceCategories,
        devices: devices.isNotEmpty ? devices : widget.api.devices,
        supplies: supplies.isNotEmpty ? supplies : widget.api.supplies,
        pricing: pricing.isNotEmpty ? pricing : widget.api.pricing,
        customerPriceCategoryIds: custPriceCatIds,
        userProfile: widget.api.user,
      ),
    );

    if (res != null) {
      try {
        _msg('Submitting quotation request to SPGS desk...');
        await widget.api.call('submit_request', {
          'customerId': customerId,
          'customerName': selectedCustomer,
          'category': res['category'],
          'description': res['description'],
          'quantity': res['quantity'],
          'lines': res['lines'],
          'total': res['total'],
          'customerPhone': res['customerPhone'],
          'customerEmail': res['customerEmail'],
          'customerAddress': res['customerAddress'],
          'deliveryAddress': res['deliveryAddress'],
          'separateDelivery': res['separateDelivery'],
          'deliveryCustomerName': res['deliveryCustomerName'],
          'deliveryLine1': res['deliveryLine1'],
          'deliveryLine2': res['deliveryLine2'],
          'deliveryContact': res['deliveryContact'],
          'deliveryContact2': res['deliveryContact2'],
          'payMode': res['payMode'],
          'vatMode': res['vatMode'],
          'specs': res['specs'],
          'note': res['note'],
        });
        _msg('Quotation request submitted for $selectedCustomer');
        setState(() => tab = 2);
        await refresh();
      } catch (e) {
        _msg('Failed to submit quote request: $e');
      }
    }
  }

  Future<void> _checkout() async {
    final selectedCustomerId = customerId;
    final selectedCustomer = selectedCustomerName;
    final selected = items.where((x) => (cart['${x['key']}'] ?? 0) > 0).toList();
    if (selected.isEmpty) return;

    final order = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: widget.isDark ? const Color(0xFF131A17) : const Color(0xFFF8FAF7),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => PartnerOrderCheckout(
        api: widget.api,
        isDark: widget.isDark,
        customerName: selectedCustomer,
        items: selected,
        quantities: Map<String, int>.from(cart),
        customerData: customers.firstWhere((c) => '${c['id']}' == selectedCustomerId, orElse: () => <String, dynamic>{}),
      ),
    );

    if (!mounted || order == null) return;
    if (selectedCustomerId != customerId) {
      _msg('Selected customer changed. Review your order again.');
      return;
    }

    try {
      await widget.api.call('submit_order', {
        'customerId': selectedCustomerId,
        ...order,
      });
      if (!mounted) return;
      _msg('Sales Order submitted successfully for $selectedCustomer');
      setState(() => tab = 1);
      await refresh();
    } catch (e) {
      _msg('Order submission failed: $e');
    }
  }

  Widget _empty(String text, IconData icon) => Container(
    padding: const EdgeInsets.all(28),
    decoration: BoxDecoration(
      color: widget.isDark ? const Color(0xFF161F1C) : Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: widget.isDark ? const Color(0xFF26352F) : const Color(0xFFE5ECE6)),
    ),
    child: Column(children: [
      Icon(icon, size: 40, color: (widget.isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: .5)),
      const SizedBox(height: 10),
      Text(text, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.grey)),
    ]),
  );

  Widget _detailLine(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11, fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
      Divider(height: 14, color: widget.isDark ? const Color(0xFF23302B) : const Color(0xFFE7EBE7)),
    ]),
  );

  void _msg(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
    }
  }
}

// -------------------------------------------------------------
// New Quotation Request Sheet with Category Tabs (Label, Device, General)
// -------------------------------------------------------------
// V8.7 Desktop Identical Branch Quotation Request Desk (Responsive)
// -------------------------------------------------------------
class BranchQuotationRequestDeskSheet extends StatefulWidget {
  final String customerName;
  final String initialPhone;
  final String initialEmail;
  final String initialAddress;
  final List<dynamic> existingItems;
  final bool isDark;
  final bool isAdmin;
  final List<Map<String, dynamic>> priceCategories;
  final List<Map<String, dynamic>> devices;
  final List<Map<String, dynamic>> supplies;
  final Map<String, dynamic> pricing;
  final List<String> customerPriceCategoryIds;
  final Map<String, dynamic>? userProfile;

  const BranchQuotationRequestDeskSheet({
    super.key,
    required this.customerName,
    this.initialPhone = '',
    this.initialEmail = '',
    this.initialAddress = '',
    this.existingItems = const [],
    required this.isDark,
    this.isAdmin = false,
    this.priceCategories = const [],
    this.devices = const [],
    this.supplies = const [],
    this.pricing = const {},
    this.customerPriceCategoryIds = const [],
    this.userProfile,
  });

  @override
  State<BranchQuotationRequestDeskSheet> createState() => _BranchQuotationRequestDeskSheetState();
}

class _BranchQuotationRequestDeskSheetState extends State<BranchQuotationRequestDeskSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  // Quotation Request Cart (Parity with bpCart in 03-branch-portal.js)
  final List<Map<String, dynamic>> bpCart = [];
  bool isCartExpanded = false;

  // Label Calculator inputs (Live 100% SPGS pricing formulas)
  String labelMaterial = 'DT ECO';
  final labelWidth = TextEditingController(text: '38');
  final labelHeight = TextEditingController(text: '25');
  int labelUps = 1;
  final labelPcs = TextEditingController(text: '1000');
  final labelQty = TextEditingController(text: '10');
  String selectedTierId = 'margin30';
  final labelRemarks = TextEditingController();

  bool _catAppliesTo(Map<String, dynamic> c, String kind) {
    final raw = c['appliesTo'];
    if (raw is List && raw.isNotEmpty) {
      return raw.map((e) => '$e'.toLowerCase()).contains(kind.toLowerCase());
    }
    return kind == 'label';
  }

  List<Map<String, dynamic>> get allowedTiers {
    final source = widget.priceCategories.isNotEmpty
        ? widget.priceCategories
        : (widget.isAdmin ? _defaultTiers : <Map<String, dynamic>>[]);
    var list = source.where((c) => _catAppliesTo(c, 'label')).toList();
    if (widget.customerPriceCategoryIds.isNotEmpty) {
      final custSet = widget.customerPriceCategoryIds.toSet();
      list = list.where((c) => custSet.contains('${c['id']}')).toList();
    }
    return list;
  }

  List<Map<String, dynamic>> _allowedItemTiers(String kind, Map<String, dynamic> item) {
    final source = widget.priceCategories;
    final itemCatIds = (item['categoryIds'] is List)
        ? (item['categoryIds'] as List).map((e) => '$e').where((e) => e.isNotEmpty).toSet()
        : <String>{};
    return source.where((c) {
      if (!_catAppliesTo(c, kind)) return false;
      if (itemCatIds.isNotEmpty && !itemCatIds.contains('${c['id']}')) return false;
      return true;
    }).toList();
  }

  List<Map<String, dynamic>> get allowedDevices {
    if (widget.devices.isNotEmpty) return widget.devices;
    return _defaultHardwareDevices;
  }

  List<Map<String, dynamic>> get allowedSupplies {
    if (widget.supplies.isNotEmpty) return widget.supplies;
    return _defaultSupplies;
  }

  static const List<Map<String, dynamic>> _defaultHardwareDevices = [
    {
      'id': 'dev_tsc_te244',
      'name': 'TSC TE244 Desktop Barcode Printer',
      'brand': 'TSC',
      'model': 'TE-244 (203 DPI • USB)',
      'warranty': '1 Year Company Warranty',
      'price': 72000.0,
      'cost': 58000.0,
      'isScanner': false,
    },
    {
      'id': 'dev_tsc_ttp244',
      'name': 'TSC TTP-244 Pro Barcode Printer',
      'brand': 'TSC',
      'model': 'TTP-244 Pro (Dual Motor • Heavy Duty)',
      'warranty': '1 Year Company Warranty',
      'price': 85000.0,
      'cost': 68000.0,
      'isScanner': false,
    },
    {
      'id': 'dev_argox_cp2140',
      'name': 'Argox CP-2140 Barcode Label Printer',
      'brand': 'Argox',
      'model': 'CP-2140 (Compact Thermal Transfer)',
      'warranty': '1 Year Warranty',
      'price': 78000.0,
      'cost': 62000.0,
      'isScanner': false,
    },
    {
      'id': 'dev_honeywell_1250g',
      'name': 'Honeywell Voyager 1250g Laser Scanner',
      'brand': 'Honeywell',
      'model': 'Voyager 1250g (Single-Line Laser with Stand)',
      'warranty': '1 Year Warranty',
      'price': 26000.0,
      'cost': 19500.0,
      'isScanner': true,
    },
    {
      'id': 'dev_sc_2d_scanner',
      'name': 'SoftCreation 2D Handheld QR/Barcode Scanner',
      'brand': 'SoftCreation',
      'model': 'SC-2D-USB (High Speed CMOS Sensor)',
      'warranty': '1 Year Warranty',
      'price': 22500.0,
      'cost': 16000.0,
      'isScanner': true,
    },
  ];

  static const List<Map<String, dynamic>> _defaultSupplies = [
    {
      'id': 'sup_wax_110_300',
      'name': 'Thermal Transfer Ribbon - Premium Wax',
      'type': 'ribbon',
      'size': '110mm x 300m',
      'material': 'Premium Wax / Black',
      'unit': 'Rolls',
      'price': 2450.0,
      'cost': 1750.0,
    },
    {
      'id': 'sup_waxresin_110_300',
      'name': 'Thermal Transfer Ribbon - Wax-Resin',
      'type': 'ribbon',
      'size': '110mm x 300m',
      'material': 'Wax-Resin / Scratch Resistant Black',
      'unit': 'Rolls',
      'price': 3850.0,
      'cost': 2800.0,
    },
    {
      'id': 'sup_resin_110_300',
      'name': 'Thermal Transfer Ribbon - Pure Resin',
      'type': 'ribbon',
      'size': '110mm x 300m',
      'material': 'Pure Resin / Chemical Resistant Black',
      'unit': 'Rolls',
      'price': 5600.0,
      'cost': 4100.0,
    },
    {
      'id': 'sup_pos_80_80',
      'name': 'Thermal POS Receipt Paper Roll 80x80',
      'type': 'paper',
      'size': '80mm x 80mm',
      'material': 'Thermal Paper / Top Coated 55gsm',
      'unit': 'Rolls',
      'price': 280.0,
      'cost': 195.0,
    },
    {
      'id': 'sup_pos_57_40',
      'name': 'Thermal POS Receipt Paper Roll 57x40',
      'type': 'paper',
      'size': '57mm x 40mm',
      'material': 'Thermal Paper / Standard 55gsm',
      'unit': 'Rolls',
      'price': 120.0,
      'cost': 85.0,
    },
  ];

  final Map<String, String> selectedDeviceTierIds = {};
  final Map<String, String> selectedSupplyTierIds = {};

  double _amount(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0.0;

  Map<String, dynamic>? _chosenItemTier(String kind, Map<String, dynamic> item) {
    final tiers = _allowedItemTiers(kind, item);
    if (tiers.isEmpty) return null;
    final itemId = '${item['id'] ?? ''}';
    final selId = kind == 'device' ? selectedDeviceTierIds[itemId] : selectedSupplyTierIds[itemId];
    return tiers.firstWhere(
      (t) => '${t['id']}' == selId,
      orElse: () => tiers.first,
    );
  }

  double _priceWithTier(Map<String, dynamic> item, Map<String, dynamic>? tier) {
    if (tier != null && item['tierPrices'] is Map) {
      final tiers = Map<String, dynamic>.from(item['tierPrices'] as Map);
      final tierId = '${tier['id'] ?? ''}'.trim();
      final overrideVal = _amount(tiers[tierId]);
      if (overrideVal > 0) {
        return (overrideVal * 100).roundToDouble() / 100;
      }
    }
    final cost = _amount(item['cost']);
    final basePrice = _amount(item['price']);
    if (cost > 0 && tier != null) {
      final factor = _amount(tier['factor']);
      final margin = _amount(tier['margin']);
      final effectiveFactor = factor > 0 ? factor : (margin < 100 ? 1 / (1 - margin / 100) : 1.0);
      return ((cost * effectiveFactor) * 100).roundToDouble() / 100;
    }
    final resolved = basePrice > 0 ? basePrice : cost;
    return (resolved * 100).roundToDouble() / 100;
  }

  double _calcDevicePrice(Map<String, dynamic> dev) {
    return _priceWithTier(dev, _chosenItemTier('device', dev));
  }

  double _calcSupplyPrice(Map<String, dynamic> sup) {
    return _priceWithTier(sup, _chosenItemTier('product', sup));
  }

  Color _parseColor(dynamic val, [Color fallback = const Color(0xFF167B65)]) {
    if (val is Color) return val;
    if (val is int) return Color(val);
    if (val is String) {
      String hex = val.replaceAll('#', '').trim();
      if (hex.length == 6) hex = 'FF$hex';
      final n = int.tryParse(hex, radix: 16);
      if (n != null) return Color(n);
    }
    return fallback;
  }

  String _cleanCategoryName(String raw) {
    if (widget.isAdmin) return raw;
    String clean = raw
        .replaceAll(RegExp(r'\s*\(\s*\d+(\.\d+)?\s*%\s*(margin)?\s*\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[\s*\d+(\.\d+)?\s*%\s*(margin)?\s*\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'(\s*[•·\-–/|:]\s*)?\d+(\.\d+)?\s*%\s*(margin)?', caseSensitive: false), '')
        .replaceAll(RegExp(r'^(margin|approved margin)\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*(margin|approved margin)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\(\s*\)'), '')
        .replaceAll(RegExp(r'\s*\[\s*\]'), '')
        .replaceAll(RegExp(r'[\s•·\-–/|:]+$'), '')
        .trim();
    if (clean.isEmpty || clean.toLowerCase() == 'margin') {
      return 'Approved Price';
    }
    return clean;
  }

  // Custom Spec inputs
  final customDesc = TextEditingController();
  final customCategory = TextEditingController(text: 'Custom Item');
  final customQty = TextEditingController(text: '1');
  final customUnit = TextEditingController(text: 'Units');
  final customPrice = TextEditingController(text: '0');
  final customNotes = TextEditingController();

  // Customer & Delivery profile
  late final TextEditingController custName;
  late final TextEditingController custPhone;
  late final TextEditingController custEmail;
  late final TextEditingController custAddress;
  String payMode = 'Credit';
  String vatMode = 'none';
  final reqNote = TextEditingController();
  final deliveryAddress = TextEditingController();

  // Separate delivery toggle & fields (100% desktop SPGS parity)
  bool separateDelivery = false;
  final deliveryName = TextEditingController();
  final deliveryLine1 = TextEditingController();
  final deliveryLine2 = TextEditingController();
  final deliveryContact1 = TextEditingController();
  final deliveryContact2 = TextEditingController();

  // Quantities for Hardware, Supplies, and Repeat items
  final Map<String, int> hardwareQuantities = {};
  final Map<String, int> supplyQuantities = {};
  final Map<String, int> repeatQuantities = {};

  // Selection state for Hardware, Supplies, and Repeat items
  String? selectedDeviceId;
  String? selectedSupplyId;
  int selectedRepeatIndex = 0;

  // Brylix ERP Live Stock Check state
  static const String _erpStockEndpoint = 'https://qyxgamverzdmhtvezbft.supabase.co/functions/v1/erp-stock-search';
  static const String _erpAnonKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InF5eGdhbXZlcnpkbWh0dmV6YmZ0Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3Njc4NjUwMDgsImV4cCI6MjA4MzQ0MTAwOH0.HQhMiD8DwMHMoHj0JtVIXCXhJArfiNnwMfz3a8Z5jyk';
  Timer? _erpDebounce;
  bool _labelErpLoading = false;
  double? _labelErpStockQty;
  String? _labelErpMatchName;
  String _lastErpQueryKey = '';

  Future<Map<String, dynamic>?> _queryBrylixErpStock(String query) async {
    final q = query.trim();
    if (q.isEmpty) return null;
    try {
      final res = await http
          .post(
            Uri.parse(_erpStockEndpoint),
            headers: const {
              'Content-Type': 'application/json',
              'apikey': _erpAnonKey,
              'Authorization': 'Bearer $_erpAnonKey',
            },
            body: jsonEncode({'q': q, 'branch_id': 2}),
          )
          .timeout(const Duration(seconds: 7));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = (decoded is Map && decoded['data'] is List) ? decoded['data'] as List : const [];
        if (list.isEmpty) return {'qty': 0.0, 'name': ''};
        double bestQty = 0.0;
        String bestName = '';
        for (final row in list) {
          if (row is Map) {
            final sq = double.tryParse('${row['stock_quantity'] ?? 0}') ?? 0.0;
            if (sq > bestQty || bestName.isEmpty) {
              bestQty = sq;
              bestName = '${row['name'] ?? ''}'.trim();
            }
          }
        }
        return {'qty': bestQty, 'name': bestName};
      }
    } catch (_) {}
    return null;
  }

  void _scheduleLabelErpCheck() {
    _erpDebounce?.cancel();
    _erpDebounce = Timer(const Duration(milliseconds: 550), () {
      _checkLabelErpStock();
    });
  }

  Future<void> _checkLabelErpStock() async {
    final w = (double.tryParse(labelWidth.text.trim()) ?? 38.0);
    final h = (double.tryParse(labelHeight.text.trim()) ?? 25.0);
    final wStr = w.truncateToDouble() == w ? '${w.toInt()}' : '$w';
    final hStr = h.truncateToDouble() == h ? '${h.toInt()}' : '$h';
    final queryKey = '${wStr}x$hStr|$labelMaterial|${labelUps}UP';
    if (queryKey == _lastErpQueryKey && _labelErpStockQty != null) return;
    _lastErpQueryKey = queryKey;
    if (mounted) setState(() => _labelErpLoading = true);
    var hit = await _queryBrylixErpStock('${wStr}x$hStr $labelMaterial');
    if (hit == null || ((hit['qty'] as double?) ?? 0) <= 0 && (hit['name'] as String? ?? '').isEmpty) {
      hit = await _queryBrylixErpStock('${wStr}x$hStr');
    }
    if (!mounted) return;
    setState(() {
      _labelErpLoading = false;
      _labelErpStockQty = (hit?['qty'] as double?) ?? 0.0;
      _labelErpMatchName = (hit?['name'] as String?) ?? '';
    });
  }

  Future<void> _checkCartItemErpStock(Map<String, dynamic> cartItem) async {
    final desc = '${cartItem['desc'] ?? ''}'.trim();
    final size = '${cartItem['size'] ?? ''}'.trim();
    final mat = '${cartItem['material'] ?? ''}'.trim();
    String q = '';
    if (cartItem['kind'] == 'label') {
      final cleanSize = size.replaceAll('mm', '').replaceAll(' ', '');
      q = '$cleanSize $mat'.trim();
    } else {
      q = '$desc $size'.trim();
    }
    if (q.isEmpty) return;
    var hit = await _queryBrylixErpStock(q);
    if ((hit == null || ((hit['qty'] as double?) ?? 0) <= 0 && (hit['name'] as String? ?? '').isEmpty) && cartItem['kind'] == 'label') {
      final cleanSize = size.replaceAll('mm', '').replaceAll(' ', '');
      hit = await _queryBrylixErpStock(cleanSize);
    }
    if (!mounted) return;
    setState(() {
      cartItem['erpStockQty'] = (hit?['qty'] as double?) ?? 0.0;
      cartItem['erpStockName'] = (hit?['name'] as String?) ?? '';
      cartItem['erpChecked'] = true;
    });
  }

  static const Map<String, double> _materialRates = {
    'TT': 148.0,
    'ELP HYBRID': 176.0,
    'PVC': 215.0,
    'DT ECO': 128.0,
    'HIGHSTICK': 148.0,
  };

  static const List<Map<String, dynamic>> _defaultTiers = [
    {'id': 'margin30', 'name': '30% Margin', 'margin': 30.0, 'base': 'full', 'factor': 1.4286, 'color': Color(0xFF167B65)},
    {'id': 'margin20', 'name': '20% Margin', 'margin': 20.0, 'base': 'full', 'factor': 1.2500, 'color': Color(0xFF23869A)},
    {'id': 'margin15', 'name': '15% Margin', 'margin': 15.0, 'base': 'full', 'factor': 1.1765, 'color': Color(0xFF486CC9)},
    {'id': 'margin10', 'name': '10% Margin', 'margin': 10.0, 'base': 'full', 'factor': 1.1111, 'color': Color(0xFF8652B9)},
    {'id': 'distributor', 'name': 'Distributor', 'margin': 50.0, 'base': 'full', 'factor': 2.0000, 'color': Color(0xFFB66A20)},
    {'id': 'wayamba', 'name': 'Wayamba', 'margin': 40.0, 'base': 'full', 'factor': 1.6667, 'color': Color(0xFFC45173)},
    {'id': 'special', 'name': 'SPECIAL', 'margin': 30.0, 'base': 'full', 'factor': 1.4286, 'color': Color(0xFFD97706)},
    {'id': 'end', 'name': 'END USER', 'margin': 59.59, 'base': 'scale', 'factor': 2.4745, 'color': Color(0xFF059669)},
    {'id': 'scale', 'name': 'SCALE', 'margin': 11.16, 'base': 'scale', 'factor': 1.1256, 'color': Color(0xFF6366F1)},
  ];



  String get _profileName {
    final u = widget.userProfile;
    final raw = '${u?['display'] ?? u?['name'] ?? u?['username'] ?? ''}'.trim();
    if (raw.isNotEmpty) return raw;
    final c = custName.text.trim();
    return c.isNotEmpty ? c : widget.customerName.trim();
  }

  String get _profilePhone {
    final u = widget.userProfile;
    final raw = '${u?['phone'] ?? u?['contact'] ?? u?['mobile'] ?? ''}'.trim();
    if (raw.isNotEmpty) return raw;
    final c = custPhone.text.trim();
    return c.isNotEmpty ? c : widget.initialPhone.trim();
  }

  String get _profileAddress {
    final u = widget.userProfile;
    final raw = '${u?['address'] ?? u?['delivery'] ?? u?['deliveryAddress'] ?? ''}'.trim();
    if (raw.isNotEmpty) return raw;
    final c = custAddress.text.trim();
    if (c.isNotEmpty) return c;
    final d = deliveryAddress.text.trim();
    return d.isNotEmpty ? d : widget.initialAddress.trim();
  }

  @override
  void initState() {
    super.initState();
    // 6 Tabs: Labels, Hardware, Supplies, Repeat, Custom, Delivery
    _tabCtrl = TabController(length: 6, vsync: this);
    final tiers = allowedTiers;
    if (tiers.isNotEmpty && !tiers.any((t) => t['id'] == selectedTierId)) {
      selectedTierId = tiers.first['id'] as String;
    }
    final devs = allowedDevices;
    if (devs.isNotEmpty) {
      selectedDeviceId = '${devs.first['id']}';
    }
    final sups = allowedSupplies;
    if (sups.isNotEmpty) {
      selectedSupplyId = '${sups.first['id']}';
    }
    final u = widget.userProfile;
    final uName = '${u?['display'] ?? u?['name'] ?? u?['username'] ?? ''}'.trim();
    final uPhone = '${u?['phone'] ?? u?['contact'] ?? u?['mobile'] ?? ''}'.trim();
    final uAddr = '${u?['address'] ?? u?['delivery'] ?? u?['deliveryAddress'] ?? ''}'.trim();
    final uEmail = '${u?['email'] ?? ''}'.trim();
    custName = TextEditingController(text: widget.customerName.trim().isNotEmpty ? widget.customerName : uName);
    custPhone = TextEditingController(text: widget.initialPhone.trim().isNotEmpty ? widget.initialPhone : uPhone);
    custEmail = TextEditingController(text: widget.initialEmail.trim().isNotEmpty ? widget.initialEmail : uEmail);
    final resolvedInitAddr = widget.initialAddress.trim().isNotEmpty ? widget.initialAddress : uAddr;
    custAddress = TextEditingController(text: resolvedInitAddr);
    deliveryAddress.text = resolvedInitAddr;
    deliveryName.text = '';
    deliveryLine1.text = '';
    deliveryLine2.text = '';
    deliveryContact1.text = '';
    deliveryContact2.text = '';

    // Listen to changes to auto-update calculations & Brylix ERP stock
    labelWidth.addListener(() {
      setState(() {});
      _scheduleLabelErpCheck();
    });
    labelHeight.addListener(() {
      setState(() {});
      _scheduleLabelErpCheck();
    });
    labelPcs.addListener(() => setState(() {}));
    labelQty.addListener(() => setState(() {}));
    _scheduleLabelErpCheck();
  }

  @override
  void dispose() {
    _erpDebounce?.cancel();
    _tabCtrl.dispose();
    labelWidth.dispose();
    labelHeight.dispose();
    labelPcs.dispose();
    labelQty.dispose();
    labelRemarks.dispose();
    customDesc.dispose();
    customCategory.dispose();
    customQty.dispose();
    customUnit.dispose();
    customPrice.dispose();
    customNotes.dispose();
    custName.dispose();
    custPhone.dispose();
    custEmail.dispose();
    custAddress.dispose();
    reqNote.dispose();
    deliveryAddress.dispose();
    deliveryName.dispose();
    deliveryLine1.dispose();
    deliveryLine2.dispose();
    deliveryContact1.dispose();
    deliveryContact2.dispose();
    super.dispose();
  }

  double _calculatePriceForTier(Map<String, dynamic> tier) {
    final w = double.tryParse(labelWidth.text.trim()) ?? 38.0;
    final h = double.tryParse(labelHeight.text.trim()) ?? 25.0;
    final ups = labelUps;
    final pcs = int.tryParse(labelPcs.text.trim()) ?? 1000;
    if (w <= 0 || h <= 0 || ups <= 0 || pcs <= 0) return 0.0;

    final p = widget.pricing;
    final ratesRaw = p['materialRates'];
    final matRate = (ratesRaw is Map && ratesRaw[labelMaterial] != null)
        ? _amount(ratesRaw[labelMaterial])
        : (_materialRates[labelMaterial] ?? 128.0);
    final strappingRoll = p['strappingRoll'] != null ? _amount(p['strappingRoll']) : 350.0;
    final stretchFilm = p['stretchFilm'] != null ? _amount(p['stretchFilm']) : 700.0;
    final core = p['core'] != null ? _amount(p['core']) : 0.1;
    final service = p['service'] != null ? _amount(p['service']) : 42.0;
    final scaleService = p['scaleService'] != null ? _amount(p['scaleService']) : 19.46;

    final pw = (w * ups) + 3.0 + (ups - 1.0);
    final area = (pcs / ups) * (h + 2.75) * pw / 1000000.0;
    final mat = matRate * area;
    final pack = (strappingRoll / 150.0 * 35.0 / 100.0) + (stretchFilm / 30000.0 * 35.0);
    final full = mat + core + pack + (service * area);
    final scale = mat + core + pack + (scaleService * area);
    final basePrice = '${tier['base']}'.toLowerCase() == 'scale' ? scale : full;
    final factor = (tier['factor'] is num)
        ? (tier['factor'] as num).toDouble()
        : double.tryParse('${tier['factor']}') ?? 1.4286;
    return basePrice * factor;
  }

  double get cartTotal =>
      bpCart.fold(0.0, (s, l) => s + ((l['qty'] as num?)?.toDouble() ?? 1.0) * ((l['price'] as num?)?.toDouble() ?? 0.0));

  void _addLabelToCart() {
    if (allowedTiers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No approved label price category is assigned to your user account.')),
      );
      return;
    }
    final w = double.tryParse(labelWidth.text.trim()) ?? 38.0;
    final h = double.tryParse(labelHeight.text.trim()) ?? 25.0;
    final pcs = int.tryParse(labelPcs.text.trim()) ?? 1000;
    final qty = int.tryParse(labelQty.text.trim()) ?? 1;
    final tier = allowedTiers.firstWhere((t) => t['id'] == selectedTierId, orElse: () => allowedTiers.first);
    final unitPrice = _calculatePriceForTier(tier);
    final rawTierName = '${tier['name'] ?? 'Approved Price'}';
    final tierDisplayName = _cleanCategoryName(rawTierName);

    final itemMap = <String, dynamic>{
      'kind': 'label',
      'itemId': '',
      'desc': 'ELP',
      'size': '${w.toStringAsFixed(w.truncateToDouble() == w ? 0 : 1)}mm x ${h.toStringAsFixed(h.truncateToDouble() == h ? 0 : 1)}mm',
      'material': labelMaterial,
      'layout': '${labelUps}UP',
      'pcs': pcs,
      'qty': qty,
      'unit': 'Rolls',
      'price': unitPrice,
      'priceTier': widget.isAdmin ? rawTierName : tierDisplayName,
      if (_labelErpStockQty != null) 'erpStockQty': _labelErpStockQty,
      if (_labelErpMatchName != null) 'erpStockName': _labelErpMatchName,
      'erpChecked': _labelErpStockQty != null,
      'specs': {
        'material': labelMaterial,
        'width': w,
        'height': h,
        'ups': labelUps,
        'pcsPerRoll': pcs,
        'core': '25 mm (1")', // Standard default barcode core
        'remarks': labelRemarks.text.trim(),
      },
    };
    setState(() {
      bpCart.add(itemMap);
      isCartExpanded = true;
    });
    if (_labelErpStockQty == null) {
      _checkCartItemErpStock(itemMap);
    }

    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added ${w.toInt()}x${h.toInt()}mm label ($tierDisplayName) to cart'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addDeviceToCart(Map<String, dynamic> dev) {
    final chosenTier = _chosenItemTier('device', dev);
    if (!widget.isAdmin && chosenTier == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No approved price category assigned for this hardware item.')),
      );
      return;
    }
    final id = '${dev['id'] ?? ''}';
    final qty = hardwareQuantities[id] ?? 1;
    final price = _priceWithTier(dev, chosenTier);
    final image = '${dev['image'] ?? dev['img'] ?? dev['imageUrl'] ?? ''}'.trim();
    final tierName = chosenTier != null ? _cleanCategoryName('${chosenTier['name'] ?? 'Approved Price'}') : 'Base Price';

    final devItem = <String, dynamic>{
      'kind': 'device',
      'itemId': id,
      'desc': dev['name'] ?? 'Device',
      'size': dev['model'] ?? '',
      'material': dev['brand'] ?? '',
      'layout': dev['warranty'] ?? '1 Year Warranty',
      'pcs': '',
      'qty': qty,
      'unit': 'Units',
      'price': price,
      'priceTier': tierName,
      if (image.isNotEmpty) 'image': image,
    };
    setState(() {
      bpCart.add(devItem);
      isCartExpanded = true;
    });
    _checkCartItemErpStock(devItem);

    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added ${dev['name']} ($qty units) to cart'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addSupplyToCart(Map<String, dynamic> sup) {
    final chosenTier = _chosenItemTier('product', sup);
    if (!widget.isAdmin && chosenTier == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No approved price category assigned for this supply item.')),
      );
      return;
    }
    final id = '${sup['id'] ?? ''}';
    final qty = supplyQuantities[id] ?? 1;
    final price = _priceWithTier(sup, chosenTier);
    final tierName = chosenTier != null ? _cleanCategoryName('${chosenTier['name'] ?? 'Approved Price'}') : 'Base Price';

    final supItem = <String, dynamic>{
      'kind': 'product',
      'itemId': id,
      'desc': sup['name'],
      'size': sup['size'] ?? '',
      'material': sup['material'] ?? '',
      'layout': '',
      'pcs': '',
      'qty': qty,
      'unit': sup['unit'] ?? 'Rolls',
      'price': price,
      'priceTier': tierName,
    };
    setState(() {
      bpCart.add(supItem);
      isCartExpanded = true;
    });
    _checkCartItemErpStock(supItem);

    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added ${sup['name']} ($qty ${sup['unit']}) to cart'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addRepeatItemToCart(dynamic item, int qty) {
    final desc = '${item['desc'] ?? item['name'] ?? 'ELP'}';
    final size = '${item['size'] ?? ''}';
    final mat = '${item['material'] ?? ''}';
    final layout = '${item['layout'] ?? ''}';
    final pcs = item['pcs'] ?? '';
    final unit = '${item['unit'] ?? 'Rolls'}';
    final price = (item['price'] as num?)?.toDouble() ?? 0.0;
    final piRef = '${item['sourcePISerial'] ?? item['sourceQuoteSerial'] ?? 'PI Locked'}';

    setState(() {
      bpCart.add({
        'kind': item['kind'] ?? 'label',
        'itemId': item['itemId'] ?? '',
        'desc': desc,
        'size': size,
        'material': mat,
        'layout': layout,
        'pcs': pcs,
        'qty': qty,
        'unit': unit,
        'price': price,
        'priceTier': 'Previously Quoted ($piRef)',
      });
      isCartExpanded = true;
    });

    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added $desc ($qty $unit) to cart'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addCustomToCart() {
    final desc = customDesc.text.trim();
    if (desc.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter an item description'), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    final qty = int.tryParse(customQty.text.trim()) ?? 1;
    final price = double.tryParse(customPrice.text.trim()) ?? 0.0;

    setState(() {
      bpCart.add({
        'kind': 'custom',
        'itemId': '',
        'desc': desc,
        'size': '',
        'material': customCategory.text.trim(),
        'layout': '',
        'pcs': '',
        'qty': qty,
        'unit': customUnit.text.trim(),
        'price': price,
        'priceTier': 'Custom Request',
        'notes': customNotes.text.trim(),
      });
      isCartExpanded = true;
      customDesc.clear();
      customNotes.clear();
    });

    HapticFeedback.lightImpact();
  }

  void _removeCartItem(int index) {
    setState(() => bpCart.removeAt(index));
    HapticFeedback.lightImpact();
  }

  void _clearCart() {
    setState(() {
      bpCart.clear();
      isCartExpanded = false;
    });
    HapticFeedback.lightImpact();
  }

  void _submit() {
    if (bpCart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least one item to the request cart'), behavior: SnackBarBehavior.floating),
      );
      return;
    }

    final cName = custName.text.trim();
    final cPhone = custPhone.text.trim();
    final cEmail = custEmail.text.trim();

    if (cName.isEmpty || (cPhone.isEmpty && cEmail.isEmpty)) {
      _tabCtrl.animateTo(5);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Customer name and contact phone or email are required in Delivery tab'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (separateDelivery) {
      if (deliveryLine1.text.trim().isEmpty || deliveryLine2.text.trim().isEmpty || deliveryContact1.text.trim().isEmpty) {
        _tabCtrl.animateTo(5);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Address Line 1, Line 2, and Contact 1 are required for separate delivery'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }

    final total = cartTotal;
    final totalQty = bpCart.fold<int>(0, (s, l) => s + ((l['qty'] as num?)?.toInt() ?? 1));
    final descSummary = bpCart.map((l) => '${l['desc']} ${l['size']}'.trim()).join(', ');

    final effectiveCustomerAddress = separateDelivery
        ? custAddress.text.trim()
        : (_profileAddress.isNotEmpty ? _profileAddress : custAddress.text.trim());
    final effectiveDeliveryAddress = separateDelivery
        ? (deliveryAddress.text.trim().isNotEmpty ? deliveryAddress.text.trim() : custAddress.text.trim())
        : (_profileAddress.isNotEmpty
            ? _profileAddress
            : (deliveryAddress.text.trim().isNotEmpty ? deliveryAddress.text.trim() : custAddress.text.trim()));

    Navigator.pop(context, {
      'customerName': cName,
      'customerPhone': cPhone.isNotEmpty ? cPhone : _profilePhone,
      'customerEmail': cEmail,
      'customerAddress': effectiveCustomerAddress,
      'deliveryAddress': effectiveDeliveryAddress,
      'separateDelivery': separateDelivery,
      'deliveryCustomerName': separateDelivery ? deliveryName.text.trim() : '',
      'deliveryLine1': separateDelivery ? deliveryLine1.text.trim() : '',
      'deliveryLine2': separateDelivery ? deliveryLine2.text.trim() : '',
      'deliveryContact': separateDelivery ? deliveryContact1.text.trim() : '',
      'deliveryContact2': separateDelivery ? deliveryContact2.text.trim() : '',
      'payMode': payMode,
      'vatMode': vatMode,
      'note': reqNote.text.trim(),
      'category': bpCart.first['kind'] == 'device' ? 'Device / Hardware' : 'Approved Selling Prices',
      'description': descSummary,
      'quantity': totalQty,
      'lines': bpCart,
      'total': total,
      'specs': {
        'itemsCount': bpCart.length,
        'cart': bpCart,
      },
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final total = cartTotal;

    return SafeArea(
      child: Container(
        height: MediaQuery.of(context).size.height * 0.94,
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 44,
              height: 5,
              decoration: BoxDecoration(color: Colors.grey.withValues(alpha: .35), borderRadius: BorderRadius.circular(10)),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark ? const [Color(0xFF0F5752), Color(0xFF073B4C)] : const [Color(0xFFE0F3EC), Color(0xFFC7EBDD)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.request_quote_rounded, color: isDark ? const Color(0xFF26C4AF) : sea, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    'Branch Quotation Request Desk',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: isDark ? Colors.white : ink,
                      letterSpacing: -0.3,
                    ),
                  ),
                  Text(
                    '100% SPGS Parity • ${widget.customerName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isDark ? const Color(0xFF26C4AF) : sea,
                    ),
                  ),
                ]),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
                visualDensity: VisualDensity.compact,
              ),
            ]),
          ),

          // Modern Cart Tray (expandable)
          if (bpCart.isNotEmpty) _buildCartTray(isDark, total),

          // Responsive Segmented TabBar (6 Tabs)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1B2421) : const Color(0xFFEDF4F0),
              borderRadius: BorderRadius.circular(14),
            ),
            child: TabBar(
              controller: _tabCtrl,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: isDark ? const Color(0xFF233B33) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2)),
                ],
              ),
              labelColor: isDark ? const Color(0xFF26C4AF) : sea,
              unselectedLabelColor: isDark ? const Color(0xFF8E9E97) : const Color(0xFF6B7A73),
              labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
              labelPadding: const EdgeInsets.symmetric(horizontal: 14),
              tabs: [
                const Tab(icon: Icon(Icons.calculate_outlined, size: 17), text: 'Labels'),
                const Tab(icon: Icon(Icons.print_outlined, size: 17), text: 'Hardware'),
                const Tab(icon: Icon(Icons.layers_outlined, size: 17), text: 'Supplies'),
                Tab(
                  icon: const Icon(Icons.history_rounded, size: 17),
                  text: 'Repeat (${widget.existingItems.length})',
                ),
                const Tab(icon: Icon(Icons.tune_rounded, size: 17), text: 'Custom'),
                const Tab(icon: Icon(Icons.local_shipping_outlined, size: 17), text: 'Delivery'),
              ],
            ),
          ),

          // Main View Tabs
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildLabelCalculatorTab(isDark),
                _buildHardwareTab(isDark),
                _buildSuppliesTab(isDark),
                _buildRepeatItemsTab(isDark),
                _buildCustomSpecTab(isDark),
                _buildDeliveryTab(isDark),
              ],
            ),
          ),

          // Bottom Action Bar with Quick Delivery Summary Strip
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF131A17) : Colors.white,
              border: Border(top: BorderSide(color: isDark ? const Color(0xFF232F2A) : const Color(0xFFE5EDE8))),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Quick Delivery Strip (Tap to view/edit delivery)
                InkWell(
                  onTap: () => _tabCtrl.animateTo(5),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                    child: Row(children: [
                      Icon(Icons.local_shipping_outlined, size: 14, color: isDark ? const Color(0xFF26C4AF) : sea),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Deliver to: ${custName.text.isEmpty ? widget.customerName : custName.text} • $payMode • ${vatMode == 'vat18' ? 'VAT 18%' : 'No VAT'}${separateDelivery ? ' • Separate Delivery' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isDark ? const Color(0xFF90A39B) : const Color(0xFF5F6E66),
                          ),
                        ),
                      ),
                      Text(
                        'Edit',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: isDark ? const Color(0xFF26C4AF) : sea,
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 15, color: isDark ? const Color(0xFF26C4AF) : sea),
                    ]),
                  ),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF167B65),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        elevation: 2,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: Text(
                        bpCart.isEmpty
                            ? 'Send Quotation Request'
                            : 'Send Request (${bpCart.length} • LKR ${money.format(total)})',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                      ),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  // -----------------------------------------------------------
  // Cart Tray (Expandable summary with delete buttons)
  // -----------------------------------------------------------
  Widget _buildCartTray(bool isDark, double total) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2B26) : const Color(0xFFE8F6F0),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? const Color(0xFF2D423A) : const Color(0xFFCBEADF)),
      ),
      child: Column(children: [
        InkWell(
          onTap: () => setState(() => isCartExpanded = !isCartExpanded),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF26C4AF) : sea,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${bpCart.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Cart Total: LKR ${money.format(total)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: isDark ? const Color(0xFF26C4AF) : sea,
                  ),
                ),
              ),
              Text(
                isCartExpanded ? 'Hide' : 'View (${bpCart.length})',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: isDark ? const Color(0xFF26C4AF) : sea),
              ),
              Icon(isCartExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: 18),
            ]),
          ),
        ),
        if (isCartExpanded) ...[
          const Divider(height: 1),
          Container(
            constraints: const BoxConstraints(maxHeight: 160),
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              itemCount: bpCart.length,
              separatorBuilder: (_, __) => const Divider(height: 6),
              itemBuilder: (ctx, i) {
                final it = bpCart[i];
                final desc = '${it['desc']}';
                final size = '${it['size']}';
                final mat = '${it['material']}';
                final layout = '${it['layout']}';
                final pcs = it['pcs'] != null && '${it['pcs']}'.isNotEmpty ? '${it['pcs']} pcs' : '';
                final specs = [size, mat, layout, pcs].where((s) => s.isNotEmpty).join(' • ');
                final rawTier = '${it['priceTier'] ?? ''}';
                final tier = _cleanCategoryName(rawTier);
                final qty = it['qty'] ?? 1;
                final unit = '${it['unit']}';
                final price = (it['price'] as num?)?.toDouble() ?? 0.0;
                final lineAmt = price * (qty as num);

                return Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(desc, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      if (specs.isNotEmpty)
                        Text(specs, style: TextStyle(fontSize: 10, color: isDark ? const Color(0xFF90A39B) : Colors.black54)),
                      Text(
                        '$tier  •  $qty $unit @ LKR ${money.format(price)}',
                        style: TextStyle(fontSize: 10, color: isDark ? const Color(0xFF26C4AF) : sea),
                      ),
                      Builder(builder: (_) {
                        final checked = it['erpChecked'] == true;
                        if (!checked) {
                          return const Text(
                            'Checking Brylix ERP stock...',
                            style: TextStyle(fontSize: 9.5, color: Colors.grey, fontStyle: FontStyle.italic),
                          );
                        }
                        final stockQty = (it['erpStockQty'] as num?)?.toDouble() ?? 0.0;
                        final reqQty = (qty as num).toDouble();
                        final inStock = stockQty >= reqQty && stockQty > 0;
                        final stockText = stockQty.truncateToDouble() == stockQty
                            ? '${stockQty.toInt()}'
                            : stockQty.toStringAsFixed(1);
                        return Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              Icon(
                                inStock ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                                size: 12,
                                color: inStock ? const Color(0xFF15803D) : const Color(0xFFDC2626),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  inStock
                                      ? 'Brylix ERP Stock: $stockText $unit available'
                                      : 'Brylix ERP Stock: $stockText available — Needs production (request still allowed)',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: inStock ? const Color(0xFF15803D) : const Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ]),
                  ),
                  Text(
                    'LKR ${money.format(lineAmt)}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: () => _removeCartItem(i),
                    icon: const Icon(Icons.delete_outline_rounded, size: 17, color: Color(0xFFC92A2A)),
                    visualDensity: VisualDensity.compact,
                  ),
                ]);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(
                onPressed: _clearCart,
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                child: const Text('Clear Cart', style: TextStyle(color: Color(0xFFC92A2A), fontSize: 11)),
              ),
            ]),
          ),
        ],
      ]),
    );
  }

  // -----------------------------------------------------------
  // Tab 0: Live Label Price Calculator
  // -----------------------------------------------------------
  Widget _buildLabelCalculatorTab(bool isDark) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      children: [
        // Live Blueprint Preview
        _buildLabelBlueprint(isDark),
        const SizedBox(height: 12),

        // Material Selector
        DropdownButtonFormField<String>(
          value: labelMaterial,
          decoration: const InputDecoration(labelText: 'Label Material *', prefixIcon: Icon(Icons.style_outlined, size: 18)),
          items: const [
            DropdownMenuItem(value: 'DT ECO', child: Text('DT ECO (Direct Thermal Standard)', style: TextStyle(fontSize: 12.5))),
            DropdownMenuItem(value: 'TT', child: Text('TT (Thermal Transfer Paper)', style: TextStyle(fontSize: 12.5))),
            DropdownMenuItem(value: 'ELP HYBRID', child: Text('ELP HYBRID (Premium Top Coated)', style: TextStyle(fontSize: 12.5))),
            DropdownMenuItem(value: 'PVC', child: Text('PVC (Synthetic Film / Durable)', style: TextStyle(fontSize: 12.5))),
            DropdownMenuItem(value: 'HIGHSTICK', child: Text('HIGHSTICK (Strong Adhesive)', style: TextStyle(fontSize: 12.5))),
          ],
          onChanged: (v) {
            if (v != null) {
              setState(() => labelMaterial = v);
              _scheduleLabelErpCheck();
            }
          },
        ),
        const SizedBox(height: 10),

        // Dimensions: Width & Height
        Row(children: [
          Expanded(
            child: TextFormField(
              controller: labelWidth,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Width (mm) *', suffixText: 'mm'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: labelHeight,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Height (mm) *', suffixText: 'mm'),
            ),
          ),
        ]),
        const SizedBox(height: 10),

        // Across Layout & Pieces
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              value: labelUps,
              decoration: const InputDecoration(labelText: 'Layout (Across) *'),
              items: const [
                DropdownMenuItem(value: 1, child: Text('1 Across (1UP)', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 2, child: Text('2 Across (2UP)', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 3, child: Text('3 Across (3UP)', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 4, child: Text('4 Across (4UP)', style: TextStyle(fontSize: 12.5))),
              ],
              onChanged: (v) {
                if (v != null) {
                  setState(() => labelUps = v);
                  _scheduleLabelErpCheck();
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: labelPcs,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Pieces / Roll *'),
            ),
          ),
        ]),
        const SizedBox(height: 12),

        // Live Calculated Price Groups / Tiers (Filtered to allowed categories for normal users)
        Row(children: [
          Expanded(
            child: Text(
              widget.isAdmin ? 'All Price Groups (Admin Access)' : 'Approved Price Groups (Live Calculation)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w900,
                color: isDark ? const Color(0xFF26C4AF) : sea,
              ),
            ),
          ),
          if (!widget.isAdmin)
            Text(
              '${allowedTiers.length} tier(s) assigned',
              style: const TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.w700),
            ),
        ]),
        const SizedBox(height: 8),
        if (allowedTiers.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF2B2118) : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
            ),
            child: const Text(
              'No approved label price category is assigned to your user account for this customer.',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
            ),
          )
        else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: allowedTiers.map((t) {
            final isSelected = t['id'] == selectedTierId;
            final price = _calculatePriceForTier(t);
            final c = _parseColor(t['color']);
            final rawName = '${t['name'] ?? 'Approved Price'}';
            final name = _cleanCategoryName(rawName);
            final margin = t['margin'] is num
                ? (t['margin'] as num).toDouble()
                : double.tryParse('${t['margin']}') ?? 0.0;

            return InkWell(
              onTap: () {
                setState(() => selectedTierId = '${t['id']}');
                HapticFeedback.selectionClick();
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: (MediaQuery.of(context).size.width - 40) / 2,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected
                      ? c.withValues(alpha: isDark ? .25 : .12)
                      : (isDark ? const Color(0xFF1B2521) : Colors.white),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? c : (isDark ? const Color(0xFF26352E) : const Color(0xFFDFE8E2)),
                    width: isSelected ? 2.0 : 1.0,
                  ),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: isSelected ? c : (isDark ? Colors.white : ink),
                        ),
                      ),
                    ),
                    if (widget.isAdmin && margin > 0) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: c.withValues(alpha: isDark ? .28 : .14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${margin.toStringAsFixed(margin.truncateToDouble() == margin ? 0 : 1)}%',
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: c),
                        ),
                      ),
                    ],
                    if (isSelected) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.check_circle_rounded, size: 14, color: c),
                    ],
                  ]),
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'LKR ${money.format(price)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: isSelected ? c : (isDark ? Colors.white : ink),
                              ),
                            ),
                            const Text('Per roll • VAT inclusive', style: TextStyle(fontSize: 9.5, color: Colors.grey)),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: () async {
                          final wTxt = labelWidth.text.trim().isEmpty ? '38' : labelWidth.text.trim();
                          final hTxt = labelHeight.text.trim().isEmpty ? '25' : labelHeight.text.trim();
                          final pTxt = labelPcs.text.trim().isEmpty ? '1000' : labelPcs.text.trim();
                          final formatted = 'ELP Label Roll\n'
                              'Size: ${wTxt}mm x ${hTxt}mm\n'
                              'Material: $labelMaterial\n'
                              'Layout: ${labelUps}UP\n'
                              'Pieces / Roll: $pTxt\n'
                              'Price: LKR ${price.toStringAsFixed(2)} per roll';
                          await Clipboard.setData(ClipboardData(text: formatted));
                          HapticFeedback.lightImpact();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Copied $name quote to clipboard'),
                                behavior: SnackBarBehavior.floating,
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: isDark ? 0.25 : 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c.withValues(alpha: 0.45)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.copy_rounded, size: 11, color: c),
                              const SizedBox(width: 3),
                              Text('Copy', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: c)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ]),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),

        // Brylix ERP Live Stock Banner (never blocks request)
        Builder(builder: (_) {
          final reqQty = int.tryParse(labelQty.text.trim()) ?? 1;
          final stockQty = _labelErpStockQty ?? 0.0;
          final inStock = !_labelErpLoading && _labelErpStockQty != null && stockQty >= reqQty && stockQty > 0;
          final stockStr = stockQty.truncateToDouble() == stockQty
              ? '${stockQty.toInt()}'
              : stockQty.toStringAsFixed(1);
          final bannerColor = _labelErpLoading
              ? const Color(0xFF64748B)
              : (inStock ? const Color(0xFF15803D) : const Color(0xFFDC2626));
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: bannerColor.withValues(alpha: isDark ? 0.2 : 0.1),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: bannerColor.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                if (_labelErpLoading)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    inStock ? Icons.inventory_2_rounded : Icons.precision_manufacturing_rounded,
                    size: 16,
                    color: bannerColor,
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _labelErpLoading
                            ? 'Checking Brylix ERP live stock...'
                            : inStock
                                ? 'Brylix ERP In Stock: $stockStr Rolls available'
                                : 'Brylix ERP Stock: $stockStr Rolls available (Requested: $reqQty)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: bannerColor,
                        ),
                      ),
                      if (!_labelErpLoading && !inStock)
                        Text(
                          'Not enough stock in Brylix ERP — needs to be sent to production. You can still submit this order request.',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B),
                          ),
                        ),
                      if (!_labelErpLoading && (_labelErpMatchName ?? '').isNotEmpty)
                        Text(
                          'ERP Item: $_labelErpMatchName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 9.5, color: isDark ? Colors.white60 : Colors.black54),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh ERP Stock',
                  onPressed: () {
                    _lastErpQueryKey = '';
                    _checkLabelErpStock();
                  },
                  icon: Icon(Icons.refresh_rounded, size: 16, color: bannerColor),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 10),

        // Quantity & Add Button
        Row(children: [
          SizedBox(
            width: 110,
            child: TextFormField(
              controller: labelQty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Rolls Qty *', suffixText: 'Rolls'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ElevatedButton.icon(
              onPressed: _addLabelToCart,
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFF26C4AF) : sea,
                foregroundColor: isDark ? const Color(0xFF0F1A16) : Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 16),
              label: const Text('Add Selected Label', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
            ),
          ),
        ]),
        const SizedBox(height: 14),

        // Delivery shortcut note
        _buildDeliveryShortcutCard(isDark),
      ],
    );
  }

  // -----------------------------------------------------------
  // Live Label Blueprint Visualizer
  // -----------------------------------------------------------
  Widget _buildLabelBlueprint(bool isDark) {
    final wStr = labelWidth.text.trim();
    final hStr = labelHeight.text.trim();
    final w = double.tryParse(wStr) ?? 38.0;
    final h = double.tryParse(hStr) ?? 25.0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141F1B) : const Color(0xFFF3F8F5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? const Color(0xFF263830) : const Color(0xFFDCE9E1)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.view_agenda_outlined, size: 15, color: isDark ? const Color(0xFF26C4AF) : sea),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'LIVE ROLL BLUEPRINT (${labelUps}UP • ${w.toInt()}mm × ${h.toInt()}mm • $labelMaterial)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.9,
                color: isDark ? const Color(0xFF26C4AF) : sea,
              ),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: double.infinity,
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1A2622) : const Color(0xFFE4EEE8),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(labelUps, (index) {
                return Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF273832) : Colors.white,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: isDark ? const Color(0xFF3B564C) : const Color(0xFFC7D7CD)),
                    ),
                    child: Center(
                      child: Text(
                        '${w.toInt()}×${h.toInt()}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          color: isDark ? const Color(0xFF26C4AF) : sea,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ]),
    );
  }

  // -----------------------------------------------------------
  // Tab 1: Approved Hardware Tab (Responsive Card Layout)
  // -----------------------------------------------------------
  Widget _buildHardwareTab(bool isDark) {
    final devs = allowedDevices;
    if (selectedDeviceId == null && devs.isNotEmpty) {
      selectedDeviceId = '${devs.first['id']}';
    }
    final selectedDev = devs.firstWhere(
      (d) => '${d['id']}' == selectedDeviceId,
      orElse: () => devs.isNotEmpty ? devs.first : <String, dynamic>{},
    );
    final accent = isDark ? const Color(0xFF26C4AF) : sea;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      children: [
        _heroTag('APPROVED HARDWARE', 'Barcode Printers & 2D Scanners with verified rates', Icons.print_outlined),
        const SizedBox(height: 10),
        if (devs.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.devices_other_rounded, size: 48, color: isDark ? Colors.white30 : Colors.black26),
                const SizedBox(height: 14),
                Text(
                  'No device items available in the system.',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: isDark ? Colors.white70 : Colors.black87),
                ),
                const SizedBox(height: 6),
                Text(
                  'Devices configured in Device Master in the desktop system will appear here automatically.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white38 : Colors.black45),
                ),
              ],
            ),
          )
        else ...[
          ...devs.map((dev) => _buildDeviceCard(dev, isDark)),
          if (selectedDev.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF141F1B) : const Color(0xFFF3F8F5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.check_circle_rounded, size: 16, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Selected: ${selectedDev['name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: accent),
                      ),
                    ),
                    Text(
                      'LKR ${money.format(_calcDevicePrice(selectedDev) * (hardwareQuantities['${selectedDev['id']}'] ?? 1))}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: isDark ? Colors.white : ink),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    _buildStepper(
                      qty: hardwareQuantities['${selectedDev['id']}'] ?? 1,
                      isDark: isDark,
                      onMinus: (hardwareQuantities['${selectedDev['id']}'] ?? 1) > 1
                          ? () => setState(() => hardwareQuantities['${selectedDev['id']}'] = (hardwareQuantities['${selectedDev['id']}'] ?? 1) - 1)
                          : null,
                      onPlus: () => setState(() => hardwareQuantities['${selectedDev['id']}'] = (hardwareQuantities['${selectedDev['id']}'] ?? 1) + 1),
                      onSet: (v) => setState(() => hardwareQuantities['${selectedDev['id']}'] = v),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _addDeviceToCart(selectedDev),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: isDark ? const Color(0xFF0F1A16) : Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.add_shopping_cart_rounded, size: 16),
                        label: const Text('Add Selected Hardware', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 10),
        _buildDeliveryShortcutCard(isDark),
      ],
    );
  }

  Widget _buildDeviceThumbnail(Map<String, dynamic> dev, bool isDark, bool isScanner) {
    final rawImage = '${dev['image'] ?? dev['img'] ?? dev['imageUrl'] ?? dev['photo'] ?? ''}'.trim();
    final accent = isDark ? const Color(0xFF26C4AF) : sea;

    Widget fallbackIcon() {
      return Center(
        child: Icon(
          isScanner ? Icons.qr_code_scanner_rounded : Icons.print_rounded,
          color: accent,
          size: 24,
        ),
      );
    }

    Widget? imageWidget;
    if (rawImage.isNotEmpty) {
      if (rawImage.startsWith('data:image')) {
        try {
          final commaIndex = rawImage.indexOf(',');
          final base64Str = commaIndex != -1 ? rawImage.substring(commaIndex + 1).trim() : rawImage;
          final clean = base64Str.replaceAll(RegExp(r'\s+'), '');
          final bytes = base64Decode(clean);
          imageWidget = Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => fallbackIcon(),
          );
        } catch (_) {
          imageWidget = fallbackIcon();
        }
      } else if (rawImage.startsWith('http://') || rawImage.startsWith('https://')) {
        imageWidget = Image.network(
          rawImage,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => fallbackIcon(),
        );
      } else if (rawImage.startsWith('assets/')) {
        imageWidget = Image.asset(
          rawImage,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => fallbackIcon(),
        );
      } else {
        try {
          final clean = rawImage.replaceAll(RegExp(r'\s+'), '');
          final bytes = base64Decode(clean);
          imageWidget = Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => fallbackIcon(),
          );
        } catch (_) {
          imageWidget = fallbackIcon();
        }
      }
    }

    final hasImage = rawImage.isNotEmpty && imageWidget != null;

    return GestureDetector(
      onTap: hasImage ? () => _previewDeviceImage(dev, rawImage, isDark) : null,
      child: Container(
        width: 56,
        height: 56,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: (isDark ? const Color(0xFF26C4AF) : sea).withValues(alpha: hasImage ? .08 : .14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF263A32) : const Color(0xFFDFE8E2),
            width: 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            fit: StackFit.expand,
            children: [
              imageWidget ?? fallbackIcon(),
              if (hasImage)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: const BorderRadius.only(topLeft: Radius.circular(5)),
                    ),
                    child: const Icon(Icons.fullscreen_rounded, size: 9, color: Colors.white),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _previewDeviceImage(Map<String, dynamic> dev, String rawImage, bool isDark) {
    showDialog(
      context: context,
      builder: (ctx) {
        Widget largeImage;
        if (rawImage.startsWith('data:image')) {
          try {
            final commaIndex = rawImage.indexOf(',');
            final base64Str = commaIndex != -1 ? rawImage.substring(commaIndex + 1).trim() : rawImage;
            final clean = base64Str.replaceAll(RegExp(r'\s+'), '');
            final bytes = base64Decode(clean);
            largeImage = Image.memory(bytes, fit: BoxFit.contain);
          } catch (_) {
            largeImage = const Icon(Icons.broken_image_rounded, size: 64, color: Colors.grey);
          }
        } else if (rawImage.startsWith('http://') || rawImage.startsWith('https://')) {
          largeImage = Image.network(rawImage, fit: BoxFit.contain);
        } else if (rawImage.startsWith('assets/')) {
          largeImage = Image.asset(rawImage, fit: BoxFit.contain);
        } else {
          try {
            final clean = rawImage.replaceAll(RegExp(r'\s+'), '');
            final bytes = base64Decode(clean);
            largeImage = Image.memory(bytes, fit: BoxFit.contain);
          } catch (_) {
            largeImage = const Icon(Icons.broken_image_rounded, size: 64, color: Colors.grey);
          }
        }

        final name = '${dev['name'] ?? 'Hardware Device'}';
        final model = '${dev['model'] ?? ''}'.trim();
        final brand = '${dev['brand'] ?? ''}'.trim();
        final specs = [brand, model].where((s) => s.isNotEmpty).join(' • ');
        final price = _calcDevicePrice(dev);

        return Dialog(
          backgroundColor: isDark ? const Color(0xFF141D19) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: isDark ? Colors.white : ink,
                            ),
                          ),
                          if (specs.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              specs,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? const Color(0xFF90A39B) : Colors.black54,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  constraints: const BoxConstraints(maxHeight: 260),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0D1412) : const Color(0xFFF6FAF8),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark ? const Color(0xFF26352E) : const Color(0xFFE2EBE5),
                    ),
                  ),
                  child: Center(child: largeImage),
                ),
                if (price > 0) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Approved Rate: LKR ${money.format(price)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: isDark ? const Color(0xFF26C4AF) : sea,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDeviceCard(Map<String, dynamic> dev, bool isDark) {
    final id = '${dev['id'] ?? ''}';
    final qty = hardwareQuantities[id] ?? 1;
    final isScanner = dev['isScanner'] == true ||
        '${dev['name']} ${dev['model']} ${dev['brand']}'.toLowerCase().contains('scanner');
    final itemTiers = _allowedItemTiers('device', dev);
    final chosenTier = _chosenItemTier('device', dev);
    final canOrder = widget.isAdmin || chosenTier != null;
    final price = _priceWithTier(dev, chosenTier);
    final name = '${dev['name'] ?? 'Device'}';
    final model = '${dev['model'] ?? ''}'.trim();
    final warranty = '${dev['warranty'] ?? '1 Year Warranty'}'.trim();
    final specs = [model, warranty].where((s) => s.isNotEmpty).join(' • ');
    final isSelected = selectedDeviceId == id;
    final accent = isDark ? const Color(0xFF26C4AF) : sea;

    return InkWell(
      onTap: () => setState(() => selectedDeviceId = id),
      borderRadius: BorderRadius.circular(14),
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        elevation: isSelected ? 1 : 0,
        color: isSelected ? accent.withValues(alpha: 0.07) : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isSelected ? accent : (isDark ? const Color(0xFF26362F) : const Color(0xFFE2EBE5)),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Top section: Image / Icon + Full-width Title & Specs + Price + Selection Radio
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _buildDeviceThumbnail(dev, isDark, isScanner),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        name,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, height: 1.25),
                      ),
                    ),
                    Icon(
                      isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: isSelected ? accent : (isDark ? Colors.white30 : Colors.black26),
                    ),
                  ]),
                  if (specs.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      specs,
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? const Color(0xFF90A39B) : const Color(0xFF6B7A73),
                        height: 1.2,
                      ),
                    ),
                  ],
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: (canOrder ? accent : Colors.orange).withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      canOrder
                          ? '${chosenTier != null ? "${_cleanCategoryName('${chosenTier['name'] ?? ''}')} • " : ""}LKR ${money.format(price)}'
                          : 'No approved category',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: canOrder ? accent : Colors.orange.shade800,
                      ),
                    ),
                  ),
                  if (itemTiers.length > 1) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: itemTiers.map((t) {
                        final tId = '${t['id']}';
                        final activeTier = '${chosenTier?['id']}' == tId;
                        final tPrice = _priceWithTier(dev, t);
                        return ChoiceChip(
                          label: Text(
                            '${_cleanCategoryName('${t['name'] ?? ''}')} • LKR ${money.format(tPrice)}',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: activeTier ? Colors.white : null),
                          ),
                          selected: activeTier,
                          selectedColor: accent,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() {
                            selectedDeviceId = id;
                            selectedDeviceTierIds[id] = tId;
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                ]),
              ),
            ]),
            const SizedBox(height: 9),
            Divider(height: 1, color: isDark ? const Color(0xFF24342D) : const Color(0xFFE8EFEA)),
            const SizedBox(height: 8),

            // Bottom action row: Stepper on left + Add Selected Hardware button on right
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _buildStepper(
                qty: qty,
                isDark: isDark,
                onMinus: qty > 1 ? () => setState(() => hardwareQuantities[id] = qty - 1) : null,
                onPlus: () => setState(() => hardwareQuantities[id] = qty + 1),
                onSet: (v) => setState(() => hardwareQuantities[id] = v),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() => selectedDeviceId = id);
                  _addDeviceToCart(dev);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: isDark ? const Color(0xFF0F1A16) : Colors.white,
                  elevation: 0,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 14),
                label: const Text('Add Selected Hardware', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  // -----------------------------------------------------------
  // Tab 2: Approved Supplies Tab (Responsive Card Layout)
  // -----------------------------------------------------------
  Widget _buildSuppliesTab(bool isDark) {
    final sups = allowedSupplies;
    if (selectedSupplyId == null && sups.isNotEmpty) {
      selectedSupplyId = '${sups.first['id']}';
    }
    final selectedSup = sups.firstWhere(
      (s) => '${s['id']}' == selectedSupplyId,
      orElse: () => sups.isNotEmpty ? sups.first : <String, dynamic>{},
    );
    final accent = isDark ? const Color(0xFF26C4AF) : sea;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      children: [
        _heroTag('APPROVED SUPPLIES', 'Thermal Transfer Ribbons & POS Receipt Paper Rolls', Icons.layers_outlined),
        const SizedBox(height: 10),
        if (sups.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.layers_clear_outlined, size: 48, color: isDark ? Colors.white30 : Colors.black26),
                const SizedBox(height: 14),
                Text(
                  'No ribbon or paper items available in the system.',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: isDark ? Colors.white70 : Colors.black87),
                ),
                const SizedBox(height: 6),
                Text(
                  'Ribbon and POS paper products configured in Product Master in the desktop system will appear here automatically.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white38 : Colors.black45),
                ),
              ],
            ),
          )
        else ...[
          ...sups.map((sup) => _buildSupplyCard(sup, isDark)),
          if (selectedSup.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF141F1B) : const Color(0xFFF3F8F5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.check_circle_rounded, size: 16, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Selected: ${selectedSup['name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: accent),
                      ),
                    ),
                    Text(
                      'LKR ${money.format(_calcSupplyPrice(selectedSup) * (supplyQuantities['${selectedSup['id']}'] ?? 1))}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: isDark ? Colors.white : ink),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    _buildStepper(
                      qty: supplyQuantities['${selectedSup['id']}'] ?? 1,
                      isDark: isDark,
                      onMinus: (supplyQuantities['${selectedSup['id']}'] ?? 1) > 1
                          ? () => setState(() => supplyQuantities['${selectedSup['id']}'] = (supplyQuantities['${selectedSup['id']}'] ?? 1) - 1)
                          : null,
                      onPlus: () => setState(() => supplyQuantities['${selectedSup['id']}'] = (supplyQuantities['${selectedSup['id']}'] ?? 1) + 1),
                      onSet: (v) => setState(() => supplyQuantities['${selectedSup['id']}'] = v),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _addSupplyToCart(selectedSup),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: isDark ? const Color(0xFF0F1A16) : Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.add_shopping_cart_rounded, size: 16),
                        label: const Text('Add Selected Supply', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 10),
        _buildDeliveryShortcutCard(isDark),
      ],
    );
  }

  Widget _buildSupplyThumbnail(Map<String, dynamic> sup, bool isDark) {
    final rawImage = '${sup['image'] ?? sup['img'] ?? sup['imageUrl'] ?? sup['photo'] ?? ''}'.trim();
    final accent = isDark ? const Color(0xFF26C4AF) : sea;

    Widget fallbackIcon() {
      return Center(
        child: Icon(
          sup['type'] == 'ribbon' ? Icons.layers_rounded : Icons.receipt_long_rounded,
          color: accent,
          size: 22,
        ),
      );
    }

    if (rawImage.isEmpty) {
      return Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: fallbackIcon(),
      );
    }

    Widget imageWidget;
    if (rawImage.startsWith('data:image')) {
      try {
        final commaIndex = rawImage.indexOf(',');
        final base64Str = commaIndex != -1 ? rawImage.substring(commaIndex + 1).trim() : rawImage;
        final clean = base64Str.replaceAll(RegExp(r'\s+'), '');
        final bytes = base64Decode(clean);
        imageWidget = Image.memory(bytes, fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallbackIcon());
      } catch (_) {
        imageWidget = fallbackIcon();
      }
    } else if (rawImage.startsWith('http://') || rawImage.startsWith('https://')) {
      imageWidget = Image.network(rawImage, fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallbackIcon());
    } else if (rawImage.startsWith('assets/')) {
      imageWidget = Image.asset(rawImage, fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallbackIcon());
    } else {
      imageWidget = fallbackIcon();
    }

    return Container(
      width: 48,
      height: 48,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? const Color(0xFF263A32) : const Color(0xFFDFE8E2)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: imageWidget,
      ),
    );
  }

  Widget _buildSupplyCard(Map<String, dynamic> sup, bool isDark) {
    final id = '${sup['id'] ?? ''}';
    final qty = supplyQuantities[id] ?? 1;
    final isSelected = selectedSupplyId == id;
    final accent = isDark ? const Color(0xFF26C4AF) : sea;
    final itemTiers = _allowedItemTiers('product', sup);
    final chosenTier = _chosenItemTier('product', sup);
    final canOrder = widget.isAdmin || chosenTier != null;
    final price = _priceWithTier(sup, chosenTier);

    return InkWell(
      onTap: () => setState(() => selectedSupplyId = id),
      borderRadius: BorderRadius.circular(14),
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        elevation: isSelected ? 1 : 0,
        color: isSelected ? accent.withValues(alpha: 0.07) : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isSelected ? accent : (isDark ? const Color(0xFF26362F) : const Color(0xFFE2EBE5)),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _buildSupplyThumbnail(sup, isDark),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        sup['name'] ?? 'Supply Item',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, height: 1.25),
                      ),
                    ),
                    Icon(
                      isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: isSelected ? accent : (isDark ? Colors.white30 : Colors.black26),
                    ),
                  ]),
                  const SizedBox(height: 3),
                  Text(
                    '${sup['size'] ?? ''} • ${sup['material'] ?? ''}',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? const Color(0xFF90A39B) : const Color(0xFF6B7A73),
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 5),
                  if (widget.isAdmin && sup['supplier'] != null && '${sup['supplier']}'.trim().isNotEmpty) ...[
                    Text(
                      'Supplier: ${sup['supplier']}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 3),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: (canOrder ? accent : Colors.orange).withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      canOrder
                          ? '${chosenTier != null ? "${_cleanCategoryName('${chosenTier['name'] ?? ''}')} • " : ""}LKR ${money.format(price)} per ${sup['unit'] ?? 'Rolls'}'
                          : 'No approved category',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: canOrder ? accent : Colors.orange.shade800,
                      ),
                    ),
                  ),
                  if (itemTiers.length > 1) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: itemTiers.map((t) {
                        final tId = '${t['id']}';
                        final activeTier = '${chosenTier?['id']}' == tId;
                        final tPrice = _priceWithTier(sup, t);
                        return ChoiceChip(
                          label: Text(
                            '${_cleanCategoryName('${t['name'] ?? ''}')} • LKR ${money.format(tPrice)}',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: activeTier ? Colors.white : null),
                          ),
                          selected: activeTier,
                          selectedColor: accent,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() {
                            selectedSupplyId = id;
                            selectedSupplyTierIds[id] = tId;
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                ]),
              ),
            ]),
            const SizedBox(height: 9),
            Divider(height: 1, color: isDark ? const Color(0xFF24342D) : const Color(0xFFE8EFEA)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _buildStepper(
                qty: qty,
                isDark: isDark,
                onMinus: qty > 1 ? () => setState(() => supplyQuantities[id] = qty - 1) : null,
                onPlus: () => setState(() => supplyQuantities[id] = qty + 1),
                onSet: (v) => setState(() => supplyQuantities[id] = v),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() => selectedSupplyId = id);
                  _addSupplyToCart(sup);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: isDark ? const Color(0xFF0F1A16) : Colors.white,
                  elevation: 0,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 14),
                label: const Text('Add Selected Supply', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  // -----------------------------------------------------------
  // Tab 3: Customer Repeat Items Tab (Responsive Card Layout)
  // -----------------------------------------------------------
  Widget _buildRepeatItemsTab(bool isDark) {
    final list = widget.existingItems;
    final accent = isDark ? const Color(0xFF26C4AF) : sea;

    if (selectedRepeatIndex >= list.length) {
      selectedRepeatIndex = 0;
    }
    final selectedRepeatItem = list.isNotEmpty ? list[selectedRepeatIndex] : null;
    final selectedKey = 'repeat_$selectedRepeatIndex';
    final selectedQty = repeatQuantities[selectedKey] ?? 1;
    final selectedPrice = selectedRepeatItem != null ? ((selectedRepeatItem['price'] as num?)?.toDouble() ?? 0.0) : 0.0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      children: [
        _heroTag('REPEAT CATALOG', 'Previously approved items from converted customer PIs', Icons.history_rounded),
        const SizedBox(height: 10),
        if (list.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF16201C) : const Color(0xFFF6FAF7),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: isDark ? const Color(0xFF263830) : const Color(0xFFE2EBE5)),
            ),
            child: Column(children: [
              Icon(Icons.history_toggle_off_rounded, size: 40, color: accent),
              const SizedBox(height: 10),
              const Text(
                'No Repeat Items Found',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
              ),
              const SizedBox(height: 4),
              Text(
                'This customer does not have converted PI items yet. Calculate custom labels or choose from approved hardware & supplies.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: isDark ? const Color(0xFF90A39B) : Colors.black54),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: () => _tabCtrl.animateTo(0),
                    icon: const Icon(Icons.calculate_outlined, size: 15),
                    label: const Text('Calculate Labels', style: TextStyle(fontSize: 12)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _tabCtrl.animateTo(1),
                    icon: const Icon(Icons.print_outlined, size: 15),
                    label: const Text('Browse Hardware', style: TextStyle(fontSize: 12)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _tabCtrl.animateTo(2),
                    icon: const Icon(Icons.layers_outlined, size: 15),
                    label: const Text('Browse Supplies', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ]),
          )
        else ...[
          ...list.asMap().entries.map((entry) => _buildRepeatCard(entry.value, entry.key, isDark)),
          if (selectedRepeatItem != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF141F1B) : const Color(0xFFF3F8F5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.check_circle_rounded, size: 16, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Selected: ${selectedRepeatItem['desc'] ?? selectedRepeatItem['name'] ?? 'Repeat Item'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: accent),
                      ),
                    ),
                    Text(
                      'LKR ${money.format(selectedPrice * selectedQty)}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: isDark ? Colors.white : ink),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    _buildStepper(
                      qty: selectedQty,
                      isDark: isDark,
                      onMinus: selectedQty > 1
                          ? () => setState(() => repeatQuantities[selectedKey] = selectedQty - 1)
                          : null,
                      onPlus: () => setState(() => repeatQuantities[selectedKey] = selectedQty + 1),
                      onSet: (v) => setState(() => repeatQuantities[selectedKey] = v),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _addRepeatItemToCart(selectedRepeatItem, selectedQty),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: isDark ? const Color(0xFF0F1A16) : Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.add_shopping_cart_rounded, size: 16),
                        label: const Text('Add Selected Repeat Item', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 10),
        _buildDeliveryShortcutCard(isDark),
      ],
    );
  }

  Widget _buildRepeatCard(dynamic it, int idx, bool isDark) {
    final key = 'repeat_$idx';
    final qty = repeatQuantities[key] ?? 1;
    final desc = '${it['desc'] ?? 'ELP'}';
    final size = '${it['size'] ?? ''}';
    final mat = '${it['material'] ?? ''}';
    final price = (it['price'] as num?)?.toDouble() ?? 0.0;
    final piRef = '${it['sourcePISerial'] ?? it['sourceQuoteSerial'] ?? 'PI Locked'}';
    final unit = '${it['unit'] ?? 'Rolls'}';
    final isSelected = selectedRepeatIndex == idx;
    final accent = isDark ? const Color(0xFF26C4AF) : sea;

    return InkWell(
      onTap: () => setState(() => selectedRepeatIndex = idx),
      borderRadius: BorderRadius.circular(14),
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        elevation: isSelected ? 1 : 0,
        color: isSelected ? accent.withValues(alpha: 0.07) : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isSelected ? accent : (isDark ? const Color(0xFF26362F) : const Color(0xFFE2EBE5)),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.bookmark_added_outlined, color: accent, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        desc,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, height: 1.25),
                      ),
                    ),
                    Icon(
                      isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: isSelected ? accent : (isDark ? Colors.white30 : Colors.black26),
                    ),
                  ]),
                  const SizedBox(height: 3),
                  Text(
                    '$size • $mat • $piRef',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? const Color(0xFF90A39B) : const Color(0xFF6B7A73),
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'LKR ${money.format(price)} per $unit',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: accent,
                      ),
                    ),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: 9),
            Divider(height: 1, color: isDark ? const Color(0xFF24342D) : const Color(0xFFE8EFEA)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _buildStepper(
                qty: qty,
                isDark: isDark,
                onMinus: qty > 1 ? () => setState(() => repeatQuantities[key] = qty - 1) : null,
                onPlus: () => setState(() => repeatQuantities[key] = qty + 1),
                onSet: (v) => setState(() => repeatQuantities[key] = v),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() => selectedRepeatIndex = idx);
                  _addRepeatItemToCart(it, qty);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: isDark ? const Color(0xFF0F1A16) : Colors.white,
                  elevation: 0,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 14),
                label: const Text('Add Selected Repeat Item', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  // -----------------------------------------------------------
  // Tab 4: Custom Specification Tab
  // -----------------------------------------------------------
  Widget _buildCustomSpecTab(bool isDark) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      children: [
        _heroTag('CUSTOM SPECIFICATION', 'Special requests, custom ribbons or machinery', Icons.tune_rounded),
        const SizedBox(height: 12),
        TextFormField(
          controller: customDesc,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Item Description & Specs *'),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextFormField(
              controller: customCategory,
              decoration: const InputDecoration(labelText: 'Category'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: customUnit,
              decoration: const InputDecoration(labelText: 'Unit of Measure'),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextFormField(
              controller: customQty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantity *'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: customPrice,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Target Price (LKR, optional)'),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        TextFormField(
          controller: customNotes,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Instructions / Special Remarks'),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          onPressed: _addCustomToCart,
          style: ElevatedButton.styleFrom(
            backgroundColor: isDark ? const Color(0xFF26C4AF) : sea,
            foregroundColor: isDark ? const Color(0xFF0F1A16) : Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.add_shopping_cart_rounded, size: 16),
          label: const Text('Add Custom Item to Cart', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
        ),
        const SizedBox(height: 14),
        _buildDeliveryShortcutCard(isDark),
      ],
    );
  }

  // -----------------------------------------------------------
  // Tab 5: Dedicated Customer & Delivery Profile Tab
  // -----------------------------------------------------------
  Widget _buildDeliveryTab(bool isDark) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      children: [
        _heroTag('CUSTOMER & DELIVERY', 'Billing profile, payment mode, and delivery coordinates', Icons.local_shipping_outlined),
        const SizedBox(height: 12),
        _buildDeliveryAndPaymentSection(isDark),
      ],
    );
  }

  // -----------------------------------------------------------
  // Shared Touch-Friendly Stepper Component
  // -----------------------------------------------------------
  Widget _buildStepper({
    required int qty,
    required bool isDark,
    required VoidCallback? onMinus,
    required VoidCallback onPlus,
    required ValueChanged<int> onSet,
  }) {
    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B2621) : const Color(0xFFEDF4F0),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isDark ? const Color(0xFF2A3D34) : const Color(0xFFD6E3DC)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onMinus,
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(9)),
            child: Container(
              width: 34,
              height: 36,
              alignment: Alignment.center,
              child: Icon(
                Icons.remove_rounded,
                size: 16,
                color: onMinus != null ? (isDark ? Colors.white : ink) : Colors.grey,
              ),
            ),
          ),
          GestureDetector(
            onTap: () async {
              final ctrl = TextEditingController(text: '$qty');
              final val = await showDialog<int>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Set Quantity'),
                  content: TextField(
                    controller: ctrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Enter quantity'),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text.trim()) ?? qty),
                      child: const Text('Set'),
                    ),
                  ],
                ),
              );
              if (val != null && val > 0) onSet(val);
            },
            child: Container(
              constraints: const BoxConstraints(minWidth: 34),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '$qty',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
              ),
            ),
          ),
          InkWell(
            onTap: onPlus,
            borderRadius: const BorderRadius.horizontal(right: Radius.circular(9)),
            child: Container(
              width: 34,
              height: 36,
              alignment: Alignment.center,
              child: Icon(Icons.add_rounded, size: 16, color: isDark ? const Color(0xFF26C4AF) : sea),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroTag(String tag, String desc, IconData icon) {
    final isDark = widget.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFF1A2823) : const Color(0xFFEDF5F1)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        Icon(icon, size: 18, color: isDark ? const Color(0xFF26C4AF) : sea),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              tag,
              style: TextStyle(
                fontSize: 9.5,
                letterSpacing: 1.0,
                fontWeight: FontWeight.w900,
                color: isDark ? const Color(0xFF26C4AF) : sea,
              ),
            ),
            Text(desc, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );
  }

  Widget _buildDeliveryShortcutCard(bool isDark) {
    return InkWell(
      onTap: () => _tabCtrl.animateTo(5),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: (isDark ? const Color(0xFF1B2823) : const Color(0xFFEDF5F1)).withValues(alpha: .7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isDark ? const Color(0xFF283B33) : const Color(0xFFD6E4DC)),
        ),
        child: Row(children: [
          Icon(Icons.local_shipping_outlined, size: 16, color: isDark ? const Color(0xFF26C4AF) : sea),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Delivery for ${custName.text.isEmpty ? widget.customerName : custName.text} (Tap to review/change terms)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isDark ? const Color(0xFF26C4AF) : sea,
              ),
            ),
          ),
          Icon(Icons.arrow_forward_ios_rounded, size: 12, color: isDark ? const Color(0xFF26C4AF) : sea),
        ]),
      ),
    );
  }

  // -----------------------------------------------------------
  // Customer & Delivery Profile Section (100% desktop SPGS parity)
  // -----------------------------------------------------------
  Widget _buildDeliveryAndPaymentSection(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFF1E2824) : const Color(0xFFF1F6F3)).withValues(alpha: .7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? const Color(0xFF283A33) : const Color(0xFFDFE9E2)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.local_shipping_outlined, size: 18, color: isDark ? const Color(0xFF26C4AF) : sea),
          const SizedBox(width: 6),
          Text(
            'CUSTOMER & DELIVERY DETAILS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.1,
              color: isDark ? const Color(0xFF26C4AF) : sea,
            ),
          ),
        ]),
        const SizedBox(height: 12),

        // Delivery Address Mode Toggle (LEFT: Logged-in user profile, RIGHT: Separate delivery address)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF16201C) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: isDark ? const Color(0xFF2C3E36) : const Color(0xFFD6E4DC)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
              'Delivery Address',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
            ),
            const SizedBox(height: 2),
            Text(
              'Use your account profile address or enter a separate recipient location.',
              style: TextStyle(fontSize: 11, color: isDark ? const Color(0xFF90A39B) : Colors.black54),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F1412) : const Color(0xFFEFF4F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isDark ? Colors.white12 : Colors.black12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        if (!separateDelivery) return;
                        setState(() => separateDelivery = false);
                        HapticFeedback.lightImpact();
                      },
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                        decoration: BoxDecoration(
                          color: !separateDelivery
                              ? (isDark ? const Color(0xFF23322D) : Colors.white)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          boxShadow: !separateDelivery
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.person_pin_circle_outlined,
                              size: 15,
                              color: !separateDelivery
                                  ? (isDark ? const Color(0xFF26C4AF) : sea)
                                  : (isDark ? Colors.white54 : Colors.black54),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'My Profile',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: !separateDelivery ? FontWeight.w800 : FontWeight.w600,
                                  color: !separateDelivery
                                      ? (isDark ? const Color(0xFF26C4AF) : sea)
                                      : (isDark ? Colors.white54 : Colors.black54),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        if (separateDelivery) return;
                        setState(() {
                          separateDelivery = true;
                          deliveryName.clear();
                          deliveryLine1.clear();
                          deliveryLine2.clear();
                          deliveryContact1.clear();
                          deliveryContact2.clear();
                        });
                        HapticFeedback.lightImpact();
                      },
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                        decoration: BoxDecoration(
                          color: separateDelivery
                              ? (isDark ? const Color(0xFF23322D) : Colors.white)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          boxShadow: separateDelivery
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.edit_location_alt_outlined,
                              size: 15,
                              color: separateDelivery
                                  ? (isDark ? const Color(0xFF26C4AF) : sea)
                                  : (isDark ? Colors.white54 : Colors.black54),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Separate Delivery',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: separateDelivery ? FontWeight.w800 : FontWeight.w600,
                                  color: separateDelivery
                                      ? (isDark ? const Color(0xFF26C4AF) : sea)
                                      : (isDark ? Colors.white54 : Colors.black54),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!separateDelivery) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1A2823) : const Color(0xFFF3F8F5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF283B33) : const Color(0xFFD6E4DC),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 14,
                          color: isDark ? const Color(0xFF26C4AF) : sea,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'LOGGED-IN PROFILE DELIVERY (READ-ONLY)',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.7,
                            color: isDark ? const Color(0xFF26C4AF) : sea,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 68,
                          child: Text(
                            'Name',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? const Color(0xFF90A39B) : Colors.black54,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            _profileName.isNotEmpty ? _profileName : '—',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    if (_profilePhone.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 68,
                            child: Text(
                              'Phone',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? const Color(0xFF90A39B) : Colors.black54,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              _profilePhone,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 68,
                          child: Text(
                            'Address',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? const Color(0xFF90A39B) : Colors.black54,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            _profileAddress.isNotEmpty ? _profileAddress : 'Not set on profile',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _profileAddress.isNotEmpty
                                  ? null
                                  : (isDark ? Colors.white54 : Colors.black45),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (separateDelivery) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: deliveryName,
                decoration: const InputDecoration(labelText: 'Receiver / Contact Name *'),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: deliveryLine1,
                    decoration: const InputDecoration(labelText: 'Address Line 1 *', hintText: 'Building / No. / Street'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: deliveryLine2,
                    decoration: const InputDecoration(labelText: 'Address Line 2 *', hintText: 'Area / City / Town'),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: deliveryContact1,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Primary Contact Number *', hintText: '07XXXXXXXX'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: deliveryContact2,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Second Contact (Optional)'),
                  ),
                ),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 14),

        // Customer / Company (locked read-only when Separate Delivery is active)
        if (separateDelivery) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Icon(Icons.lock_outline_rounded, size: 14, color: isDark ? Colors.white54 : Colors.black54),
              const SizedBox(width: 6),
              Text(
                'ACCOUNT PROFILE DETAILS (LOCKED IN SEPARATE DELIVERY)',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: isDark ? Colors.white54 : Colors.black54,
                ),
              ),
            ]),
          ),
        ],
        TextFormField(
          controller: custName,
          enabled: !separateDelivery,
          readOnly: separateDelivery,
          style: separateDelivery ? TextStyle(color: isDark ? Colors.white54 : Colors.black54) : null,
          decoration: InputDecoration(
            labelText: 'Customer / Company Name *',
            prefixIcon: const Icon(Icons.business_outlined, size: 18),
            suffixIcon: separateDelivery ? Icon(Icons.lock_outline_rounded, size: 15, color: isDark ? Colors.white38 : Colors.black38) : null,
            filled: separateDelivery,
            fillColor: separateDelivery ? (isDark ? const Color(0xFF141C19) : const Color(0xFFEDF2EE)) : null,
          ),
        ),
        const SizedBox(height: 10),

        // Contact Number & Email
        Row(children: [
          Expanded(
            child: TextFormField(
              controller: custPhone,
              enabled: !separateDelivery,
              readOnly: separateDelivery,
              keyboardType: TextInputType.phone,
              style: separateDelivery ? TextStyle(color: isDark ? Colors.white54 : Colors.black54) : null,
              decoration: InputDecoration(
                labelText: 'Contact Phone *',
                prefixIcon: const Icon(Icons.phone_outlined, size: 18),
                suffixIcon: separateDelivery ? Icon(Icons.lock_outline_rounded, size: 15, color: isDark ? Colors.white38 : Colors.black38) : null,
                filled: separateDelivery,
                fillColor: separateDelivery ? (isDark ? const Color(0xFF141C19) : const Color(0xFFEDF2EE)) : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: custEmail,
              enabled: !separateDelivery,
              readOnly: separateDelivery,
              keyboardType: TextInputType.emailAddress,
              style: separateDelivery ? TextStyle(color: isDark ? Colors.white54 : Colors.black54) : null,
              decoration: InputDecoration(
                labelText: 'Email Address',
                prefixIcon: const Icon(Icons.mail_outline_rounded, size: 18),
                suffixIcon: separateDelivery ? Icon(Icons.lock_outline_rounded, size: 15, color: isDark ? Colors.white38 : Colors.black38) : null,
                filled: separateDelivery,
                fillColor: separateDelivery ? (isDark ? const Color(0xFF141C19) : const Color(0xFFEDF2EE)) : null,
              ),
            ),
          ),
        ]),
        const SizedBox(height: 10),

        // Address / Location
        TextFormField(
          controller: custAddress,
          enabled: !separateDelivery,
          readOnly: separateDelivery,
          maxLines: 2,
          style: separateDelivery ? TextStyle(color: isDark ? Colors.white54 : Colors.black54) : null,
          decoration: InputDecoration(
            labelText: 'Address / Delivery Location',
            prefixIcon: const Icon(Icons.location_on_outlined, size: 18),
            suffixIcon: separateDelivery ? Icon(Icons.lock_outline_rounded, size: 15, color: isDark ? Colors.white38 : Colors.black38) : null,
            filled: separateDelivery,
            fillColor: separateDelivery ? (isDark ? const Color(0xFF141C19) : const Color(0xFFEDF2EE)) : null,
          ),
        ),
        const SizedBox(height: 10),

        // Payment Mode & VAT
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              value: payMode,
              decoration: const InputDecoration(labelText: 'Payment Mode'),
              items: const [
                DropdownMenuItem(value: 'Credit', child: Text('Credit Account', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 'Cash', child: Text('Cash / Advance', style: TextStyle(fontSize: 12.5))),
              ],
              onChanged: (v) {
                if (v != null) setState(() => payMode = v);
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              value: vatMode,
              decoration: const InputDecoration(labelText: 'VAT Requirement'),
              items: const [
                DropdownMenuItem(value: 'none', child: Text('No VAT Breakdown', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 'vat18', child: Text('VAT Breakdown (18%)', style: TextStyle(fontSize: 12.5))),
              ],
              onChanged: (v) {
                if (v != null) setState(() => vatMode = v);
              },
            ),
          ),
        ]),
        const SizedBox(height: 10),

        // Request Note
        TextFormField(
          controller: reqNote,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Request Note (optional)',
            hintText: 'Validity, special instructions or other notes',
            prefixIcon: Icon(Icons.notes_rounded, size: 18),
          ),
        ),
      ]),
    );
  }
}

// Checkout Sheet with Multi-Delivery Allocations & Attachments
// -------------------------------------------------------------
class PartnerDeliveryInput {
  final name = TextEditingController();
  final line1 = TextEditingController();
  final line2 = TextEditingController();
  final contact1 = TextEditingController();
  final contact2 = TextEditingController();
  final Map<String, TextEditingController> allocations = {};

  void dispose() {
    name.dispose();
    line1.dispose();
    line2.dispose();
    contact1.dispose();
    contact2.dispose();
    for (final c in allocations.values) {
      c.dispose();
    }
  }
}

class PartnerOrderCheckout extends StatefulWidget {
  final PartnerApi api;
  final bool isDark;
  final String customerName;
  final List<dynamic> items;
  final Map<String, int> quantities;
  final dynamic customerData;

  const PartnerOrderCheckout({
    super.key,
    required this.api,
    required this.isDark,
    required this.customerName,
    required this.items,
    required this.quantities,
    required this.customerData,
  });

  @override
  State<PartnerOrderCheckout> createState() => _PartnerOrderCheckoutState();
}

class _PartnerOrderCheckoutState extends State<PartnerOrderCheckout> {
  final form = GlobalKey<FormState>();
  final poRef = TextEditingController();
  final requiredDate = TextEditingController();
  final notes = TextEditingController();
  final receiptNote = TextEditingController();
  final List<PartnerDeliveryInput> deliveries = [PartnerDeliveryInput()];
  String? allocationError;
  PlatformFile? poFile, invoiceFile, receiptFile;
  bool submitting = false;

  @override
  void initState() {
    super.initState();
    final d = deliveries.first;
    d.name.text = widget.customerName;
    d.contact1.text = '${widget.customerData['phone'] ?? ''}';
    d.line1.text = '${widget.customerData['address'] ?? ''}';
  }

  @override
  void dispose() {
    poRef.dispose();
    requiredDate.dispose();
    notes.dispose();
    receiptNote.dispose();
    for (final d in deliveries) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> chooseAttachment(bool invoice) async {
    try {
      final allowed = invoice ? ['pdf'] : ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'doc', 'docx', 'xls', 'xlsx'];
      final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: allowed, withData: true);
      if (result == null || result.files.isEmpty) return;
      final f = result.files.single;
      if (f.size < 1 || f.size > 10 * 1024 * 1024 || f.bytes == null) {
        throw Exception('Choose a file between 1 byte and 10 MB.');
      }
      if (!mounted) return;
      setState(() {
        if (invoice) invoiceFile = f;
        else poFile = f;
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Attachment error: $e')));
    }
  }

  Future<void> chooseReceiptAttachment() async {
    try {
      final allowed = ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'gif'];
      final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: allowed, withData: true);
      if (result == null || result.files.isEmpty) return;
      final f = result.files.single;
      if (f.size < 1 || f.size > 15 * 1024 * 1024 || f.bytes == null) {
        throw Exception('Choose a receipt file between 1 byte and 15 MB.');
      }
      if (!mounted) return;
      setState(() => receiptFile = f);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Receipt error: $e')));
    }
  }

  Future<Map<String, dynamic>?> uploadAttachment(PlatformFile? file, String kind, [String note = '']) async {
    if (file == null) return null;
    final response = await widget.api.call('upload_attachment', {
      'kind': kind,
      'fileName': file.name,
      'contentBase64': base64Encode(file.bytes!),
      'note': note,
    });
    return Map<String, dynamic>.from(response['attachment'] as Map);
  }

  int ordered(dynamic item) => widget.quantities['${item['key']}'] ?? 0;
  int allocatedToAdditional(String key) =>
      deliveries.skip(1).fold(0, (n, d) => n + (int.tryParse(d.allocations[key]?.text ?? '') ?? 0));
  int primaryRemainder(dynamic item) => ordered(item) - allocatedToAdditional('${item['key']}');

  String? validateAllocations() {
    for (final item in widget.items) {
      final key = '${item['key']}';
      final total = ordered(item);
      var sum = 0;
      for (final d in deliveries.skip(1)) {
        final raw = d.allocations[key]?.text.trim() ?? '0';
        final qty = raw.isEmpty ? 0 : int.tryParse(raw);
        if (qty == null || qty < 0) return 'Use positive whole numbers for ${item['desc']}';
        sum += qty;
      }
      if (sum > total) return 'Allocated $sum of $total for ${item['desc']}';
    }
    for (var i = 0; i < deliveries.length; i++) {
      final used = widget.items.any((item) => i == 0
          ? primaryRemainder(item) > 0
          : (int.tryParse(deliveries[i].allocations['${item['key']}']?.text ?? '') ?? 0) > 0);
      if (!used) {
        if (i == 0) return 'Delivery Customer 1 must receive at least one item';
        continue;
      }
      final d = deliveries[i];
      if (d.name.text.trim().isEmpty || d.line1.text.trim().isEmpty || d.contact1.text.trim().isEmpty) {
        return 'Delivery Customer ${i + 1}: company, address and contact number are required';
      }
    }
    return null;
  }

  Future<void> submit() async {
    if (submitting || !(form.currentState?.validate() ?? false)) return;
    final error = validateAllocations();
    if (error != null) {
      setState(() => allocationError = error);
      return;
    }

    final outgoing = <Map<String, dynamic>>[];
    for (var i = 0; i < deliveries.length; i++) {
      final d = deliveries[i];
      final allocations = <Map<String, dynamic>>[];
      for (var j = 0; j < widget.items.length; j++) {
        final item = widget.items[j];
        final qty = i == 0 ? primaryRemainder(item) : (int.tryParse(d.allocations['${item['key']}']?.text ?? '') ?? 0);
        if (qty > 0) allocations.add({'key': item['key'], 'lineIndex': j, 'qty': qty});
      }
      if (allocations.isEmpty) continue;
      outgoing.add({
        'name': d.name.text.trim(),
        'line1': d.line1.text.trim(),
        'line2': d.line2.text.trim(),
        'contact1': d.contact1.text.trim(),
        'contact2': d.contact2.text.trim(),
        'allocations': allocations,
      });
    }

    setState(() => submitting = true);
    try {
      final poAttachment = await uploadAttachment(poFile, 'po');
      final invoiceAttachment = await uploadAttachment(invoiceFile, 'invoice');
      final receiptAttachment = await uploadAttachment(receiptFile, 'receipt', receiptNote.text.trim());
      if (!mounted) return;
      Navigator.of(context).pop({
        'poAttachment': poAttachment,
        'invoiceAttachment': invoiceAttachment,
        'receiptAttachment': receiptAttachment,
        'receiptAttachments': receiptAttachment != null ? [receiptAttachment] : [],
        'customerRef': poRef.text.trim(),
        'needDate': requiredDate.text.trim(),
        'note': notes.text.trim(),
        'lines': widget.items.map((item) => {'key': item['key'], 'qty': ordered(item)}).toList(),
        'deliveries': outgoing,
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Upload failed: $e')));
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final total = widget.items.fold<double>(
      0,
      (v, x) => v + ordered(x) * ((x['price'] is num) ? (x['price'] as num).toDouble() : double.tryParse('${x['price']}') ?? 0),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard > 0 ? keyboard : bottom),
      child: FractionallySizedBox(
        heightFactor: keyboard > 0 ? .95 : .92,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(color: Colors.grey.withValues(alpha: .3), borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'APPROVED PRICES • SALES ORDER BUILDER',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 11,
                  color: isDark ? const Color(0xFF26C4AF) : sea,
                  letterSpacing: 1.1,
                ),
              ),
              Text(
                widget.customerName,
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22),
              ),
              Text(
                money.format(total),
                style: TextStyle(fontWeight: FontWeight.w900, color: isDark ? const Color(0xFF26C4AF) : sea, fontSize: 16),
              ),
            ]),
          ),
          Expanded(
            child: Form(
              key: form,
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(18, 5, 18, 24),
                children: [
                  const Text('Approved Item Quantities', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  ...widget.items.map((item) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${item['desc']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                            Text('Locked PI: ${item['sourcePISerial']}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ]),
                        ),
                        Text(
                          '${ordered(item)} × ${money.format(item['price'])}',
                          style: TextStyle(fontWeight: FontWeight.w800, color: isDark ? const Color(0xFF26C4AF) : sea),
                        ),
                      ]),
                    ),
                  )),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: poRef,
                    decoration: const InputDecoration(labelText: 'Customer PO / Reference (optional)'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: requiredDate,
                    readOnly: true,
                    onTap: () async {
                      final today = DateTime.now();
                      final result = await showDatePicker(
                        context: context,
                        initialDate: today,
                        firstDate: today,
                        lastDate: today.add(const Duration(days: 730)),
                      );
                      if (result != null) setState(() => requiredDate.text = DateFormat('yyyy-MM-dd').format(result));
                    },
                    decoration: const InputDecoration(
                      labelText: 'Required Date (optional)',
                      suffixIcon: Icon(Icons.calendar_today_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Supporting Documents', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: submitting ? null : () => chooseAttachment(false),
                    icon: const Icon(Icons.attach_file),
                    label: Text(poFile == null ? 'Attach PO / Order Document (up to 10 MB)' : 'PO: ${poFile!.name}', overflow: TextOverflow.ellipsis),
                  ),
                  if (poFile != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: submitting ? null : () => setState(() => poFile = null),
                        child: const Text('Remove PO'),
                      ),
                    ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: submitting ? null : () => chooseAttachment(true),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(invoiceFile == null ? 'Attach Customer Invoice PDF (up to 10 MB)' : 'Invoice: ${invoiceFile!.name}', overflow: TextOverflow.ellipsis),
                  ),
                  if (invoiceFile != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: submitting ? null : () => setState(() => invoiceFile = null),
                        child: const Text('Remove Invoice'),
                      ),
                    ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: submitting ? null : chooseReceiptAttachment,
                    icon: const Icon(Icons.receipt_long_rounded),
                    label: Text(receiptFile == null ? 'Attach Payment Receipt (PDF / Image up to 15 MB)' : 'Receipt: ${receiptFile!.name}', overflow: TextOverflow.ellipsis),
                  ),
                  if (receiptFile != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(children: [
                        Expanded(
                          child: Text(
                            'Attached: ${receiptFile!.name} (${(receiptFile!.size / 1024).toStringAsFixed(1)} KB)',
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                        ),
                        TextButton(
                          onPressed: submitting ? null : () => setState(() => receiptFile = null),
                          child: const Text('Remove Receipt', style: TextStyle(color: Color(0xFFC92A2A))),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: receiptNote,
                      enabled: !submitting,
                      decoration: const InputDecoration(
                        labelText: 'Payment / Transfer Reference Note (optional)',
                        hintText: 'e.g. Bank Transfer Ref 88291, Cheque #4928',
                        isDense: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(children: [
                    const Expanded(
                      child: Text('Delivery Customers & Item Allocations', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => deliveries.add(PartnerDeliveryInput())),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('+ Add Separate Customer'),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  for (var i = 0; i < deliveries.length; i++) _deliveryCard(i),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: notes,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Stores / Production instructions (optional)'),
                  ),
                  if (allocationError != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        allocationError!,
                        style: const TextStyle(color: Color(0xFFC92A2A), fontWeight: FontWeight.w800),
                      ),
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'Every ordered unit must be assigned to exactly one delivery recipient. Prices are revalidated on submission.',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF161F1C) : Colors.white,
              border: Border(top: BorderSide(color: isDark ? const Color(0xFF26352F) : const Color(0xFFE5ECE6))),
            ),
            child: Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed: submitting ? null : submit,
                  child: Text(submitting ? 'Uploading documents...' : 'Submit Sales Order'),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _deliveryCard(int i) {
    final isDark = widget.isDark;
    final d = deliveries[i];
    final isPrimary = i == 0;

    return Card(
      color: isDark ? const Color(0xFF192520) : const Color(0xFFEBF4EE),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                'Delivery Customer ${i + 1} ${isPrimary ? '• Primary / Remaining Balance' : '• Separate Customer'}',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
              ),
            ),
            if (!isPrimary)
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFC92A2A)),
                onPressed: () => setState(() => deliveries.removeAt(i).dispose()),
              ),
          ]),
          if (isPrimary)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() {
                  d.name.text = widget.customerName;
                  d.contact1.text = '${widget.customerData['phone'] ?? ''}';
                  d.line1.text = '${widget.customerData['address'] ?? ''}';
                }),
                icon: const Icon(Icons.person_pin_circle_outlined, size: 16),
                label: const Text('+ Add my details / Use customer details'),
              ),
            ),
          const SizedBox(height: 6),
          TextFormField(
            controller: d.name,
            decoration: InputDecoration(
              labelText: 'Company / Recipient *',
              hintText: isPrimary ? 'Enter primary delivery company' : 'Enter separate customer name',
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(controller: d.line1, decoration: const InputDecoration(labelText: 'Address Line 1 *')),
          const SizedBox(height: 8),
          TextFormField(controller: d.line2, decoration: const InputDecoration(labelText: 'Address Line 2')),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: d.contact1,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Contact Phone 1 *'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                controller: d.contact2,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Contact Phone 2'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          const Text('Item Allocations for this recipient', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
          const SizedBox(height: 6),
          for (final item in widget.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(
                  child: Text(
                    '${item['desc']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
                if (isPrimary)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: (primaryRemainder(item) < 0 ? const Color(0xFFC92A2A) : (isDark ? const Color(0xFF26C4AF) : sea)).withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${primaryRemainder(item)} / ${ordered(item)}',
                      style: TextStyle(
                        color: primaryRemainder(item) < 0 ? const Color(0xFFC92A2A) : (isDark ? const Color(0xFF26C4AF) : sea),
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                      ),
                    ),
                  )
                else
                  SizedBox(
                    width: 76,
                    child: TextFormField(
                      key: ValueKey('alloc-$i-${item['key']}'),
                      controller: d.allocations.putIfAbsent('${item['key']}', () => TextEditingController(text: '0')),
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() => allocationError = null),
                      decoration: const InputDecoration(labelText: 'Qty', isDense: true),
                    ),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }
}
