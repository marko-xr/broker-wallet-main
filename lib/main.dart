import 'package:broker_wallet/src/views/Screens/ViewDetails/widgets/media_cache_manager.dart';
import 'package:broker_wallet/src/views/Screens/home/search/widgets/image_cache_manager.dart';
import 'package:broker_wallet/src/views/Screens/home/favorites/favorites_service.dart';
import 'package:broker_wallet/src/services/app_access_policy.dart';
import 'package:broker_wallet/src/services/count_cache_service.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' show DateFormat;
import 'package:broker_wallet/src/services/list_refresh_signals.dart';
import 'package:broker_wallet/src/services/offline_data_service.dart';
import 'package:broker_wallet/src/services/optimistic_favorites_service.dart';
import 'package:broker_wallet/src/services/map_data_cache_service.dart';
import 'package:broker_wallet/src/services/map_sdk_warmup.dart';
import 'package:broker_wallet/src/services/analytics_service.dart';
import 'package:broker_wallet/src/viewmodels/notification_viewmodel.dart';
import 'package:broker_wallet/src/services/push/firebase_push_platform.dart';
import 'package:broker_wallet/src/services/push/push_messaging_service.dart';
import 'package:broker_wallet/src/repositories/repository_provider.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/viewmodels/password_recovery_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/subscription_state_controller.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/signup_viewmodel.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/viewmodels/home_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/home/map/map_viewmodel.dart';
import 'src/views/Screens/home/favorites/favorites_item_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:broker_wallet/app.dart';
import 'src/viewmodels/theme_viewmodel.dart';
import 'src/viewmodels/locale_viewmodel.dart';
import 'src/viewmodels/fast_upload_viewmodel.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:broker_wallet/src/services/subscription/payment_navigation.dart';
import 'package:broker_wallet/src/services/web_start_route.dart';
import 'package:broker_wallet/src/services/google_web_sign_in.dart';
import 'package:broker_wallet/src/services/maps_runtime.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:broker_wallet/src/services/media_pick_recovery.dart';
import 'src/services/offline_image_service.dart';
import 'src/services/offline_media_service.dart';
import 'src/services/private_media_backup_exclusions.dart';
import 'src/services/supabase_bootstrap_service.dart';
import 'src/config/supabase_config.dart';
import 'dart:async';
import 'dart:developer' as developer;

/// Startup timeline marker for profile-mode tracing (P1). A no-op in release
/// builds; carries no identifiers.
void _mark(String stage) => developer.Timeline.instantSync('bw.startup.$stage');

// Non-blocking language preloading - runs in background
void _preloadLanguagesAsync() {
  Future.microtask(() async {
    try {
      await AppLocalizations.preloadAllLanguages();
      // Languages preloaded for instant switching (log removed)
    } catch (e) {
      // Language preloading failed (log removed)
      // App continues working, just slower language switching
    }
  });
}

