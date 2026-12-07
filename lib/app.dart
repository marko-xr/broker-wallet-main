import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/auth_wrapper.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/signup_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/login_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/email_verification_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/phone_otp_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/reset_password_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/welcome_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/session_superseded_dialog_host.dart';

import 'package:broker_wallet/src/views/Screens/ViewAdd/add_brokers_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewAdd/add_offers_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewAdd/add_offices_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewAdd/add_owners_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewAdd/add_requested_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewAdd/add_watchmen_view.dart';

import 'package:broker_wallet/src/views/Screens/ViewDetails/brokers_view_details.dart';
import 'package:broker_wallet/src/views/Screens/ViewDetails/offers_view_details.dart';
import 'package:broker_wallet/src/views/Screens/ViewDetails/offices_view_details.dart';
import 'package:broker_wallet/src/views/Screens/ViewDetails/owners_view_details.dart';
import 'package:broker_wallet/src/views/Screens/ViewDetails/requested_view_details.dart';
import 'package:broker_wallet/src/views/Screens/ViewDetails/watchmen_view_details.dart';

import 'package:broker_wallet/src/views/Screens/ViewLists/brokers_list_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewLists/offers_list_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewLists/offices_list_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewLists/owners_list_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewLists/requests_list_view.dart';
import 'package:broker_wallet/src/views/Screens/ViewLists/watchmen_list_view.dart';

import 'package:broker_wallet/src/views/Screens/home/Profile/about_broker_wallet_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/billing_payments_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/contact_us_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/edit_profile_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/export_data_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/feedback_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/info_placeholder_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/help_support_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/legal_information_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/language_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/payment_selection_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/profile_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/security_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/share_app_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/SubscriptionPlan/subscription_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/SubscriptionPlan/subscription_routes.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/subscription_backend_scope.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/my_plan_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/notification_settings_view.dart';
import 'package:broker_wallet/src/data/models/info_placeholder_args.dart';

import 'package:broker_wallet/src/views/Screens/home/Toolkit/combine_pdfs_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Toolkit/image_to_pdf_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Toolkit/scanner_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Toolkit/signature/signature_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Toolkit/toolkit_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Toolkit/uae_links_view.dart';

import 'package:broker_wallet/src/views/Screens/home/favorites/favorites_view.dart';
import 'package:broker_wallet/src/views/Screens/home/map/map_view.dart';
import 'package:broker_wallet/src/views/Screens/home/quotation/add_quotation_view.dart';
import 'package:broker_wallet/src/views/Screens/home/quotation/list_quotation_view.dart';
import 'package:broker_wallet/src/views/Screens/home/search/search_view.dart';
import 'package:broker_wallet/src/views/Screens/home_view.dart';
import 'package:broker_wallet/src/views/Screens/home/analytics/analytics_view.dart';
import 'package:broker_wallet/src/views/Screens/home/notifications/notifications_list_view.dart';
import 'package:broker_wallet/src/views/Screens/home/notifications/match_details_view.dart';

import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/services/google_web_sign_in.dart';
import 'package:broker_wallet/src/services/subscription/payment_navigation.dart';
import 'package:broker_wallet/src/services/web_start_route.dart';
import 'package:broker_wallet/src/services/ScreenServices/offer_service.dart';
import 'package:broker_wallet/src/services/ScreenServices/request_service.dart';

import 'package:broker_wallet/src/common/enums/add_brokers_mode.dart';
import 'package:broker_wallet/src/common/enums/add_offers_mode.dart';
import 'package:broker_wallet/src/common/enums/add_offices_mode.dart';
import 'package:broker_wallet/src/common/enums/add_owners_mode.dart';
import 'package:broker_wallet/src/common/enums/add_requested_mode.dart';
import 'package:broker_wallet/src/common/enums/add_watchmen_mode.dart';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/routes/app_routes.dart';
import 'package:broker_wallet/src/common/themes/app_theme.dart';

import 'package:broker_wallet/src/data/models/ScreensModel/brokers_model.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/offers_model.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/offices_model.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/owners_model.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/request_model.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/watchmen_model.dart';

import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/password_recovery_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/locale_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/SubscriptionPlan/subscription_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/theme_viewmodel.dart';
import 'package:broker_wallet/src/data/models/phone_otp_args.dart';
import 'package:broker_wallet/src/widgets/brand_splash/brand_splash_gate.dart';
import 'package:broker_wallet/src/views/Widgets/fade_through_page.dart';
import 'package:broker_wallet/src/views/Screens/home/notifications/notification_target_resolver.dart';

