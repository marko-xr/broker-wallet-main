import 'package:flutter/material.dart';
import 'package:broker_wallet/src/constants/app_button_styles.dart';
import 'package:go_router/go_router.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:provider/provider.dart';
import 'package:broker_wallet/src/viewmodels/locale_viewmodel.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/utils/rtl_utils.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:broker_wallet/src/common/utils/svg_icon.dart';

class WelcomeView extends StatefulWidget {
  const WelcomeView({Key? key}) : super(key: key);

  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView>
    with TickerProviderStateMixin {
  late AnimationController _fadeController;
  late AnimationController _slideController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _slideController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    ));

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _slideController,
      curve: Curves.easeOutCubic,
    ));

    _fadeController.forward();
    _slideController.forward();
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: dark ? _darkBackground : _lightBackground,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0.0, 0.6, 1.0],
          ),
        ),
        child: Stack(
          children: [
            // Floating Circles for Visual Appeal
            Positioned(
              top: size.height * 0.1,
              right: -50,
              child: _buildFloatingCircle(100, Colors.white.withValues(alpha: 0.1)),
            ),
            Positioned(
              top: size.height * 0.3,
              left: -30,
              child: _buildFloatingCircle(80, Colors.white.withValues(alpha: 0.05)),
            ),
            Positioned(
              bottom: size.height * 0.2,
              right: -20,
              child: _buildFloatingCircle(60, Colors.white.withValues(alpha: 0.08)),
            ),

            // Main Content
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight),
                    child: Center(
                  child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32.0),
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: SlideTransition(
                    position: _slideAnimation,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Logo with glow effect
                        Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.white.withValues(alpha: 0.1),
                                blurRadius: 20,
                                spreadRadius: 5,
                              ),
                            ],
                          ),
                          child: SvgPicture.asset(
                            dark ? SvgIcon.appLogoDark : SvgIcon.appLogo,
                            height: 140,
                            width: 140,
                          ),
                        ),

                        const SizedBox(height: 40),

                        // Main Title with enhanced styling
                        ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            colors: [Colors.white, Colors.white70],
                          ).createShader(bounds),
                          child: const _SteadyText(
                            'welcomeToBrokerWallet',
                            style: TextStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.2,
                            ),
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Subtitle with better styling
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: _SteadyText(
                            'welcomeSubtitle',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.white.withValues(alpha: 0.85),
                              height: 1.6,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Language Selection
                        _SteadyText(
                          'chooseYourLanguage',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          // The same order in both languages: the button under
                          // the finger must not jump to the other side.
                          textDirection: TextDirection.ltr,
                          children: [
                            Expanded(
                              child: _buildLanguageButton(
                                // A language is named in its own language.
                                text: 'English',
                                flag: '🇺🇸',
                                onPressed: () {
                                  context
                                      .read<LocaleViewModel>()
                                      .setLocale(const Locale('en'));
                                },
                                isSelected: context
                                        .watch<LocaleViewModel>()
                                        .locale
                                        .languageCode ==
                                    'en',
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildLanguageButton(
                                text: 'العربية',
                                flag: '🇦🇪',
                                onPressed: () {
                                  context
                                      .read<LocaleViewModel>()
                                      .setLocale(const Locale('ar'));
                                },
                                isSelected: context
                                        .watch<LocaleViewModel>()
                                        .locale
                                        .languageCode ==
                                    'ar',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 1,
                                color: Colors.white.withValues(alpha: 0.3),
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              child: _SteadyText(
                                'and',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.7),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Container(
                                height: 1,
                                color: Colors.white.withValues(alpha: 0.3),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        // Enhanced Buttons
                        _buildPrimaryButton(
                          textKey: 'getStarted',
                          // Replacement-style routing, matching how the auth
                          // screens already move between each other. `push`
                          // left Welcome sitting underneath Sign-In, so the
                          // Navigator briefly revealed it while transitioning
                          // to Home. BackArrowButton falls back to `/welcome`
                          // when it cannot pop, so back navigation is
                          // unchanged.
                          onPressed: () => context.go('/sign-up'),
                          icon: Icons.arrow_forward_rounded,
                        ),

                        const SizedBox(height: 16),

                        _buildSecondaryButton(
                          textKey: 'signIn',
                          onPressed: () => context.go('/sign-in'),
                          icon: Icons.login_rounded,
                        ),

                        const SizedBox(height: 32),
                      ],
                    ),
                  ),
                ),
                    ),
                  ),
                ),
              ),
            ),
            ),
          ],
        ),
      ),
    );
  }

  static const List<Color> _lightBackground = [
    Color(0xFF02957D),
    Color(0xFF036B56),
    Color(0xFF024A3D),
  ];

  /// Ends on the dark page the splash before it and the screens after it use.
  static const List<Color> _darkBackground = [
    Color(0xFF123F37),
    AppColors.darkBackground,
    AppColors.darkSurfaceLowest,
  ];

  Widget _buildFloatingCircle(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
      ),
    );
  }

  Widget _buildPrimaryButton({
    required String textKey,
    required VoidCallback onPressed,
    required IconData icon,
  }) {
    // A white pill would be the brightest thing on a dark screen.
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(
          minHeight: AppControlSizes.standardButtonHeight),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppButtonStyles.radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: dark ? AppColors.primaryFill : Colors.white,
          // The darker brand green: readable on white (4.9:1), and the
          // other way round on dark.
          foregroundColor: dark ? Colors.white : AppColors.primaryFill,
          shape: AppButtonStyles.pillShape,
          minimumSize: AppButtonStyles.pillMinimumSize,
          elevation: 0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // A plain label, so the icon stays beside the words. The button's
            // fixed minimum height already keeps it still.
            Flexible(
              child: Text(
                AppLocalizations.of(context).translate(textKey),
                textAlign: TextAlign.center,
                style: AppTextStyles.buttonText,
              ),
            ),
            const SizedBox(width: 8),
            // The arrow mirrors itself in Arabic.
            Icon(icon, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildSecondaryButton({
    required String textKey,
    required VoidCallback onPressed,
    required IconData icon,
  }) {
    final isRTL = context.isRTL;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(
          minHeight: AppControlSizes.standardButtonHeight),
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          side: BorderSide(
            color: Theme.of(context).brightness == Brightness.dark
                ? AppColors.outlineDark
                : Colors.white,
            width: _borderWidth,
          ),
          shape: AppButtonStyles.pillShape,
          minimumSize: AppButtonStyles.pillMinimumSize,
          backgroundColor: Colors.white.withValues(alpha: 0.1),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                AppLocalizations.of(context).translate(textKey),
                textAlign: TextAlign.center,
                style: AppTextStyles.buttonText.copyWith(color: Colors.white),
              ),
            ),
            const SizedBox(width: 8),
            // Flip the icon horizontally for RTL languages
            Transform.scale(
              scaleX: isRTL ? -1 : 1,
              child: Icon(icon, color: Colors.white, size: 20),
            ),
          ],
        ),
      ),
    );
  }

  /// One width for every outline on this screen, selected or not, so choosing
  /// a language changes colour and nothing else.
  static const double _borderWidth = 1.5;

  Widget _buildLanguageButton({
    required String text,
    required String flag,
    required VoidCallback onPressed,
    required bool isSelected,
  }) {
    final radius = BorderRadius.circular(AppButtonStyles.radius);
    return Semantics(
      button: true,
      selected: isSelected,
      child: InkWell(
        onTap: onPressed,
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(
              minHeight: AppControlSizes.standardButtonHeight),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: isSelected
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.35),
              width: _borderWidth,
            ),
            color: isSelected
                ? Colors.white.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.05),
          ),
          child: Wrap(
            textDirection: TextDirection.ltr,
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              ExcludeSemantics(
                child: Text(flag, style: const TextStyle(fontSize: 18)),
              ),
              Text(
                text,
                textAlign: TextAlign.center,
                style: AppTextStyles.buttonText.copyWith(
                  color: isSelected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.85),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A centred translated text that is always as tall as its tallest
/// translation. The words change with the language; nothing around them moves.
class _SteadyText extends StatelessWidget {
  const _SteadyText(this.textKey, {required this.style});

  final String textKey;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final localization = AppLocalizations.of(context);

    return Stack(
      alignment: Alignment.center,
      children: [
        // The other languages, laid out but not painted or read aloud.
        for (final code in const ['en', 'ar'])
          if (code != localization.locale.languageCode)
            Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Text(
                AppLocalizations.translateFor(code, textKey) ?? '',
                textDirection:
                    code == 'ar' ? TextDirection.rtl : TextDirection.ltr,
                textAlign: TextAlign.center,
                style: style,
              ),
            ),
        Text(
          localization.translate(textKey),
          textAlign: TextAlign.center,
          style: style,
        ),
      ],
    );
  }
}