Future<void> initializeAppServices() async {
  WidgetsFlutterBinding.ensureInitialized();
  _mark('binding');
  usePathUrlStrategy();

  // Prices, areas and phone numbers use 0-9 in Arabic too; so do dates.
  DateFormat.useNativeDigitsByDefaultFor('ar', false);

  // Initialize offline image error handling
  OfflineImageService.initialize();

  // The offline lists also read again when the network comes back. Nothing
  // listens until a list is open.
  ListRefreshSignals.instance.useConnectivity();

  // CRITICAL: Preload languages in background - DON'T block app startup
  _preloadLanguagesAsync();

  await Hive.initFlutter();
  _mark('hive-init');
  await SharedPreferences.getInstance();
  _mark('prefs');

  // Android may hand back an Offer/Owner photo or video picked just before it
  // stopped the app. Routed now, before any picker can open, to the form it
  // was picked on and to no other (non-blocking; Android only).
  MediaPickRecovery.reconcileAtStartup();

  // Initialize Supabase using production defaults, with optional --dart-define
  // overrides for staging/testing.
  await SupabaseBootstrapService.initialize();
  _mark('supabase');

  // Initialize caches with timeouts and error handling - don't block startup
  _initializeCachesAsync();

  // Initialize Hive boxes for fast media upload service
  await Hive.openBox('pending_uploads');
  await Hive.openBox('local_media');

  // Initialize Hive boxes for fast profile upload service
  await Hive.openBox('pending_profile_uploads');
  await Hive.openBox('local_profile');
  _mark('upload-boxes');

  // Initialize offline data service for saved items
  try {
    await OfflineDataService.instance.initialize();
  } catch (e) {}
  _mark('offline-data');

  // Initialize offline media service for media caching
  try {
    await OfflineMediaService.instance.initialize();
  } catch (e) {
    // OfflineMediaService init failed (log removed)
  }
  _mark('offline-media');

  // M0.5: on iPhone, mark the private media folders and indexes that exist
  // now as excluded from backup (Android lists them in its backup rules).
  // Non-blocking and best effort; nothing is moved, cleared or deleted.
  unawaited(PrivateMediaBackupExclusions().excludeExisting());

  // Initialize count cache service for instant count display
  try {
    await CountCacheService.instance.initialize();
  } catch (e) {
    // CountCacheService init failed (log removed)
  }
  _mark('count-cache');

  // Register the Favorites cache model's adapter once, globally — this is a
  // type-level registration and does not depend on which box (or which
  // account's box) is opened later.
  Hive.registerAdapter(CachedFavoriteItemAdapter());

  // The Favorites cache is now namespaced per account (see
  // FavoriteService.boxNameForUid) so it is opened lazily, per signed-in uid,
  // by FavoriteService.initializeCache() itself — not eagerly here, since no
  // identity is known yet at this point in startup. The box this used to
  // open unconditionally, under the fixed name 'cached_favorites'
  // (FavoriteService.legacyBoxName), predates that account-isolation fix and
  // must never be opened or read again: doing so would resurface whichever
  // account's data was last cached under it, with no way to confirm it still
  // belongs to whoever is signed in now.
  //
  // It is deliberately left in place rather than deleted: its rows cannot be
  // attributed to an account from the legacy schema alone, so there is
  // nothing safe to migrate, and removing it is not required for isolation —
  // the new implementation is safe purely by never referencing that name
  // again. Deleting it was tried and reverted: it destroyed real,
  // already-cached data on first launch with no security benefit. Leaving it
  // untouched means the first launch of this account-isolation build may
  // still require an authoritative Supabase reload before Favorites paints —
  // preserving the old box does not restore the old instant warm-cache
  // behavior, it only avoids deleting data unnecessarily.

  // Initialize favorites service in background - don't block startup
  _initializeFavoritesServiceAsync();

  // Initialize map data cache in background - don't block startup
  _preloadMapDataAsync();

  // Initialize analytics service in background - don't block startup
  _initializeAnalyticsServiceAsync();

  // Note: Don't clear favorites cache on startup - let it persist for instant loading
  // The cache will be updated as favorites are added/removed
}

// Non-blocking cache initialization
void _initializeCachesAsync() {
  // Run cache initialization in background without blocking
  Future.microtask(() async {
    try {
      await ImageCacheManager().preloadSvgAssets().timeout(
            const Duration(seconds: 5),
            onTimeout: () {},
          );
    } catch (e) {
      // Image cache init failed (log removed)
    }

    try {
      await MediaCacheManager().initializeSvgCache().timeout(
            const Duration(seconds: 5),
            onTimeout: () {},
          );
    } catch (e) {
      // Media cache init failed (log removed)
    }
  });
}

// Non-blocking favorites service initialization
void _initializeFavoritesServiceAsync() {
  Future.microtask(() async {
    try {
      final favoriteService = FavoriteService();
      await favoriteService.initializeCache().timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          // FavoriteService init timed out (log removed)
        },
      );
    } catch (e) {
      // FavoriteService init failed (log removed)
    }
  });
}

// Non-blocking map data preload - runs in background for instant map loading
void _preloadMapDataAsync() {
  // The map loads its data through Supabase when it opens, so this optional
  // preload is skipped when Supabase is the identity/profile authority.
  if (SupabaseConfig.useSupabaseAuth) return;

  Future.microtask(() async {
    try {
      // Wait a bit so the preload does not compete with startup
      await Future.delayed(const Duration(milliseconds: 500));

      final mapDataCache = MapDataCacheService();
      await mapDataCache.preloadMapData().timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          // Map data preload timed out (log removed)
        },
      );
    } catch (e) {
      // Map data preload failed - will load on map open (log removed)
      // Map will still work, just slower first load
    }
  });
}