// ===== Global navigator key (kept global for dialogs/global nav helpers) =====
final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'root');

/// Opens the notification inbox after a push tap. The inbox is read again
/// under RLS for the signed-in account, and its rows lead on only through the
/// validated routes; a push never opens a record directly. Called only once
/// the user is signed in; it waits (about five seconds at most) until the
/// router has left the start-up gate, the sign-in screens, the verification
/// flows and any password recovery, then gives up rather than navigate over
/// them.
void openInboxFromPush([int attempt = 0]) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = rootNavigatorKey.currentContext;
    final path = context == null
        ? null
        : GoRouter.of(context).routerDelegate.currentConfiguration.uri.path;
    if (path == null || routeAccessFor(path) != RouteAccess.protected) {
      if (attempt < 20) {
        Future<void>.delayed(const Duration(milliseconds: 250),
            () => openInboxFromPush(attempt + 1));
      }
      return;
    }
    GoRouter.of(context!).push('/notifications');
  });
  WidgetsBinding.instance.scheduleFrame();
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    final authVM = Provider.of<AuthViewModel>(context, listen: false);
    final recoveryVM =
        Provider.of<PasswordRecoveryViewModel>(context, listen: false);
    _router = _createRouter(authVM, recoveryVM);
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<ThemeViewModel, LocaleViewModel>(
      builder: (context, themeVM, localeVM, _) {
        final locale = localeVM.locale;
        final isRTL = locale.languageCode == 'ar';

        return MaterialApp.router(
          // Generate the title lazily via onGenerateTitle so Localizations are
          // available in the provided context. Calling AppLocalizations.of
          // directly here can return null because MaterialApp hasn't created
          // the Localizations widgets yet.
          onGenerateTitle: (ctx) =>
              AppLocalizations.of(ctx).translate('appName'),
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeVM.themeMode,
          locale: locale,
          routerConfig: _router,
          supportedLocales: const [
            Locale('en'),
            Locale('ar'),
          ],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          // Restore explicit fallback so device locales like ar_AE resolve cleanly
          localeResolutionCallback: (deviceLocale, supported) {
            if (deviceLocale == null) return supported.first;
            for (final s in supported) {
              if (s.languageCode == deviceLocale.languageCode) return s;
            }
            return supported.first;
          },
          // Centralized Directionality + SafeArea (matches your original intent)
          builder: (context, child) {
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.systemBars(Theme.of(context).brightness),
              child: Directionality(
                textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
                child: Selector2<AuthViewModel, PasswordRecoveryViewModel, ({
                  AuthStatus status,
                  bool sessionCheckUnavailable,
                  bool passwordRecoveryActive,
                })>(
                  selector: (_, auth, recovery) => (
                    status: auth.status,
                    sessionCheckUnavailable: auth.isSessionCheckUnavailable,
                    passwordRecoveryActive:
                        auth.isPasswordRecoveryActive || recovery.holdsRoute,
                  ),
                  builder: (context, startup, app) => BrandSplashRouteBuilder(
                    listenable: _router.routerDelegate,
                    builder: (context, app) {
                      final loc = AppLocalizations.of(context);
                      return BrandSplashGate(
                        stage: startupSplashStage(
                          _router.routerDelegate.currentConfiguration,
                          status: startup.status,
                          sessionCheckUnavailable: startup.sessionCheckUnavailable,
                          passwordRecoveryActive: startup.passwordRecoveryActive,
                        ),
                        title: loc.translate('appName'),
                        tagline: loc.translate('appTagline'),
                        child: app!,
                      );
                    },
                    child: app,
                  ),
                  child: SafeArea(
                    top: false,
                    bottom: true,
                    left: false,
                    right: false,
                    child: SubscriptionBackendScope(
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Determines what the launch overlay can reveal from the router's accepted
/// configuration. It never navigates or grants access to a route.
@visibleForTesting
BrandSplashStage startupSplashStage(
  RouteMatchList configuration, {
  required AuthStatus status,
  required bool sessionCheckUnavailable,
  required bool passwordRecoveryActive,
}) {
  if (configuration.isError) return BrandSplashStage.destination;
  if (configuration.isEmpty) return BrandSplashStage.waiting;
  final path = configuration.uri.path;
  if (resolveAuthRedirect(
        status,
        path,
        passwordRecoveryActive: passwordRecoveryActive,
      ) !=
      null) {
    // The auth or recovery notifier may update before the router applies its
    // new match. Keep that stale destination covered until the redirect lands.
    return BrandSplashStage.waiting;
  }
  if (path == '/') {
    return sessionCheckUnavailable
        ? BrandSplashStage.showRetry
        : BrandSplashStage.waiting;
  }
  return BrandSplashStage.destination;
}

/// Logged-out entry screens.
const _authRoutes = <String>{
  '/welcome',
  '/sign-up',
  '/sign-in',
};

/// The Supabase password-recovery destination. Guarded, never linked to.
const String _resetPasswordRoute = '/reset-password';

/// Flows that own their own routing and are deliberately exempt.
const _selfRoutedFlows = <String>{
  '/email-verification',
  '/phone-otp',
};

/// Routes reviewed as reachable without a session. Empty: adding one is an
/// owner decision (AUTH-ROUTE-1, tracker §7BF).
const _publicRoutes = <String>{};

/// Who may be on a route (AUTH-ROUTE-1, tracker §7BF).
///
/// Only the exempt classes are listed, by exact path; every other path —
/// declared now or later, matched or not, nested or parameterized — is
/// [protected]. A route needs no entry here to be protected.
enum RouteAccess {
  /// `/`: the bootstrap gate.
  bootstrap,

  /// Welcome, Sign In and Sign Up: for signed-out users.
  authEntry,

  /// Email and phone verification: they route themselves.
  verification,

  /// The password-recovery destination.
  recovery,

  /// Reachable without a session (none today; see [_publicRoutes]).
  public,

  /// Requires an authorized session.
  protected,
}

/// Classifies [path] by exact match after dropping trailing slashes, so a
/// near-miss of an exempt route (`/sign-in/x`, `/welcome-old`) is protected.
@visibleForTesting
RouteAccess routeAccessFor(String path) {
  var p = path.isEmpty ? '/' : path;
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  if (p == '/') return RouteAccess.bootstrap;
  if (_authRoutes.contains(p)) return RouteAccess.authEntry;
  if (_selfRoutedFlows.contains(p)) return RouteAccess.verification;
  if (p == _resetPasswordRoute) return RouteAccess.recovery;
  if (_publicRoutes.contains(p)) return RouteAccess.public;
  return RouteAccess.protected;
}

/// The single authentication navigation authority.
///
/// AuthWrapper, SignInView and SignUpView each used to schedule their own
/// post-frame `context.go` in addition to this redirect, so one auth
/// transition could be acted on by several authorities at once. They no longer
/// navigate; this function decides every general auth transition, and it is a
/// top-level pure function so the real routing rules are directly testable.
///
/// [status] is bootstrap state. Auth *operation* state (a sign-in in flight)
/// is deliberately not an input here.
///
/// [passwordRecoveryActive] is true only while a Supabase password recovery is
/// unresolved. A recovery link produces a genuine session, so without this
/// input the ordinary rules below would send the user straight to `/home` and
/// the reset screen could never appear. It defaults to false, which is exactly
/// the behaviour this function had before recovery existed.
/// The eight Home list screens open with a Material "fade through": Home is
/// covered first, then the list fades in, so the two never show together
/// (chosen on device by the owner, 2026-11-20).
Page<void> _listScreenPage(GoRouterState state, Widget child) =>
    FadeThroughPage<void>(key: state.pageKey, child: child);

String? resolveAuthRedirect(
  AuthStatus status,
  String currentPath, {
  bool passwordRecoveryActive = false,
}) {
  // The recovery gate is evaluated FIRST, ahead of the bootstrap gate.
  //
  // A password-recovery session is a real Supabase session, so every rule below
  // would happily treat it as a normal login and route it to Home. It is also
  // known before bootstrap resolves — it is restored from the persisted marker
  // and from the auth event itself — so deferring it to the bootstrap gate is
  // what let Home appear for a moment on a real device. While a recovery is
  // unresolved there is exactly one reachable screen.
  final access = routeAccessFor(currentPath);
  if (passwordRecoveryActive) {
    return access == RouteAccess.recovery ? null : _resetPasswordRoute;
  }

  // Bootstrap must resolve before any application or auth route is selected.
  if (status == AuthStatus.unknown) {
    return access == RouteAccess.bootstrap ? null : '/';
  }

  // AUTH-ROUTE-1: protected by default. The authorization input is the
  // resolved session today; OFF-2b-4 adds a valid offline admission as a
  // second way to be authorized here, never a weaker one.
  final isAuthenticated = status == AuthStatus.authenticated;

  return switch (access) {
    // Without an active recovery the reset screen is not a place anyone may
    // be. This is what stops it being opened as ordinary authenticated
    // navigation. A finished or cancelled recovery always lands on Sign In
    // rather than Welcome or Home: the password just changed, so the next
    // step is to use it.
    RouteAccess.recovery => isAuthenticated ? '/home' : '/sign-in',
    // These flows manage their own routing.
    RouteAccess.verification => null,
    // The root path is the bootstrap gate only. Once bootstrap has resolved,
    // this redirect is the single authority that leaves it — AuthWrapper no
    // longer navigates, so both outcomes must be sent onward from here or the
    // app would remain on the splash gate indefinitely.
    RouteAccess.bootstrap => isAuthenticated ? '/home' : '/welcome',
    // Authenticated users never sit on an auth screen. This is also what
    // carries them off `/sign-in` once the session resolves after a login.
    RouteAccess.authEntry => isAuthenticated ? '/home' : null,
    RouteAccess.public => null,
    // Every other route, including one added later or not matched at all.
    RouteAccess.protected => isAuthenticated ? null : '/welcome',
  };
}

/// Stable location for an Offer Details route.
String offerDetailsLocation(String offerId) =>
    '/offers-details-by-id/${Uri.encodeComponent(offerId)}';

/// Compatibility redirect for the former extra-only route.
///
/// A surviving model is used only for its identity. Missing or malformed
/// arguments return to the root bootstrap gate, where the existing auth,
/// recovery, and account-deletion policy selects the safe destination.
String redirectLegacyOfferDetailsRoute(GoRouterState state) {
  final extra = state.extra;
  final offerId = extra is OfferModel ? extra.id?.trim() : null;
  if (offerId == null || offerId.isEmpty) return '/';
  return offerDetailsLocation(offerId);
}

/// Selects a matching optional model for immediate rendering.
///
/// The ID in the route remains authoritative. A missing or mismatched extra
/// is ignored so it can never display a different Offer.
OfferModel? matchingOfferDetailsExtra(Object? extra, String offerId) {
  if (extra is! OfferModel || extra.id?.trim() != offerId) return null;
  return extra;
}

/// Builder for the canonical ID-based Offer Details route.
Widget buildOfferDetailsByIdRoute(
  BuildContext context,
  GoRouterState state,
) {
  final offerId = state.pathParameters['id']?.trim() ?? '';
  final initialOffer = matchingOfferDetailsExtra(state.extra, offerId);
  if (initialOffer != null) {
    // Models supplied by lists/search/favorites are intentionally not treated
    // as fully resolved. The details screen performs its normal authoritative
    // refresh (or uses its existing short-lived resolved cache).
    return OffersDetailsView(offer: initialOffer);
  }
  return OfferDetailsLoader(offerId: offerId);
}

/// Builder for `/phone-otp`. GoRouter rebuilds the pushed route from its
/// serialized copy on every auth notification, so the arguments arrive either
/// as [PhoneOtpArgs] or as its JSON map; both open the code screen.
Widget buildPhoneOtpRoute(BuildContext context, GoRouterState state) {
  final args = PhoneOtpArgs.fromRouteExtra(state.extra);
  // No number means there is no pending code to verify (for example after
  // the process was restarted): start again from Sign in.
  if (args == null) return const SignInView();
  return PhoneOtpView(args: args);
}

/// The app's real router, so a test can see every declared route. Nothing is
/// built until a page is shown.
@visibleForTesting
GoRouter createAppRouterForTesting(
  AuthViewModel authViewModel,
  PasswordRecoveryViewModel passwordRecoveryViewModel,
) =>
    _createRouter(authViewModel, passwordRecoveryViewModel);

GoRouter _createRouter(
  AuthViewModel authViewModel,
  PasswordRecoveryViewModel passwordRecoveryViewModel,
) {
  // Per-branch navigator keys (local is fine)
  final homeNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'homeBranch');
  final searchNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'searchBranch');
  final favoritesNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'favoritesBranch');
  final profileNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'profileBranch');

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    // Both inputs to `resolveAuthRedirect` must be able to re-run it. Merging
    // them keeps GoRouter the single navigation authority instead of giving
    // password recovery a router of its own.
    refreshListenable: Listenable.merge(
      [authViewModel, passwordRecoveryViewModel],
    ),
    redirect: (context, state) {
      // Two sources, and deliberately so. `AuthViewModel` answers for a live
      // recovery *session* and publishes that answer in the same notification
      // as the session itself, which is what removes the race. The view model
      // answers only for a recovery that has no session at all — a dead link —
      // where there is nothing for the router to mistake for a login.
      final recovering = authViewModel.isPasswordRecoveryActive ||
          passwordRecoveryViewModel.holdsRoute;
      final signedIn =
          authViewModel.status == AuthStatus.authenticated && !recovering;
      // A browser back from Google: held on the start gate while its code is
      // finished, then, without a session, on the screen it started from.
      // The recovery gate is never changed by it.
      final target = GoogleWebSignInReturn.redirectFor(
        state.uri.path,
        resolveAuthRedirect(
          authViewModel.status,
          state.uri.path,
          passwordRecoveryActive: recovering,
        ),
        recovering: recovering,
        completing: authViewModel.isCompletingGoogleWebSignIn,
        signedIn: signedIn,
        sessionSupersededNotice: authViewModel.hasSessionSupersededNotice,
      );
      if (target != null) {
        // A refreshed browser goes back to its page, not to Home. Its route
        // is then checked by this same redirect.
        if (target != '/home' || !signedIn) return target;
        return PaymentReturnStore.redirectFor(target, isAuthenticated: true) ??
            WebStartRoute.pending ??
            target;
      }
      if (signedIn) WebStartRoute.arrived(state.uri.path);
      // The auth gates always win; only then may a browser finish its return
      // from Tap, whose result the server still verifies.
      return PaymentReturnStore.redirectFor(
        state.uri.path,
        isAuthenticated: signedIn,
      );
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const AuthWrapper(),
      ),
      // A browser's return from Google. Never a page: the app finishes the
      // sign-in from what `main` read off this address, and everyone is sent
      // on to the start gate (protected like any other path).
      GoRoute(
        path: SupabaseConfig.googleWebCallbackPath,
        redirect: (context, state) => '/',
      ),
      GoRoute(
        path: '/welcome',
        builder: (context, state) => SessionSupersededDialogHost(
          authViewModel: authViewModel,
          child: const WelcomeView(),
        ),
      ),
      GoRoute(
        path: '/sign-up',
        builder: (context, state) => const SignUpView(),
      ),
      GoRoute(
        path: '/sign-in',
        builder: (context, state) => const SignInView(),
      ),
      GoRoute(
        path: '/phone-otp',
        builder: buildPhoneOtpRoute,
      ),

      GoRoute(
        path: _resetPasswordRoute,
        builder: (context, state) => const ResetPasswordView(),
      ),

      GoRoute(
        path: '/email-verification',
        builder: (context, state) {
          final email = state.extra as String? ?? '';
          return EmailVerificationView(email: email);
        },
      ),

      // ===== Main tabs with bottom navigation (with fade transition restored) =====
      StatefulShellRoute.indexedStack(
        pageBuilder: (context, state, navigationShell) => CustomTransitionPage(
          key: state.pageKey,
          child: MainScaffold(navigationShell: navigationShell),
          transitionDuration: const Duration(milliseconds: 150),
          reverseTransitionDuration: const Duration(milliseconds: 150),
          transitionsBuilder: (context, anim, secAnim, child) => FadeTransition(
            opacity: CurvedAnimation(
              parent: anim,
              curve: Curves.easeInOut,
            ),
            child: child,
          ),
        ),
        builder: (context, state, navigationShell) {
          // Fallback if CustomTransitionPage isn’t used for some reason
          return MainScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            navigatorKey: homeNavigatorKey,
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeView(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: searchNavigatorKey,
            routes: [
              GoRoute(
                path: '/search',
                builder: (context, state) => const SearchView(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: favoritesNavigatorKey,
            routes: [
              GoRoute(
                path: '/favorites',
                builder: (context, state) => const FavoritesView(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: profileNavigatorKey,
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const ProfileView(),
              ),
            ],
          ),
        ],
      ),

      // ===== Standalone list screens =====
      // They open with a fade through: see _listScreenPage.
      GoRoute(
        path: '/requested-list',
        pageBuilder: (context, state) =>
            _listScreenPage(state, const RequestedListView()),
      ),
      GoRoute(
        path: '/offers-list',
        pageBuilder: (context, state) =>
            _listScreenPage(state, const OffersListView()),
      ),
      GoRoute(
        path: '/owners-list',
        pageBuilder: (context, state) =>
            _listScreenPage(state, const OwnersListView()),
      ),
      GoRoute(
        path: '/offices-list',
        pageBuilder: (context, state) =>
            _listScreenPage(state, const OfficesListView()),
      ),
      GoRoute(
        path: '/watchmen-list',
        pageBuilder: (context, state) =>
            _listScreenPage(state, const WatchmenListView()),
      ),
      GoRoute(
        path: '/brokers-list',
        pageBuilder: (context, state) =>
            _listScreenPage(state, const BrokersListView()),
      ),
      GoRoute(
        path: '/toolkit-list',
        pageBuilder: (context, state) =>
            _listScreenPage(state, const ToolkitView()),
      ),
      GoRoute(
        path: '/quotation-list',
        pageBuilder: (context, state) =>
            _listScreenPage(state, const QuotationListView()),
      ),
      GoRoute(
        path: '/map-view',
        builder: (context, state) => const MapViewScreen(),
      ),
      GoRoute(
        path: '/analytics',
        builder: (context, state) => const AnalyticsView(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsListView(),
      ),
      GoRoute(
        path: '/notification-settings',
        builder: (context, state) => const NotificationSettingsView(),
      ),
      GoRoute(
        path: '/match-details',
        builder: (context, state) {
          final data = state.extra as Map<String, dynamic>?;
          return MatchDetailsView(
            requestId: data?['requestId'] ?? '',
            offerId: data?['offerId'] ?? '',
            matchScore: data?['matchScore'] as double?,
          );
        },
      ),

      // ===== Add screens =====
      GoRoute(
        path: '/add-requested',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final id = state.uri.queryParameters['id'];
          final data = state.extra as RequestModel?;
          final selected =
              mode == 'edit' ? AddRequestedMode.edit : AddRequestedMode.add;
          return AddRequestedView(
            mode: selected,
            requestId: id,
            requestData: data,
          );
        },
      ),
      GoRoute(
        path: '/add-offers',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final id = state.uri.queryParameters['id'];
          final data = state.extra as OfferModel?;
          final selected =
              mode == 'edit' ? AddOffersMode.edit : AddOffersMode.add;
          return AddOffersView(
            mode: selected,
            offerId: id,
            offerData: data,
          );
        },
      ),
      GoRoute(
        path: '/add-owners',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final id = state.uri.queryParameters['id'];
          final data = state.extra as OwnerModel?;
          final selected =
              mode == 'edit' ? AddOwnersMode.edit : AddOwnersMode.add;
          return AddOwnersView(
            mode: selected,
            ownerId: id,
            ownerData: data,
          );
        },
      ),
      GoRoute(
        path: '/add-offices',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final id = state.uri.queryParameters['id'];
          final data = state.extra as OfficeModel?;
          final selected =
              mode == 'edit' ? AddOfficesMode.edit : AddOfficesMode.add;
          return AddOfficesView(
            mode: selected,
            officeId: id,
            officeData: data,
          );
        },
      ),
      GoRoute(
        path: '/add-watchmen',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final id = state.uri.queryParameters['id'];
          final data = state.extra as WatchmenModel?;
          final selected =
              mode == 'edit' ? AddWatchmenMode.edit : AddWatchmenMode.add;
          return AddWatchmenView(
            mode: selected,
            watchmenId: id,
            watchmenData: data,
          );
        },
      ),
      GoRoute(
        path: '/add-brokers',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final id = state.uri.queryParameters['id'];
          final data = state.extra as BrokerModel?;
          final selected =
              mode == 'edit' ? AddBrokersMode.edit : AddBrokersMode.add;
          return AddBrokersView(
            mode: selected,
            brokerId: id,
            brokerData: data,
          );
        },
      ),
      GoRoute(
        path: '/add-quotation',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final id = state.uri.queryParameters['id'];
          return AddQuotationView(
            quotationId: mode == 'edit' && id != null && id.isNotEmpty
                ? id
                : null,
          );
        },
      ),

      // ===== Details screens =====
      GoRoute(
        path: '/requested-details',
        builder: (context, state) {
          final request = state.extra as RequestModel;
          return RequestDetailsView(request: request);
        },
      ),
      // Route for navigating by ID (used by notifications)
      GoRoute(
        path: '/requested-details-by-id/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return _RequestDetailsLoader(requestId: id);
        },
      ),
      GoRoute(
        path: '/offers-details',
        redirect: (context, state) => redirectLegacyOfferDetailsRoute(state),
      ),
      // Canonical route for all Offer Details navigation.
      GoRoute(
        path: '/offers-details-by-id/:id',
        builder: buildOfferDetailsByIdRoute,
      ),
      // Opened from a follow-up reminder in the inbox. The screen starts its
      // fade through (as the Home list screens do) at once and finds its
      // record while the motion plays, so there is no wait before it moves
      // and no loading screen when the record is on the phone. Not found:
      // the regular by-id screen, with its "not found" state.
      GoRoute(
        path: '$notificationRequestRoute/:id',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']?.trim() ?? '';
          final lookup = NotificationRecordLookup.forAccount(
              authViewModel.currentUser?.uid);
          return FadeThroughPage<void>(
            key: state.pageKey,
            child: NotificationRecordScreen<RequestModel>(
              find: () => lookup.findRequest(id),
              details: (request) => RequestDetailsView(request: request),
              fallback: (_) => _RequestDetailsLoader(requestId: id),
            ),
          );
        },
      ),
      GoRoute(
        path: '$notificationOfferRoute/:id',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']?.trim() ?? '';
          final lookup = NotificationRecordLookup.forAccount(
              authViewModel.currentUser?.uid);
          return FadeThroughPage<void>(
            key: state.pageKey,
            child: NotificationRecordScreen<OfferModel>(
              find: () => lookup.findOffer(id),
              // Like a list-supplied Offer: the screen refreshes it itself.
              details: (offer) => OffersDetailsView(offer: offer),
              fallback: (_) => OfferDetailsLoader(offerId: id),
            ),
          );
        },
      ),
      GoRoute(
        path: '/owners-details',
        builder: (context, state) {
          final owner = state.extra as OwnerModel;
          return OwnersDetailsView(owner: owner);
        },
      ),
      GoRoute(
        path: '/offices-details',
        builder: (context, state) {
          final office = state.extra as OfficeModel;
          return OfficesDetailsView(office: office);
        },
      ),
      GoRoute(
        path: '/watchmen-details',
        builder: (context, state) {
          final watchmen = state.extra as WatchmenModel;
          return WatchmenDetailsView(watchmen: watchmen);
        },
      ),
      GoRoute(
        path: '/brokers-details',
        builder: (context, state) {
          final broker = state.extra as BrokerModel;
          return BrokersDetailsView(broker: broker);
        },
      ),

      // ===== Toolkit & Profile (standalone) =====
      GoRoute(
        path: '/scanner',
        builder: (context, state) => const ScannerView(),
      ),
      GoRoute(
        path: '/signature',
        builder: (context, state) => const SignatureScreen(),
      ),
      GoRoute(
        path: '/imageToPdf',
        builder: (context, state) => const ImageToPdfView(),
      ),
      GoRoute(
        path: '/combine-pdfs',
        builder: (context, state) => const CombinePdfsView(),
      ),
      GoRoute(
        path: '/uae-links',
        builder: (context, state) => const UAELinksView(),
      ),
      GoRoute(
        path: '/language',
        builder: (context, state) => const LanguageView(),
      ),
      GoRoute(
        path: '/edit-profile',
        builder: (context, state) => const EditProfileView(),
      ),
      GoRoute(
        path: '/help-support',
        builder: (context, state) => const HelpSupportView(),
      ),
      GoRoute(
        path: '/security',
        builder: (context, state) => const SecurityView(),
      ),
      GoRoute(
        path: '/privacy-policy',
        builder: (context, state) => const PrivacyPolicyView(),
      ),
      GoRoute(
        path: '/terms-conditions',
        builder: (context, state) => const TermsConditionsView(),
      ),
      GoRoute(
        path: '/subscription',
        builder: (context, state) => const SubscriptionView(),
      ),
      GoRoute(
        path: '/my-plan',
        builder: (context, state) => const MyPlanView(),
      ),
      GoRoute(
        path: '/billing-payments',
        builder: (context, state) => const BillingPaymentsView(),
      ),
      ...subscriptionProfileRoutes(),
      GoRoute(
        path: '/export-data',
        builder: (context, state) => const ExportDataView(),
      ),
      GoRoute(
        path: '/payment-selection/:plan',
        builder: (context, state) {
          final planName = state.pathParameters['plan'] ?? 'monthly';
          final plan = planName == 'monthly'
              ? SubscriptionPlan.monthly
              : SubscriptionPlan.yearly;
          return PaymentSelectionView(selectedPlan: plan);
        },
      ),
      GoRoute(
        path: '/feedback',
        builder: (context, state) => const FeedbackView(),
      ),
      GoRoute(
        path: '/share-app',
        builder: (context, state) => const ShareAppView(),
      ),
      GoRoute(
        path: '/about',
        builder: (context, state) => const AboutBrokerWalletView(),
      ),
      GoRoute(
        path: '/contact-us',
        builder: (context, state) => const ContactUsView(),
      ),
      GoRoute(
        path: '/info-placeholder',
        builder: (context, state) {
          final args = state.extra is InfoPlaceholderArgs
              ? state.extra as InfoPlaceholderArgs
              : const InfoPlaceholderArgs(title: '', message: '');
          return InfoPlaceholderView(args: args);
        },
      ),
    ],
  );
}

typedef OfferDetailsLoad = Future<OfferModel?> Function(String offerId);
typedef LoadedOfferDetailsBuilder = Widget Function(
  BuildContext context,
  OfferModel offer,
  bool initialOfferIsResolved,
);

/// Loads an Offer's authoritative core fields through the existing authorized
/// ID-based service path. Private media is resolved by [OffersDetailsView]
/// after the screen is usable, so signed-URL latency cannot block navigation.
///
/// The optional callbacks are narrow test seams; production always uses
/// [OfferService.getOfferMetadata] and [OffersDetailsView].
class OfferDetailsLoader extends StatefulWidget {
  const OfferDetailsLoader({
    super.key,
    required this.offerId,
    this.loadOffer,
    this.detailsBuilder,
  });

  final String offerId;
  final OfferDetailsLoad? loadOffer;
  final LoadedOfferDetailsBuilder? detailsBuilder;

  @override
  State<OfferDetailsLoader> createState() => _OfferDetailsLoaderState();
}

class _OfferDetailsLoaderState extends State<OfferDetailsLoader> {
  late Future<OfferModel?> _offerFuture;

  @override
  void initState() {
    super.initState();
    _offerFuture = _loadOffer();
  }

  Future<OfferModel?> _loadOffer() async {
    final offerId = widget.offerId.trim();
    if (offerId.isEmpty) return null;

    final loader = widget.loadOffer ?? OfferService().getOfferMetadata;
    final offer = await loader(offerId);
    // The route ID is authoritative even if a defective/custom data source
    // were ever to return a different row.
    return offer?.id?.trim() == offerId ? offer : null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<OfferModel?>(
      future: _offerFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _OfferDetailsMetadataLoading();
        }

        if (snapshot.hasError || snapshot.data == null) {
          final loc = AppLocalizations.of(context);
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 16),
                  Text(
                    loc.translate('offerNotFound'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/home');
                      }
                    },
                    child: Text(loc.translate('goBack')),
                  ),
                ],
              ),
            ),
          );
        }

        final offer = snapshot.data!;
        final detailsBuilder = widget.detailsBuilder;
        if (detailsBuilder != null) {
          return detailsBuilder(context, offer, true);
        }
        return OffersDetailsView(
          offer: offer,
          initialOfferIsResolved: true,
        );
      },
    );
  }
}