// Non-blocking analytics service initialization
void _initializeAnalyticsServiceAsync() {
  Future.microtask(() async {
    try {
      await AnalyticsService.instance.initialize().timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          // AnalyticsService init timed out (log removed)
        },
      );
    } catch (e) {
      // AnalyticsService init failed (log removed)
      // Analytics will still work, just without cached data
    }
  });
}

// OFF-2b-2: the whole app (binding, services, runApp) runs in one zone whose
// http.Client() and top-level http calls go through the access policy. This
// is a second layer: the Supabase client and every HTTP-owning service are
// also guarded explicitly.
void main() => http.runWithClient(_main, AppAccessPolicy.newZoneClient);

Future<void> _main() async {
  // A misconfigured public build must fail here, not run on the old quota path.
  final releaseProblem = SupabaseConfig.publicReleaseProblem;
  if (releaseProblem != null) throw StateError(releaseProblem);

  // A browser coming back from Tap's secure page. Taken before routing, which
  // would drop the query on its way through the startup and sign-in gates.
  if (kIsWeb) {
    PaymentReturnStore.capture(Uri.base);
    WebStartRoute.capture(Uri.base);
    // A browser back from Google. Read before Supabase starts: the address
    // is the only place its one-time code exists.
    if (SupabaseConfig.googleSignInWeb) GoogleWebSignInReturn.capture(Uri.base);
  }

  // Whether this build may show Google Maps (docs/GOOGLE_MAPS_KEYS.md). Without
  // a BW_MAPS_ENV selection nothing is asked or loaded. On a phone the native
  // build is asked which key it carries (not waited for here); in a browser
  // Google's script loads while the services start.
  final maps = MapsRuntime.instance.resolve();
  final webMaps = kIsWeb ? maps : null;

  // Ensure all services are initialized before running the app
  await initializeAppServices();
  // Only after a return from Google: which screen it started from.
  if (kIsWeb) await GoogleWebSignInReturn.restoreScreen();
  await webMaps;
  _mark('services');
  // Before runApp, so the first account attach is not missed; not awaited.
  _startPush();

  // Create instances of ViewModels that need to load persistent state
  final localeViewModel = LocaleViewModel();
  final themeViewModel = ThemeViewModel();
  final fastUploadViewModel = FastUploadViewModel();

  // Initialize the fast upload service with timeout - don't block startup
  try {
    await fastUploadViewModel.initialize().timeout(
          const Duration(seconds: 3),
          onTimeout: () => null,
        );
  } catch (e) {
    // FastUploadViewModel init failed (log removed)
  }
  _mark('run-app');

  runApp(
    MultiProvider(
      providers: [
        // Use .value for pre-created instances
        ChangeNotifierProvider.value(value: themeViewModel),
        ChangeNotifierProvider.value(value: localeViewModel),
        ChangeNotifierProvider.value(value: fastUploadViewModel),

        // .create is fine for ViewModels without persistent state to load on start
        // IMPORTANT: AuthViewModel is created lazily when first accessed
        ChangeNotifierProvider(
          create: (_) => AuthViewModel(),
          lazy: true, // This ensures it's only created when first accessed
        ),
        // HomeViewModel must be lazy to avoid backend access before auth is ready
        // Password recovery must be listening before any deep link can arrive,
        // so this one is deliberately not lazy. It observes the repository's
        // existing auth pipeline and adds no second session authority.
        ChangeNotifierProvider(
          create: (_) {
            final repository = RepositoryProvider.instance.authRepository;
            return PasswordRecoveryViewModel(
              gateway: passwordCapabilityOf(repository),
              authRepository: repository,
            );
          },
          lazy: false,
        ),
        ChangeNotifierProvider(
          create: (_) => HomeViewModel(),
          lazy: true,
        ),
        ChangeNotifierProvider(
          create: (_) => SignUpViewModel(),
          lazy: true,
        ),
        ChangeNotifierProvider(
          create: (_) => MapViewViewModel(),
          lazy: true,
        ),

        // OptimisticFavoritesService holds in-memory, account-scoped favorite
        // flags shared across every screen. Unlike the on-disk cache (now
        // namespaced per account), this map is a singleton for the app's
        // whole lifetime, so it must be told when the canonical identity
        // changes — the same reason NotificationViewModel below is a
        // ChangeNotifierProxyProvider rather than a plain one. `??=` (as
        // NotificationViewModel already does) guarantees the same instance
        // is always returned after the first build, so no existing
        // `addListener` subscription is ever lost or recreated.
        ChangeNotifierProxyProvider<AuthViewModel, OptimisticFavoritesService>(
          lazy: true,
          create: (_) => OptimisticFavoritesService(),
          update: (_, authVM, service) {
            service ??= OptimisticFavoritesService();
            service.syncAccountGeneration();
            return service;
          },
        ),
        // The server-confirmed plan of the signed-in account. It follows the
        // canonical identity, so a sign-out or account switch clears it.
        ChangeNotifierProxyProvider<AuthViewModel, SubscriptionStateController>(
          lazy: true,
          create: (_) => SubscriptionStateController(),
          update: (_, authVM, controller) {
            controller ??= SubscriptionStateController();
            if (SupabaseConfig.subscriptionBackendEnabled) {
              controller.attachUser(
                authVM.isPasswordRecoveryActive ? null : authVM.currentUser?.uid,
              );
            }
            return controller;
          },
        ),
        ChangeNotifierProxyProvider<AuthViewModel, NotificationViewModel>(
          lazy: true,
          create: (_) => NotificationViewModel(
            repository: RepositoryProvider.instance.notificationRepository,
            refreshHints: ListRefreshSignals.instance.hints,
          ),
          update: (_, authVM, notifier) {
            notifier ??= NotificationViewModel(
              repository: RepositoryProvider.instance.notificationRepository,
              refreshHints: ListRefreshSignals.instance.hints,
            );
            // Task 03: the iOS app icon badge follows the server-confirmed
            // unread count (the push service clears it on sign-out).
            notifier.onUnreadCount =
                PushMessagingService.current?.showUnreadCount;
            // A recovery session must not start any account-scoped background
            // work. The router already keeps Home unreachable; passing null
            // here means the Realtime notification channel is never opened
            // even if some other surface were to read this provider.
            notifier.attachUser(
              authVM.isPasswordRecoveryActive ? null : authVM.currentUser?.uid,
            );
            PushMessagingService.current?.onForegroundMessage =
                notifier.refreshUnreadCount;
            return notifier;
          },
        ),
        // Notifications N3: keeps this phone's FCM token bound to the
        // signed-in account's current app session (identity is published
        // only after the server confirmed that session) and in the app's
        // language. Signing out unbinds nothing here on purpose: the server
        // re-checks the active session at send time.
        ProxyProvider2<AuthViewModel, LocaleViewModel, _PushAttachment>(
          lazy: false,
          update: (_, authVM, localeVM, previous) {
            PushMessagingService.current?.attach(
              userId: authVM.isPasswordRecoveryActive
                  ? null
                  : authVM.currentUser?.uid,
              languageCode: localeVM.locale.languageCode,
              badgeAllowed: PushMessagingService.badgeAllowedBy(
                authVM.currentUser?.preferences ?? const {},
              ),
            );
            return previous ?? const _PushAttachment();
          },
        ),
      ],
      child: const MyApp(),
    ),
  );

  // The Google Maps SDK freezes the phone's main thread for a moment the first
  // time a map is shown. Do that once, in the background, now that the app is
  // up, so it does not happen while the map page is sliding in.
  unawaited(MapSdkWarmup.start());
}

/// Marker value for the push ProxyProvider; it carries no state.
class _PushAttachment {
  const _PushAttachment();
}

/// Starts FCM on a platform where push is configured (Android today). Not
/// awaited: push must never delay the first frame or block sign-in.
void _startPush() {
  if (!pushSupportedOnThisPlatform) return;
  final push = PushMessagingService(
    platform: FirebasePushPlatform(),
    registrar: SupabasePushRegistrar(),
  )..openInbox = openInboxFromPush;
  PushMessagingService.current = push;
  unawaited(push.start().catchError((Object _) {}));
}