/// A themed, localized metadata loading state for an ID-only Offer route.
///
/// This is intentionally not the image-loading state. Once the authorized
/// Offer row resolves, the real details layout renders immediately and media
/// continues independently inside its header.
class _OfferDetailsMetadataLoading extends StatelessWidget {
  const _OfferDetailsMetadataLoading();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final loc = AppLocalizations.of(context);
    final placeholder = colors.surfaceContainerHighest;

    return Scaffold(
      backgroundColor: colors.page,
      appBar: AppBar(backgroundColor: colors.page),
      body: Semantics(
        label: loc.translate('loading'),
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 180,
                decoration: BoxDecoration(
                  color: placeholder,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: CircularProgressIndicator(color: colors.primary),
                ),
              ),
              const SizedBox(height: 24),
              Container(
                height: 22,
                width: 180,
                decoration: BoxDecoration(
                  color: placeholder,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                height: 84,
                decoration: BoxDecoration(
                  color: placeholder,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                loc.translate('loading'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Loader widget that fetches a request by ID and displays the details view
class _RequestDetailsLoader extends StatefulWidget {
  const _RequestDetailsLoader({required this.requestId});
  final String requestId;

  @override
  State<_RequestDetailsLoader> createState() => _RequestDetailsLoaderState();
}

class _RequestDetailsLoaderState extends State<_RequestDetailsLoader> {
  late Future<RequestModel?> _requestFuture;
  final _requestService = RequestService();

  @override
  void initState() {
    super.initState();
    _requestFuture = _requestService.getRequest(widget.requestId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RequestModel?>(
      future: _requestFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError || snapshot.data == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 16),
                  Text(
                    AppLocalizations.of(context).translate('requestNotFound'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => context.pop(),
                    child:
                        Text(AppLocalizations.of(context).translate('goBack')),
                  ),
                ],
              ),
            ),
          );
        }

        return RequestDetailsView(request: snapshot.data!);
      },
    );
  }
}
