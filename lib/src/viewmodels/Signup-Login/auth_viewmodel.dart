import 'package:flutter/foundation.dart';
import 'dart:async';

import 'package:broker_wallet/src/repositories/repository_provider.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/data/models/user_model.dart';
import 'package:broker_wallet/src/repositories/user_repository.dart';
import 'package:broker_wallet/src/repositories/supabase_user_repository.dart'
    show ProfileImageUrlResolver;
import 'package:broker_wallet/src/services/account_deletion_service.dart'
    show
        AccountDeletionConvergence,
        AccountDeletionSession,
        AccountExistence,
        AccountExistenceProbe;
import 'package:broker_wallet/src/services/account_deletion_state_store.dart';
import 'package:broker_wallet/src/services/app_session_check_outcome.dart'
    show AppSessionCheckProgress;
import 'package:broker_wallet/src/services/deleted_account_local_data_cleaner.dart';
import 'package:broker_wallet/src/services/google_web_sign_in.dart';
import 'package:broker_wallet/src/services/offline_auth_service.dart';
import 'package:broker_wallet/src/services/offline_media_service.dart';
import 'package:broker_wallet/src/services/offer_media_session.dart';
import 'package:broker_wallet/src/services/r2_profile_upload_service.dart';
import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/views/Screens/ViewDetails/widgets/media_cache_manager.dart'
    show MediaCacheManager;
import 'package:broker_wallet/src/views/Screens/home/favorites/favorites_service.dart'
    show FavoriteService;
import 'package:image_picker/image_picker.dart' show XFile;

/// Bootstrap / session status.
///
/// Resolved from the authoritative Supabase session identity alone. It never
/// waits on `public.profiles` hydration or on Cloudflare R2 signed-image
/// resolution, and there is no timer that guesses at it.
enum AuthStatus { unknown, authenticated, unauthenticated }

/// Auth operation in progress. Deliberately separate from [AuthStatus]: a
/// sign-in that is still running is an operation, not an unresolved bootstrap.
enum AuthOperation { idle, signingIn, signingUp, signingOut }

/// Progress of `public.profiles` hydration for the authenticated session.
/// Reported independently of [AuthStatus] — a failed or slow profile read
/// never demotes an authenticated session.
enum ProfileHydrationStatus { unresolved, resolving, resolved, failed }

/// Presentation-only description of where the current user's avatar should be
/// drawn from. Never persisted, never sent to Supabase.
///
/// [mediaId] is the canonical `public.profiles.profile_media_id` and is the
/// stable cache identity. [signedUrl] is a short-lived R2 read URL and is a
/// fetch mechanism only — it must never be treated as identity, because its
/// signature and expiry query parameters rotate on every resolution.
@immutable
class ProfileImageSource {
  const ProfileImageSource({
    this.mediaId,
    this.signedUrl,
    this.localFilePath,
  });

  final String? mediaId;
  final String? signedUrl;

  /// An image the user picked and saved, shown while its upload is still in
  /// flight. Device-local and presentation-only: it takes precedence over the
  /// other sources, is never written into `UserModel.profileImageUrl`, and is
  /// never persisted or sent anywhere.
  final String? localFilePath;

  static const ProfileImageSource empty = ProfileImageSource();

  bool get hasStableIdentity => (mediaId ?? '').isNotEmpty;
  bool get hasNetworkSource => (signedUrl ?? '').isNotEmpty;
  bool get hasLocalSource => (localFilePath ?? '').isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is ProfileImageSource &&
      other.mediaId == mediaId &&
      other.signedUrl == signedUrl &&
      other.localFilePath == localFilePath;

  @override
  int get hashCode => Object.hash(mediaId, signedUrl, localFilePath);
}

/// Which parts of a profile save failed to persist.
enum ProfileSaveOutcome { success, nameFailed, imageFailed, bothFailed }

/// The honest result of a profile save: what was attempted, and what actually
/// persisted. Deliberately carries no exception text, so nothing raw can reach
/// user-facing UI.
@immutable
class ProfileSaveResult {
  const ProfileSaveResult({
    required this.nameAttempted,
    required this.namePersisted,
    required this.imageAttempted,
    required this.imagePersisted,
  });

  /// Nothing to save.
  static const ProfileSaveResult none = ProfileSaveResult(
    nameAttempted: false,
    namePersisted: false,
    imageAttempted: false,
    imagePersisted: false,
  );

  final bool nameAttempted;
  final bool namePersisted;
  final bool imageAttempted;
  final bool imagePersisted;

  ProfileSaveOutcome get outcome {
    final nameFailed = nameAttempted && !namePersisted;
    final imageFailed = imageAttempted && !imagePersisted;
    if (nameFailed && imageFailed) return ProfileSaveOutcome.bothFailed;
    if (nameFailed) return ProfileSaveOutcome.nameFailed;
    if (imageFailed) return ProfileSaveOutcome.imageFailed;
    return ProfileSaveOutcome.success;
  }

  /// Exactly one of two attempted parts persisted. Must be reported as
  /// neither a full success nor a full failure.
  bool get isPartialSuccess =>
      nameAttempted &&
      imageAttempted &&
      namePersisted != imagePersisted;
}

/// Uploads a picked image and returns the `profile_media_id` the backend
/// confirmed and linked. Throws on any failure.
typedef ProfileImageUploader = Future<String> Function(String localImagePath);

/// Binds a confirmed `profile_media_id` to local image bytes. Best effort.
typedef ProfileMediaAdopter = Future<void> Function(
  String mediaId,
  String localImagePath,
);

class AuthViewModel extends ChangeNotifier implements AccountDeletionSession {
  final AuthRepository _authRepository;
  final UserRepository _userRepository;

  /// Bound so a stalled `public.profiles` read reports a hydration failure
  /// instead of leaving hydration pending forever. Authentication state is
  /// unaffected either way.
  static const Duration _profileHydrationTimeout = Duration(seconds: 15);

  UserModel? _currentUser;
  AuthStatus _status = AuthStatus.unknown;

  /// Whether the current session exists only to set a new password.
  ///
  /// Captured from the repository in the same turn the session identity is
  /// applied, so [status] and this flag are always a single consistent
  /// snapshot. That is what makes it impossible for the router to see an
  /// authenticated session before it sees that the session is a recovery.
  bool _passwordRecoveryActive = false;
  AuthOperation _operation = AuthOperation.idle;
  ProfileHydrationStatus _profileHydration = ProfileHydrationStatus.unresolved;

  StreamSubscription<UserModel?>? _authSubscription;
  StreamSubscription<AppSessionSupersededPhase>? _sessionSupersededSubscription;
  StreamSubscription<bool>? _sessionCheckUnavailableSubscription;
  StreamSubscription<bool>? _sessionCheckProgressSubscription;
  bool _sessionCheckInProgress = false;
  bool _sessionSupersededNotice = false;
  bool _sessionSupersededSignOutCompleted = false;
  bool _sessionSupersededHandledForCurrentSession = false;
  bool _sessionCheckUnavailable = false;
  StreamSubscription<UserModel?>? _userStreamSubscription;

  String _resolvedDisplayName = '';

  /// Invalidates hydration and signed-image work that belongs to a session
  /// that is no longer current.
  int _hydrationToken = 0;
  String? _resolvingImageMediaId;

  /// Last-known-good `public.profiles` snapshot for the current session's uid.
  ///
  /// Presentation only. It fills the gap between the session resolving and
  /// hydration landing; it is never authoritative and is discarded the moment
  /// a real profile row arrives.
  UserModel? _lastKnownGood;
  bool _snapshotLoaded = false;
  bool _lastKnownGoodApplied = false;

  // Optimistic profile save state.
  //
  // Presentation overrides shown between a Save tap and backend confirmation.
  // They shadow the canonical user without mutating it, which is what makes a
  // partial rollback possible: clearing an override is the whole rollback,
  // because the canonical model was never changed on the optimistic path.
  //
  // This object owns the save job, not the route-scoped EditProfileViewModel:
  // the editor is disposed when it pops, and this is the app-lifetime owner of
  // the state that must be reconciled when persistence finishes.
  String? _optimisticName;
  int? _optimisticNameSeq;
  String? _optimisticImagePath;
  int? _optimisticImageSeq;

  /// Orders saves. Overlapping saves are serialized so writes land in the
  /// order they were made, and each only clears an override it still owns.
  int _profileSaveSeq = 0;
  int _profileSavesInFlight = 0;
  Future<void> _profileSaveQueue = Future<void>.value();

  final ProfileImageUploader? _profileImageUploader;
  final ProfileMediaAdopter? _profileMediaAdopter;
  R2ProfileUploadService? _r2UploadService;
  final DeletedAccountLocalDataCleaner? _deletedAccountCleaner;

  bool _disposed = false;

  AuthViewModel({
    AuthRepository? authRepository,
    UserRepository? userRepository,
    bool autoInitialize = true,
    ProfileImageUploader? profileImageUploader,
    ProfileMediaAdopter? profileMediaAdopter,
    DeletedAccountLocalDataCleaner? deletedAccountCleaner,
  })  : _authRepository =
            authRepository ?? RepositoryProvider.instance.authRepository,
        _userRepository =
            userRepository ?? RepositoryProvider.instance.userRepository,
        _profileImageUploader = profileImageUploader,
        _profileMediaAdopter = profileMediaAdopter,
        _deletedAccountCleaner = deletedAccountCleaner {
    if (autoInitialize) {
      final repository = _authRepository;
      if (repository is AppSessionEvents) {
        final AppSessionEvents sessionEvents = repository as AppSessionEvents;
        _sessionSupersededSubscription =
            sessionEvents.sessionSupersededEvents.listen((phase) {
          if (phase == AppSessionSupersededPhase.accessRevoked) {
            if (_sessionSupersededHandledForCurrentSession) return;
            _sessionSupersededHandledForCurrentSession = true;
            _sessionSupersededNotice = true;
            _sessionSupersededSignOutCompleted = false;
            // Close protected routes and account subscriptions before the
            // repository begins its explicit local Auth sign-out.
            _handleSessionIdentity(null);
          } else if (_sessionSupersededNotice) {
            _sessionSupersededSignOutCompleted = true;
            _status = AuthStatus.unauthenticated;
            notifyListeners();
          }
        });
        _sessionCheckUnavailableSubscription =
            sessionEvents.sessionCheckUnavailableEvents.listen((unavailable) {
          _sessionCheckUnavailable = unavailable;
          notifyListeners();
        });
      }
      if (repository is AppSessionCheckProgress) {
        final AppSessionCheckProgress progress =
            repository as AppSessionCheckProgress;
        _sessionCheckProgressSubscription =
            progress.sessionCheckInProgressEvents.listen((running) {
          if (_sessionCheckInProgress == running) return;
          _sessionCheckInProgress = running;
          notifyListeners();
        });
      }
      _initializeAuth();
      _finishGoogleWebReturn();
    }
  }

  // Getters
  UserModel? get currentUser => _currentUser;

  /// Canonical authenticated user ID.
  /// Delegates directly to the active AuthRepository session.
  /// Returns null if not authenticated.
  @override
  String? get currentUserId => _authRepository.currentUserId;

  /// Auth operation state. Never bootstrap state.
  AuthOperation get operation => _operation;

  /// Retained for existing operation-driven UI (button spinners). It reflects
  /// an in-flight auth operation only and must never be treated as bootstrap
  /// state.
  bool get isLoading => _operation != AuthOperation.idle;

  bool get isAuthenticated => _status == AuthStatus.authenticated;

  /// True while the live session is a Supabase password-recovery session.
  ///
  /// A recovery session is authenticated at the Supabase transport level but is
  /// deliberately **not** application-authenticated: while this is true the
  /// only reachable screen is the reset screen. It is published together with
  /// [status] by the single notification this class already emits.
  @override
  bool get isPasswordRecoveryActive => _passwordRecoveryActive;

  /// Progress of profile hydration for the current session.
  ProfileHydrationStatus get profileHydration => _profileHydration;

  /// Where the current user's avatar should be drawn from.
  ///
  /// Exposed separately from [UserModel] so a stable cache identity is
  /// available to consumers without overloading `profileImageUrl`, which every
  /// consumer already treats as a network URL and which `UserModel.toMap()`
  /// persists.
  ProfileImageSource get profileImage {
    final user = _currentUser;
    if (user == null) return ProfileImageSource.empty;
    return ProfileImageSource(
      mediaId: user.profileMediaId,
      signedUrl: user.profileImageUrl,
      localFilePath: _optimisticImagePath,
    );
  }

  /// A saved name that is still being persisted, if any. The editor prefills
  /// from this so reopening it mid-save shows what the user last saved.
  String? get pendingProfileName => _optimisticName;

  /// True while at least one profile save has not finished persisting.
  bool get isSavingProfile => _profileSavesInFlight > 0;

  bool get isEmailVerified => _currentUser?.isEmailVerified ?? false;
  String get displayName => _resolvedDisplayName;

  /// Three-state session/bootstrap status consumed by the router and
  /// AuthWrapper.
  AuthStatus get status => _status;

  /// Only the rendered logged-out route may consume this process-local notice.
  bool get hasSessionSupersededNotice =>
      _sessionSupersededNotice &&
      _sessionSupersededSignOutCompleted &&
      _status == AuthStatus.unauthenticated &&
      currentUserId == null;
  bool get wasCurrentSignInSuperseded =>
      _sessionSupersededHandledForCurrentSession;
  bool get isSessionCheckUnavailable => _sessionCheckUnavailable;

  /// True while a restored-session check is running; Retry then can only
  /// wait for it.
  bool get isSessionCheckInProgress => _sessionCheckInProgress;
  Future<void> retryAppSessionValidation() async {
    final repository = _authRepository;
    if (repository is! AppSessionEvents) return;
    final AppSessionEvents sessionEvents = repository as AppSessionEvents;
    try {
      await sessionEvents.retryAppSessionValidation();
    } catch (_) {
      // The gateway has already published the retry state; Home stays closed.
    }
  }
  bool takeSessionSupersededNotice() {
    if (!hasSessionSupersededNotice) return false;
    _sessionSupersededNotice = false;
    return true;
  }

  /// Recomputes [AuthStatus] from the current user's verification state.
  ///
  /// Preserves the existing verified-account rule exactly: a session alone is
  /// never enough — the account must have a confirmed email or a confirmed
  /// phone. The only thing that changed is *when* this can be answered, since
  /// `emailConfirmedAt` / `phoneConfirmedAt` arrive with the session rather
  /// than with the profile row.
  void _recomputeStatus() {
    // A quarantined session is never application-authenticated, whatever else
    // tries to recompute status while it is being reconciled.
    if (_accountDeletionQuarantineUid != null) {
      _status = AuthStatus.unknown;
      return;
    }
    final user = _currentUser;
    if (user == null) {
      _status = AuthStatus.unauthenticated;
      return;
    }
    _status = (user.isEmailVerified == true) || (user.isPhoneVerified == true)
        ? AuthStatus.authenticated
        : AuthStatus.unauthenticated;
  }

  void _beginOperation(AuthOperation operation) {
    _operation = operation;
    notifyListeners();
  }

  void _endOperation() {
    _operation = AuthOperation.idle;
    notifyListeners();
  }

  /// Canonical email precedence: the live Supabase Auth session's email wins
  /// whenever available, so a stale `public.profiles.email` mirror can never
  /// override it. No email-change flow, no extra network calls — this only
  /// reorders precedence between two values already fetched.
  UserModel _applyEmailAuthority(UserModel user) {
    final authEmail = _authRepository.currentUser?.email.trim() ?? '';
    if (authEmail.isEmpty || authEmail == user.email) return user;
    return user.copyWith(email: authEmail);
  }

  /// `auth.users` is the canonical source of verification state. A profile row
  /// that has not yet been synchronized by the database trigger must never be
  /// able to demote a confirmed account.
  UserModel _applySessionVerification(UserModel user) {
    final session = _authRepository.currentUser;
    if (session == null) return user;

    final emailVerified = user.isEmailVerified || session.isEmailVerified;
    final phoneVerified = user.isPhoneVerified || session.isPhoneVerified;
    if (emailVerified == user.isEmailVerified &&
        phoneVerified == user.isPhoneVerified) {
      return user;
    }
    return user.copyWith(
      isEmailVerified: emailVerified,
      isPhoneVerified: phoneVerified,
    );
  }

  /// Folds a fresh session identity event onto the already hydrated user.
  ///
  /// Supabase emits `tokenRefreshed` periodically. Those events carry session
  /// identity only, so replacing the current user with them wholesale would
  /// blank out the hydrated name and the resolved profile image and make them
  /// visibly reappear a moment later.
  UserModel _mergeSessionIdentity(UserModel existing, UserModel session) {
    return existing.copyWith(
      email: session.email.trim().isNotEmpty ? session.email : existing.email,
      phoneNumber: existing.phoneNumber ?? session.phoneNumber,
      isEmailVerified: existing.isEmailVerified || session.isEmailVerified,
      isPhoneVerified: existing.isPhoneVerified || session.isPhoneVerified,
    );
  }

  /// Keeps an already resolved signed image URL when a newer profile read for
  /// the same canonical `profile_media_id` arrives without one. The signed URL
  /// stays ephemeral in-memory presentation data; it is never persisted.
  UserModel _preserveResolvedImage(UserModel incoming, UserModel? previous) {
    if (previous == null || previous.uid != incoming.uid) return incoming;

    final existingUrl = previous.profileImageUrl;
    if (existingUrl == null || existingUrl.isEmpty) return incoming;

    final incomingUrl = incoming.profileImageUrl;
    if (incomingUrl != null && incomingUrl.isNotEmpty) return incoming;

    final mediaId = incoming.profileMediaId;
    if (mediaId == null || mediaId != previous.profileMediaId) return incoming;

    return incoming.copyWith(profileImageUrl: existingUrl);
  }

  String _extractNameFromEmail(String? email) {
    if (email == null) return '';
    final trimmed = email.trim();
    if (trimmed.isEmpty) return '';
    final atIndex = trimmed.indexOf('@');
    if (atIndex > 0) {
      return trimmed.substring(0, atIndex);
    }
    return trimmed;
  }

  /// True when [_currentUser]'s `name` came from `public.profiles` — either a
  /// hydrated row or the last-known-good snapshot of one — rather than from
  /// Supabase Auth metadata.
  bool get _hasProfileBackedName =>
      _profileHydration == ProfileHydrationStatus.resolved ||
      _lastKnownGoodApplied;

  String _computeDisplayName({UserModel? user}) {
    // A name the user has just saved outranks everything, including the
    // hydrated profile, until persistence confirms or rolls it back.
    final optimistic = _optimisticName?.trim() ?? '';
    if (optimistic.isNotEmpty) return optimistic;

    // `auth.users.raw_user_meta_data.full_name` is written once, at signup, and
    // is never updated when the profile name changes — `updateUserProfile`
    // writes only to `public.profiles`. It is therefore a genuinely stale
    // value, not merely an early one, and is demoted to a last-resort fallback
    // for accounts that have no profile data available yet.
    //
    // While the local snapshot read is still in flight and no profile-backed
    // name is available, hold the previously resolved value rather than
    // guessing. Microtasks drain before Flutter builds a frame, so the snapshot
    // settles before anything paints and this window is not observable — but
    // holding means that even if it were, a stale signup name could not appear.
    if (!_hasProfileBackedName && !_snapshotLoaded) {
      return _resolvedDisplayName;
    }

    // A phone number is never a name. It identifies the account and stays on
    // the Profile identity line; with no name the greeting is a generic one
    // (task 02D T6: a phone sign-up whose name was not saved showed the full
    // number on Home).
    final candidates = <String?>[
      if (_hasProfileBackedName) user?.name,
      _lastKnownGood?.name,
      user?.name,
      _authRepository.currentUser?.name,
      _extractNameFromEmail(user?.email),
      _extractNameFromEmail(_authRepository.currentUser?.email),
    ];

    for (final candidate in candidates) {
      final value = candidate?.trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    return '';
  }

  /// [allowBackfill] guards the write-back of a missing profile name.
  ///
  /// It must only ever run against a hydrated `public.profiles` row. Running it
  /// against a session-identity event would compare auth metadata to an empty
  /// name that simply has not been fetched yet, and could overwrite a good
  /// stored name.
  bool _refreshDisplayName(UserModel? candidate, {bool allowBackfill = false}) {
    final user = candidate ?? _currentUser;
    final resolved = _computeDisplayName(user: user);
    final sanitized = resolved.trim();
    final changed = sanitized != _resolvedDisplayName;

    if (changed) {
      _resolvedDisplayName = sanitized;
    }

    if (allowBackfill &&
        user != null &&
        user.uid.isNotEmpty &&
        user.name.trim().isEmpty) {
      final authDisplayName = _authRepository.currentUser?.name.trim() ?? '';
      if (authDisplayName.isNotEmpty) {
        final updatedUser = user.copyWith(name: authDisplayName);
        _userRepository.updateUser(updatedUser).catchError((error) {
          // Debug log suppressed: Failed to backfill missing user name: $error
        });
      }
    }

    return changed;
  }

  // Authentication methods using Repository pattern
  Future<UserModel?> signUpWithEmail(
      String email, String password, String name) async {
    try {
      _beginOperation(AuthOperation.signingUp);

      final userModel = await _authRepository.signUpWithEmailAndPassword(
        email: email,
        password: password,
        name: name,
      );

      return userModel;
    } on AuthFailure {
      rethrow;
    } catch (e) {
      if (e is AuthFailure) rethrow;
      throw AuthFailure(
        code: AuthFailureCode.unknown,
        message: e.toString(),
        originalException: e,
      );
    } finally {
      _endOperation();
    }
  }

  Future<UserModel?> signInWithEmail(String email, String password) async {
    try {
      _sessionSupersededHandledForCurrentSession = false;
      _beginOperation(AuthOperation.signingIn);

      final userModel = await _authRepository.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      return userModel;
    } on AuthFailure {
      rethrow;
    } catch (e) {
      if (e is AuthFailure) rethrow;
      throw AuthFailure(
        code: AuthFailureCode.unknown,
        message: e.toString(),
        originalException: e,
      );
    } finally {
      _endOperation();
    }
  }

  Future<UserModel?> signInWithGoogle() async {
    try {
      _sessionSupersededHandledForCurrentSession = false;
      _beginOperation(AuthOperation.signingIn);

      final userModel = await _authRepository.signInWithGoogle();
      return userModel;
    } on AuthFailure {
      rethrow;
    } catch (e) {
      if (e is AuthFailure) rethrow;
      throw AuthFailure(
        code: AuthFailureCode.unknown,
        message: e.toString(),
        originalException: e,
      );
    } finally {
      _endOperation();
    }
  }

  /// Whether this build offers "Continue with Apple" (an iOS build with Sign
  /// in with Apple on).
  bool get isAppleSignInAvailable =>
      appleSignInOf(_authRepository)?.isAppleSignInAvailable ?? false;

  /// "Continue with Apple": Apple's sheet, Supabase Auth and the device
  /// check, as one sign-in operation. Throws [AuthFailure]; closing the sheet
  /// is [AuthFailureCode.cancelled].
  Future<UserModel?> signInWithApple() async {
    final apple = appleSignInOf(_authRepository);
    if (apple == null || !apple.isAppleSignInAvailable) {
      throw AuthFailure.providerUnavailable('Apple');
    }
    try {
      _sessionSupersededHandledForCurrentSession = false;
      _beginOperation(AuthOperation.signingIn);
      return await apple.signInWithApple();
    } on AuthFailure {
      rethrow;
    } catch (_) {
      // A fixed message: nothing from the plugin or the server is kept.
      throw const AuthFailure(
        code: AuthFailureCode.unknown,
        message: 'Apple sign-in failed.',
      );
    } finally {
      if (!_disposed) _endOperation();
    }
  }

  /// Whether "Continue with Google" leaves for Google's page and comes back:
  /// a browser build with Google sign-in on. Android and iOS use
  /// [signInWithGoogle].
  bool get usesGoogleWebRedirect =>
      googleRedirectSignInOf(_authRepository)
          ?.isGoogleRedirectSignInAvailable ??
      false;

  /// Web: sends this tab to Google through Supabase Auth. Completes once the
  /// tab is on its way; the page then unloads, and the sign-in finishes when
  /// Google brings the tab back (see [isCompletingGoogleWebSignIn]). Throws
  /// [AuthFailure].
  Future<void> startGoogleWebSignIn() async {
    final google = googleRedirectSignInOf(_authRepository);
    if (google == null || !google.isGoogleRedirectSignInAvailable) {
      throw AuthFailure.providerUnavailable('Google');
    }
    try {
      _sessionSupersededHandledForCurrentSession = false;
      _beginOperation(AuthOperation.signingIn);
      await google.startGoogleRedirectSignIn();
    } finally {
      if (!_disposed) _endOperation();
    }
  }

  bool _completingGoogleWebSignIn = false;

  /// Web: true while the code Google brought this tab back with is being
  /// exchanged and its session authorized. The router keeps the start gate
  /// meanwhile, so a sign-in waiting for its claim never shows Welcome.
  bool get isCompletingGoogleWebSignIn => _completingGoogleWebSignIn;

  /// Web: finishes, once, the sign-in this page load brought back from
  /// Google. Nothing happens on any other load.
  void _finishGoogleWebReturn() {
    final code = GoogleWebSignInReturn.takeCode();
    if (code == null) return;
    _completingGoogleWebSignIn = true;
    unawaited(_completeGoogleWebSignIn(code));
  }

  Future<void> _completeGoogleWebSignIn(String code) async {
    AuthFailureCode? failure;
    try {
      _sessionSupersededHandledForCurrentSession = false;
      _beginOperation(AuthOperation.signingIn);
      final google = googleRedirectSignInOf(_authRepository);
      if (google == null) throw AuthFailure.providerUnavailable('Google');
      await google.completeGoogleRedirectSignIn(code);
    } on AuthFailure catch (e) {
      failure = e.code;
    } catch (_) {
      failure = AuthFailureCode.unknown;
    }
    // Recorded before the operation ends, so the router reads the outcome and
    // the end of the hold in the same notification. A sign-in displaced by
    // another device says nothing here: Welcome's own notice owns it.
    GoogleWebSignInReturn.finish(
      failure: failure,
      silent: failure == AuthFailureCode.sessionExpired &&
          _sessionSupersededHandledForCurrentSession,
    );
    _completingGoogleWebSignIn = false;
    if (!_disposed) _endOperation();
  }

  Future<UserModel?> reloadUser() async {
    try {
      final reloaded = await _authRepository.reloadUser();
      if (reloaded != null) {
        // _applyProfile owns the snapshot write; caching here as well would
        // persist the resolved signed URL.
        _applyProfile(reloaded, markHydrated: true);
        return _currentUser;
      }
      return reloaded;
    } catch (_) {
      return _currentUser;
    }
  }

  Future<void> checkEmailVerificationStatus() async {
    final isVerified = await _authRepository.isEmailVerified();
    if (_currentUser != null && isVerified != _currentUser!.isEmailVerified) {
      final updatedUser = _currentUser!.copyWith(isEmailVerified: isVerified);

      // Update user in repository so the auth state stream picks it up
      try {
        await RepositoryProvider.instance.userRepository
            .updateUser(updatedUser);
        // Debug log suppressed: User email verification status updated in repository
      } catch (e) {
        // Debug log suppressed: Failed to update user in repository: $e
        // Even if repository update fails, update local state
        _currentUser = updatedUser;
        _recomputeStatus();
        notifyListeners();
      }
    }
  }

  Future<void> sendEmailVerification() async {
    try {
      await _authRepository.sendEmailVerification();
    } on AuthFailure {
      rethrow;
    } catch (e) {
      throw AuthFailure(
        code: AuthFailureCode.unknown,
        message: e.toString(),
        originalException: e,
      );
    }
  }

  Future<void> syncUserFromRepository() async {
    final uid = _currentUser?.uid;
    if (uid == null) {
      return;
    }

    try {
      final userDoc = await _userRepository.getUserById(uid);
      if (userDoc != null) {
        // _applyProfile owns the snapshot write.
        _applyProfile(userDoc, markHydrated: true);
      }
    } catch (e) {
      // Debug log suppressed: Failed to sync user from repository: $e
    }
  }

  /// Phone verification for the signed-in account, where the backend can
  /// genuinely perform it. Null for backends that cannot (legacy Firebase,
  /// mocks), which keep their own older flow.
  PhoneVerificationCapability? get phoneVerification {
    final repository = _authRepository;
    if (repository is! PhoneVerificationCapability) return null;
    return repository as PhoneVerificationCapability;
  }

  /// The sign-in number of the live session's account, or null when the
  /// account does not sign in by phone (Model X: email accounts never do).
  String? get signInPhoneE164 {
    final repository = _authRepository;
    if (repository is! SignInPhoneSource) return null;
    return (repository as SignInPhoneSource).currentSignInPhoneE164;
  }

  /// The sign-in identities of the live session's account (`email`, `phone`,
  /// `google`, `apple`), or empty for backends that cannot tell.
  Set<String> get signInProviders {
    final repository = _authRepository;
    if (repository is! SignInProvidersSource) return const <String>{};
    return (repository as SignInProvidersSource).currentSignInProviders;
  }

  /// Changing a phone account's sign-in number, where the backend supports it.
  PhoneNumberChangeCapability? get phoneNumberChange {
    final repository = _authRepository;
    if (repository is! PhoneNumberChangeCapability) return null;
    return repository as PhoneNumberChangeCapability;
  }

  /// Phone sign-in / sign-up, where the backend can genuinely perform it.
  PhoneSignInCapability? get phoneSignIn {
    final repository = _authRepository;
    if (repository is! PhoneSignInCapability) return null;
    return repository as PhoneSignInCapability;
  }

  /// Completes a phone sign-in with [code].
  ///
  /// The same bookkeeping as [signInWithEmail]. Access itself is decided by
  /// the repository: it publishes the identity only after the session passed
  /// the Single Active Device claim, and this view model becomes
  /// authenticated from that identity, never from this call.
  Future<PhoneSignInResult> verifyPhoneSignIn({
    required String phoneE164,
    required String code,
  }) async {
    final capability = phoneSignIn;
    if (capability == null) throw AuthFailure.providerUnavailable('Phone');
    try {
      _sessionSupersededHandledForCurrentSession = false;
      _beginOperation(AuthOperation.signingIn);
      return await capability.verifyPhoneSignInCode(
        phoneE164: phoneE164,
        code: code,
      );
    } finally {
      _endOperation();
    }
  }

  /// Password operations for backends that own passwords themselves.
  PasswordCapability? get passwordCapability {
    final repository = _authRepository;
    if (repository is! PasswordCapability) return null;
    return repository as PasswordCapability;
  }

  /// Re-reads recovery ownership from the repository.
  ///
  /// Always called immediately before `notifyListeners()` on a session change,
  /// never on a timer and never from a second stream.
  void _refreshPasswordRecovery() {
    _passwordRecoveryActive = _accountDeletionQuarantineUid == null &&
        (passwordCapability?.isPasswordRecoveryActive ?? false);
  }

  /// Supabase-native email change for the current session. Pending state stays
  /// in Supabase Auth (`User.newEmail`) and is never copied into UserModel as
  /// though it were the confirmed address.
  EmailChangeCapability? get emailChange {
    final repository = _authRepository;
    if (repository is! EmailChangeCapability) return null;
    return repository as EmailChangeCapability;
  }

  /// Legacy Firebase phone flow only.
  ///
  /// With Supabase as the auth authority, phone verification is reported by
  /// Supabase itself — `auth.users.phone_confirmed_at`, surfaced through the
  /// session identity stream and the profile row the database trigger keeps in
  /// step. A client must never assert it, so this does nothing in that mode.
  ///
  /// It also no longer fabricates [AuthStatus.authenticated] when there is no
  /// user at all: that turned "a code was accepted somewhere" into a signed-in
  /// app with no session. Status only ever comes from real auth state.
  Future<void> markPhoneVerified({String? phoneNumber}) async {
    if (SupabaseConfig.useSupabaseAuth) return;

    UserModel? baseUser = _currentUser ?? _authRepository.currentUser;

    if (baseUser == null) {
      return;
    }

    final updatedUser = baseUser.copyWith(
      phoneNumber: phoneNumber ?? baseUser.phoneNumber,
      isPhoneVerified: true,
    );

    _currentUser = updatedUser;
    _recomputeStatus();
    _refreshDisplayName(updatedUser);
    notifyListeners();

    try {
      await OfflineAuthService.instance.updateCachedUserModel(updatedUser);
    } catch (e) {
      // Debug log suppressed: Failed to update cached user after phone verification: $e
    }
  }

  /// Saves profile changes optimistically.
  ///
  /// The saved [name] and picked [imagePath] are shown everywhere before this
  /// method's first `await`, so the change is visible on the next frame. The
  /// returned future completes when persistence finishes, with a
  /// [ProfileSaveResult] describing exactly what persisted. It never throws.
  ///
  /// Name and image persist concurrently — they touch independent backend
  /// state: `public.profiles.name` through a direct update, and
  /// `profile_media_id` through the Worker's `/confirm`, which links media
  /// server-side. Each failed part rolls back on its own; a part that
  /// persisted is kept.
  ///
  /// Callers may leave the screen immediately. The job and its result are
  /// owned here, and this object outlives any route.
  Future<ProfileSaveResult> saveProfile({String? name, String? imagePath}) {
    final uid = _currentUser?.uid;
    final trimmedName = name?.trim() ?? '';
    final nameAttempted = trimmedName.isNotEmpty;
    final imageAttempted = (imagePath ?? '').isNotEmpty;

    if (uid == null || uid.isEmpty || (!nameAttempted && !imageAttempted)) {
      return Future<ProfileSaveResult>.value(ProfileSaveResult.none);
    }

    final seq = ++_profileSaveSeq;

    // Optimistic presentation — synchronous, before anything is awaited.
    if (nameAttempted) {
      _optimisticName = trimmedName;
      _optimisticNameSeq = seq;
      _refreshDisplayName(_currentUser);
    }
    if (imageAttempted) {
      _optimisticImagePath = imagePath;
      _optimisticImageSeq = seq;
    }
    _profileSavesInFlight++;
    notifyListeners();

    final result = Completer<ProfileSaveResult>();
    _profileSaveQueue = _profileSaveQueue.then((_) async {
      ProfileSaveResult outcome;
      try {
        outcome = await _persistProfileSave(
          uid: uid,
          seq: seq,
          name: nameAttempted ? trimmedName : null,
          imagePath: imageAttempted ? imagePath : null,
        );
      } catch (_) {
        // _persistProfileSave does not throw; this keeps the queue alive and
        // the caller's future completing even if that ever changed.
        outcome = ProfileSaveResult(
          nameAttempted: nameAttempted,
          namePersisted: false,
          imageAttempted: imageAttempted,
          imagePersisted: false,
        );
      }
      _profileSavesInFlight--;
      notifyListeners();
      result.complete(outcome);
    });

    return result.future;
  }

  Future<ProfileSaveResult> _persistProfileSave({
    required String uid,
    required int seq,
    String? name,
    String? imagePath,
  }) async {
    // Both started before either is awaited, so they run concurrently.
    final namePersisted = name == null
        ? Future<bool>.value(false)
        : _persistProfileName(uid: uid, seq: seq, name: name);
    final imagePersisted = imagePath == null
        ? Future<bool>.value(false)
        : _persistProfileImage(uid: uid, seq: seq, imagePath: imagePath);

    final persisted = await Future.wait<bool>([namePersisted, imagePersisted]);

    return ProfileSaveResult(
      nameAttempted: name != null,
      namePersisted: persisted[0],
      imageAttempted: imagePath != null,
      imagePersisted: persisted[1],
    );
  }

  /// One authoritative `public.profiles` update. No pre-read, no verify-read,
  /// no repository re-sync, no unrelated verification check: the update's own
  /// returned row confirms it, and the realtime profile stream reconciles the
  /// rest.
  Future<bool> _persistProfileName({
    required String uid,
    required int seq,
    required String name,
  }) async {
    try {
      await _authRepository.updateUserProfile(name: name);
    } catch (_) {
      // Roll back the name only, and only if this save still owns it.
      if (_currentUser?.uid == uid && _optimisticNameSeq == seq) {
        _optimisticName = null;
        _optimisticNameSeq = null;
        _refreshDisplayName(_currentUser);
        notifyListeners();
      }
      return false;
    }

    // A different account is signed in now. The write belonged to the
    // previous session; there is no presentation of ours left to reconcile.
    final current = _currentUser;
    if (current == null || current.uid != uid) return true;

    // Adopt the persisted value into canonical state *before* clearing the
    // override. The presented name is identical on both sides of the swap,
    // so there is no visible change.
    _currentUser = current.copyWith(name: name);
    if (_optimisticNameSeq == seq) {
      _optimisticName = null;
      _optimisticNameSeq = null;
    }
    _refreshDisplayName(_currentUser);
    _cacheSnapshotIfHydrated();
    notifyListeners();
    return true;
  }

  /// R2 `/authorize` → signed PUT → `/confirm`. The Worker links the media to
  /// `public.profiles.profile_media_id` server-side; nothing here writes it.
  Future<bool> _persistProfileImage({
    required String uid,
    required int seq,
    required String imagePath,
  }) async {
    final String confirmedMediaId;
    try {
      confirmedMediaId = await (_profileImageUploader ??
          _uploadProfileImageThroughR2)(imagePath);
    } catch (_) {
      // The Worker only links media after a successful /confirm, so the
      // previously confirmed profile_media_id is still canonical. Dropping the
      // override brings its image straight back — its bytes are still local.
      if (_currentUser?.uid == uid && _optimisticImageSeq == seq) {
        _optimisticImagePath = null;
        _optimisticImageSeq = null;
        notifyListeners();
      }
      return false;
    }

    if (_currentUser?.uid != uid) return true;

    // Bind the confirmed identity to the bytes already on screen before the
    // override is released, so the authoritative image is drawn from the same
    // picture the preview showed: no download, no blank frame, no flash of the
    // previous image.
    try {
      await (_profileMediaAdopter ??
          OfflineMediaService.instance.adoptLocalFileForMediaId)(
        confirmedMediaId,
        imagePath,
      );
    } catch (_) {
      // Best effort. Without the mapping the new image still arrives through
      // its signed URL.
    }

    final current = _currentUser;
    if (current == null || current.uid != uid) return true;

    // The realtime row may already have delivered this media id (and possibly
    // its signed URL); keep that. Otherwise switch identity and drop the
    // previous image's signed URL, which must never be fetched under the new
    // cache key.
    if (current.profileMediaId != confirmedMediaId) {
      _currentUser = _withProfileMedia(current, confirmedMediaId);
      _resolvingImageMediaId = null;
    }
    if (_optimisticImageSeq == seq) {
      _optimisticImagePath = null;
      _optimisticImageSeq = null;
    }
    _cacheSnapshotIfHydrated();
    notifyListeners();

    // The signed URL may resolve later; the adopted local bytes already render.
    _maybeResolveProfileImage(_currentUser!);
    return true;
  }

  Future<String> _uploadProfileImageThroughR2(String imagePath) async {
    final service = _r2UploadService ??= R2ProfileUploadService();
    final result = await service.uploadProfileImage(
      imageFile: XFile(imagePath),
    );
    return result.profileMediaId;
  }

  /// [UserModel.copyWith] cannot clear a field, and a stale signed URL must be
  /// cleared when the media identity changes.
  UserModel _withProfileMedia(UserModel user, String profileMediaId) {
    return UserModel(
      uid: user.uid,
      name: user.name,
      email: user.email,
      phoneNumber: user.phoneNumber,
      profileImageUrl: null,
      profileMediaId: profileMediaId,
      createdAt: user.createdAt,
      lastLoginAt: user.lastLoginAt,
      isEmailVerified: user.isEmailVerified,
      isPhoneVerified: user.isPhoneVerified,
      subscription: user.subscription,
      preferences: user.preferences,
    );
  }

  /// Keeps the last-known-good snapshot in step with a confirmed save, so a
  /// cold start right after saving does not briefly show the previous values.
  /// Only a hydrated, profile-backed user may be written — the same rule
  /// `_applyProfile` enforces.
  void _cacheSnapshotIfHydrated() {
    final user = _currentUser;
    if (user == null) return;
    if (_profileHydration != ProfileHydrationStatus.resolved) return;
    unawaited(OfflineAuthService.instance.cacheProfileSnapshot(user));
  }

  void _discardOptimisticProfile() {
    _optimisticName = null;
    _optimisticNameSeq = null;
    _optimisticImagePath = null;
    _optimisticImageSeq = null;
  }

  void _initializeAuth() {
    // Cancel any existing subscription
    _authSubscription?.cancel();

    try {
      // The repository now delivers authoritative session identity only, with
      // the current session replayed to every subscriber. The first event
      // therefore requires no network round trip, and bootstrap resolves
      // without any safety timer.
      _authSubscription = _authRepository.authStateChanges.listen(
        _handleSessionIdentity,
        onError: _handleAuthStreamError,
      );
    } catch (e) {
      _resolveBootstrapAsUnauthenticated();
    }
  }

  /// Handles an error delivered on the auth stream itself.
  ///
  /// Supabase republishes several non-fatal failures here — a failed token
  /// refresh, and every `AuthException` its deep-link observer catches — so an
  /// error on this stream is *not* evidence that the session ended. Treating it
  /// as a sign-out is what turned an expired email link into an apparent
  /// logout. Only an unresolved bootstrap may resolve to unauthenticated,
  /// because there the alternative is hanging on `unknown` forever. An
  /// authoritative sign-out still arrives as a `null` identity event.
  void _handleAuthStreamError(Object error) {
    if (_status == AuthStatus.unknown) {
      _resolveBootstrapAsUnauthenticated();
    }
  }

  /// Bootstrap is resolved (to unauthenticated) when the auth pipeline itself
  /// cannot be established.
  ///
  /// Every field is final before `notifyListeners()` runs. The previous
  /// implementation assigned its bootstrap flag *after* broadcasting, so a
  /// listener that read [status] synchronously still saw `unknown` and nothing
  /// ever notified again.
  void _resolveBootstrapAsUnauthenticated() {
    _hydrationToken++;
    _currentUser = null;
    _status = AuthStatus.unauthenticated;
    _passwordRecoveryActive = false;
    _profileHydration = ProfileHydrationStatus.unresolved;
    _resolvingImageMediaId = null;
    _discardLastKnownGood();
    _refreshDisplayName(null);
    notifyListeners();
  }

  /// Loads the last-known-good snapshot for exactly [uid].
  ///
  /// The read is scoped to the uid at the storage boundary, so a snapshot
  /// belonging to another account is never even materialized here. It runs as
  /// a chain of microtasks — `SharedPreferences` is warmed during app startup —
  /// and microtasks drain before Flutter builds a frame, so it settles before
  /// anything can paint.
  Future<void> _loadSnapshotFor(String uid) async {
    UserModel? snapshot;
    try {
      snapshot = await OfflineAuthService.instance.getProfileSnapshot(uid);
    } catch (_) {
      snapshot = null;
    }

    _snapshotLoaded = true;
    _restoreLastKnownGood(uid, snapshot);
  }

  /// Applies the last-known-good snapshot for [uid] as presentation fill.
  ///
  /// Never authoritative, and refused whenever fresher data already exists.
  void _restoreLastKnownGood(String uid, UserModel? snapshot) {
    if (_lastKnownGoodApplied) return;

    // Fresher data already won. A snapshot must never overwrite a hydrated
    // profile row — this is a genuine race, since the local read and the
    // network read are both in flight from the same moment.
    if (_profileHydration == ProfileHydrationStatus.resolved) {
      _snapshotSettled();
      return;
    }

    // Strict uid isolation, re-checked after the await. Account separation must
    // not depend on `clearAuthCache()`, which is dispatched without being
    // awaited and may not have completed.
    if (snapshot == null || snapshot.uid != uid) {
      _snapshotSettled();
      return;
    }

    final current = _currentUser;
    if (current == null || current.uid != uid) {
      _snapshotSettled();
      return;
    }

    _lastKnownGood = snapshot;
    _lastKnownGoodApplied = true;

    // Only profile-owned fields are filled. Email and verification state stay
    // with the authoritative session; a snapshot can never influence
    // [AuthStatus].
    final trimmedName = snapshot.name.trim();
    _currentUser = current.copyWith(
      name: trimmedName.isEmpty ? null : trimmedName,
      phoneNumber: current.phoneNumber ?? snapshot.phoneNumber,
      profileMediaId: snapshot.profileMediaId,
    );

    _refreshDisplayName(_currentUser);
    notifyListeners();
  }

  /// Marks the snapshot read as settled without applying it, so a held
  /// display name is recomputed instead of staying frozen.
  void _snapshotSettled() {
    if (_refreshDisplayName(_currentUser)) {
      notifyListeners();
    }
  }

  void _discardLastKnownGood() {
    _lastKnownGood = null;
    _lastKnownGoodApplied = false;
    _snapshotLoaded = false;
    // Optimistic save overrides are per-session presentation state too, and
    // every path that discards the snapshot — sign-out, account switch,
    // bootstrap failure — must discard them with it. An in-flight save that
    // finishes later re-checks the uid and leaves the new session untouched.
    _discardOptimisticProfile();
  }

  void _handleSessionIdentity(UserModel? sessionUser) {
    final previousUid = _currentUser?.uid;

    if (sessionUser == null) {
      // Keep the router on its closed splash gate until the explicit local
      // sign-out completes. A Supabase signedOut stream event may arrive while
      // that Future is still in flight and must not expose Welcome early.
      final holdAtGate =
          _sessionSupersededNotice && !_sessionSupersededSignOutCompleted;
      final nextStatus =
          holdAtGate ? AuthStatus.unknown : AuthStatus.unauthenticated;
      if (_status == nextStatus && previousUid == null) {
        if (holdAtGate && _sessionCheckUnavailable) {
          _sessionCheckUnavailable = false;
          notifyListeners();
        }
        return;
      }
      _sessionCheckUnavailable = false;
      _hydrationToken++;
      _currentUser = null;
      _status = nextStatus;
      _passwordRecoveryActive = false;
      _accountDeletionQuarantineUid = null;
      _profileHydration = ProfileHydrationStatus.unresolved;
      _resolvingImageMediaId = null;
      _discardLastKnownGood();
      _refreshDisplayName(null);
      OfflineAuthService.instance.clearAuthCache();
      // Cache ownership, same reasoning as clearAuthCache above: a Favorites
      // cache and in-flight fetch belong to whichever account was signed in
      // and must never surface for whoever signs in next. This is the single
      // canonical point every session end is recognized — an explicit
      // sign-out and an authoritative server-side session invalidation both
      // arrive here as a null identity — so it protects every account
      // transition, not only the one started by `signOut()`.
      unawaited(FavoriteService.invalidateForAccountChange());
      // Same cache-ownership rule for private Offer photos: release the
      // previous account's decoded images and providers rather than leaving
      // them resident. Their keys are account-scoped, so the next session
      // could never address them; this is about not retaining them.
      MediaCacheManager.invalidateForAccountChange();
      if (previousUid != null) {
        _subscribeToUserUpdates(null);
      }
      notifyListeners();
      return;
    }

    // A new authenticated session starts a new possible displacement episode.
    _sessionSupersededHandledForCurrentSession = false;
    _sessionSupersededNotice = false;
    _sessionSupersededSignOutCompleted = false;

    final isSameUser = previousUid == sessionUser.uid;

    // Evaluated before anything about the session is applied or published. A
    // session that is already application-authenticated is the same user and is
    // not re-quarantined: its own in-app deletion flow reconciles it.
    if (!isSameUser && AccountDeletionStateStore.ownerUid == sessionUser.uid) {
      _enterAccountDeletionQuarantine(sessionUser.uid);
      return;
    }
    _accountDeletionQuarantineUid = null;

    if (!isSameUser) {
      // Cache ownership: session state is authoritative and a different user
      // must never inherit the previous user's cached state.
      _hydrationToken++;
      _profileHydration = ProfileHydrationStatus.unresolved;
      _resolvingImageMediaId = null;
      _discardLastKnownGood();
      if (previousUid != null) {
        OfflineAuthService.instance.clearAuthCache();
        // A different account's session arrived directly, without an
        // intervening null identity event. Same cache-ownership rule as
        // above: the previous account's Favorites cache and any in-flight
        // fetch it started must not be inherited by this new session.
        unawaited(FavoriteService.invalidateForAccountChange());
        MediaCacheManager.invalidateForAccountChange();
      }
    }

    final resolved = isSameUser && _currentUser != null
        ? _mergeSessionIdentity(_currentUser!, sessionUser)
        : sessionUser;

    _currentUser = resolved;
    _recomputeStatus();
    // Read in the same turn as the identity it describes. The repository has
    // already resolved recovery ownership for this session before publishing
    // the identity, so there is no window in which this is stale.
    _refreshPasswordRecovery();
    _refreshDisplayName(resolved);
    // Deliberately no cache write here. A session-identity event carries only
    // signup-era metadata with no `profileMediaId`, so writing it would
    // overwrite the last-known-good snapshot with exactly the degraded values
    // the snapshot exists to prevent showing — and would leave it poisoned if
    // hydration then failed. Only `_applyProfile` writes the snapshot.
    notifyListeners();

    if (!isSameUser) {
      _subscribeToUserUpdates(resolved.uid);
      // Local, and strictly scoped to this uid. Runs alongside hydration, never
      // ahead of it in authority.
      unawaited(_loadSnapshotFor(resolved.uid));
    }

    if (_profileHydration == ProfileHydrationStatus.unresolved ||
        _profileHydration == ProfileHydrationStatus.failed) {
      unawaited(_hydrateProfile(resolved.uid, _hydrationToken));
    }
  }

  /// Hydrates `public.profiles` for the authenticated session.
  ///
  /// Owned here, and only here, so a single hydration runs per session no
  /// matter how many components observe auth state. Its outcome is reported
  /// through [profileHydration]; it can never change [status].
  Future<void> _hydrateProfile(String uid, int token) async {
    _profileHydration = ProfileHydrationStatus.resolving;
    notifyListeners();

    try {
      final profile = await _userRepository
          .getUserById(uid)
          .timeout(_profileHydrationTimeout);

      if (token != _hydrationToken) return;

      if (profile == null) {
        _profileHydration = ProfileHydrationStatus.failed;
        notifyListeners();
        return;
      }

      _applyProfile(profile, markHydrated: true);
      if (kDebugMode) {
        debugPrint('Supabase profile hydration: database');
      }
    } catch (_) {
      if (token != _hydrationToken) return;
      // The authoritative session still governs authentication. Only the
      // hydration outcome is degraded.
      _profileHydration = ProfileHydrationStatus.failed;
      notifyListeners();
    }
  }

  /// Applies an authoritative `public.profiles` row onto the canonical user.
  void _applyProfile(UserModel profile, {bool markHydrated = false}) {
    // No profile row may re-populate a quarantined session.
    if (_accountDeletionQuarantineUid != null) return;
    final previous = _currentUser;
    if (previous != null && previous.uid != profile.uid) return;

    var resolved = _applyEmailAuthority(profile);
    resolved = _applySessionVerification(resolved);
    resolved = _preserveResolvedImage(resolved, previous);

    final hydrationChanged = markHydrated &&
        _profileHydration != ProfileHydrationStatus.resolved;
    final userChanged = previous == null ||
        resolved.profileImageUrl != previous.profileImageUrl ||
        resolved.profileMediaId != previous.profileMediaId ||
        resolved.name != previous.name ||
        resolved.email != previous.email ||
        resolved.phoneNumber != previous.phoneNumber ||
        resolved.isEmailVerified != previous.isEmailVerified ||
        resolved.isPhoneVerified != previous.isPhoneVerified;

    _currentUser = resolved;
    if (markHydrated) {
      _profileHydration = ProfileHydrationStatus.resolved;
      // An authoritative row has landed, so the snapshot is now redundant as a
      // display source and must not be applied late over fresher data.
      _lastKnownGood = null;
      _lastKnownGoodApplied = true;
    }
    _recomputeStatus();
    final displayNameChanged =
        _refreshDisplayName(resolved, allowBackfill: true);

    if (userChanged || displayNameChanged || hydrationChanged) {
      notifyListeners();
    }

    if (markHydrated) {
      // The single writer of the last-known-good snapshot: only a hydrated,
      // `public.profiles`-backed model. The stored payload carries
      // `profileMediaId` and never the signed URL.
      unawaited(
        OfflineAuthService.instance.cacheProfileSnapshot(resolved),
      );
    }

    _maybeResolveProfileImage(resolved);
  }

  /// Resolves the short-lived signed read URL for the canonical
  /// `profile_media_id`, off the authoritative read path.
  ///
  /// A failure here yields an authenticated user with a valid profile and no
  /// image — never a sign-out, a redirect, or a blocked route.
  void _maybeResolveProfileImage(UserModel user) {
    final repository = _userRepository;
    if (repository is! ProfileImageUrlResolver) return;
    final resolver = repository as ProfileImageUrlResolver;

    final mediaId = user.profileMediaId;
    if (mediaId == null || mediaId.isEmpty) {
      _resolvingImageMediaId = null;
      return;
    }

    final existingUrl = user.profileImageUrl;
    if (existingUrl != null && existingUrl.isNotEmpty) return;
    if (_resolvingImageMediaId == mediaId) return;

    _resolvingImageMediaId = mediaId;
    final token = _hydrationToken;

    resolver.resolveProfileImageUrl(mediaId).then((url) {
      if (_resolvingImageMediaId == mediaId) {
        _resolvingImageMediaId = null;
      }
      if (token != _hydrationToken) return;
      if (url == null || url.isEmpty) return;

      final current = _currentUser;
      if (current == null || current.profileMediaId != mediaId) return;

      _currentUser = current.copyWith(profileImageUrl: url);
      notifyListeners();
    }).catchError((_) {
      if (_resolvingImageMediaId == mediaId) {
        _resolvingImageMediaId = null;
      }
    });
  }

  void _subscribeToUserUpdates(String? uid) {
    _userStreamSubscription?.cancel();

    if (uid == null || uid.isEmpty) {
      _refreshDisplayName(null);
      return;
    }

    _userStreamSubscription = _userRepository.getUserStream(uid).listen(
      (userDoc) async {
        if (userDoc == null) {
          return;
        }

        // _applyProfile owns the snapshot write.
        _applyProfile(userDoc, markHydrated: true);
      },
      onError: (error) {
        // Debug log suppressed: User stream error: $error
      },
    );
  }

  Future<void> signOut() async {
    try {
      _beginOperation(AuthOperation.signingOut);

      await _authRepository.signOut();
      await OfflineAuthService.instance.clearAuthCache();
      _hydrationToken++;
      _currentUser = null;
      _status = AuthStatus.unauthenticated;
      _profileHydration = ProfileHydrationStatus.unresolved;
      _resolvingImageMediaId = null;
      _discardLastKnownGood();
      _resolvedDisplayName = '';
      if (kDebugMode) {
        print('✅ AuthViewModel logout state: unauthenticated');
      }
    } on AuthFailure {
      rethrow;
    } catch (e) {
      throw AuthFailure(
        code: AuthFailureCode.unknown,
        message: e.toString(),
        originalException: e,
      );
    } finally {
      _endOperation();
    }
  }

  /// Ends local state for [deletedUid] after the server deleted that account.
  ///
  /// Only ever called with a server-authoritative deletion, so the session
  /// being ended can no longer do anything. Unlike [signOut] it therefore never
  /// leaves the application authenticated: a sign-out call that cannot reach
  /// the server does not matter, because the pinned `gotrue` removes the local
  /// session before it contacts the server and ignores the 401/403/404 a
  /// deleted user produces.
  ///
  /// If a *different* account is signed in by the time this runs, that session
  /// is left alone and only data keyed to [deletedUid] is cleared — a deletion
  /// started by one account can never sign out or wipe another.
  ///
  /// State is reset before local caches are cleared: bumping the hydration
  /// token and cancelling the profile subscription first means no late
  /// hydration, image resolution or snapshot write for the deleted account can
  /// land after its data has been removed. GoRouter then resolves the
  /// unauthenticated state to the ordinary logged-out entry.
  @override
  Future<void> completeAccountDeletion(String deletedUid) async {
    if (deletedUid.isEmpty) return;

    final liveUid = _authRepository.currentUserId;
    final ownsLiveSession = liveUid == null || liveUid == deletedUid;
    final profileMediaIds = <String>[
      if (_currentUser?.uid == deletedUid &&
          (_currentUser?.profileMediaId ?? '').isNotEmpty)
        _currentUser!.profileMediaId!,
    ];

    if (ownsLiveSession) {
      _beginOperation(AuthOperation.signingOut);
      try {
        // Application state is ended first and synchronously, before the
        // repository call can yield. Nothing that arrives while the sign-out
        // is in flight — including a different account signing in — is
        // overwritten afterwards.
        _hydrationToken++;
        _currentUser = null;
        _status = AuthStatus.unauthenticated;
        _passwordRecoveryActive = false;
        _accountDeletionQuarantineUid = null;
        _profileHydration = ProfileHydrationStatus.unresolved;
        _resolvingImageMediaId = null;
        _discardLastKnownGood();
        _resolvedDisplayName = '';
        _subscribeToUserUpdates(null);
        notifyListeners();
        if (liveUid != null) {
          try {
            await _authRepository.signOut();
          } catch (_) {
            // See above: the local session is removed before the server call.
          }
        }
      } finally {
        _endOperation();
      }
    }

    final stillSignedIn = _authRepository.currentUserId;
    // The marker is only needed while a session for the account remains on
    // this device; once it is gone there is nothing left to quarantine.
    if (stillSignedIn != deletedUid) {
      await AccountDeletionStateStore.forgetIfOwnedBy(deletedUid);
    }

    await (_deletedAccountCleaner ?? DeletedAccountLocalDataCleaner()).clear(
      deletedUid: deletedUid,
      // Re-read: a different account may have signed in during the sign-out,
      // and its single-slot caches are not the deleted account's to clear.
      wasSignedInAccount:
          ownsLiveSession && (stillSignedIn == null || stillSignedIn == deletedUid),
      profileMediaIds: profileMediaIds,
    );
  }

  /// Whether the most recently applied session belongs to an account with a
  /// deletion of unknown outcome, and is therefore quarantined.
  ///
  /// While true, [status] is [AuthStatus.unknown], [currentUser] is null, and
  /// no profile hydration, profile subscription, snapshot or account-scoped
  /// feed starts, so GoRouter holds the bootstrap route and never resolves an
  /// application route for the session.
  bool get isAccountDeletionReconciling => _accountDeletionQuarantineUid != null;

  String? _accountDeletionQuarantineUid;

  /// Quarantines a newly applied session for [uid], in the same turn the
  /// identity arrives and before any listener is notified. The decision is a
  /// synchronous read of the primed marker, so there is no window in which the
  /// router can observe an authenticated state for the session first.
  void _enterAccountDeletionQuarantine(String uid) {
    final reconciling = _accountDeletionQuarantineUid == uid;
    _hydrationToken++;
    _accountDeletionQuarantineUid = uid;
    _currentUser = null;
    _status = AuthStatus.unknown;
    _passwordRecoveryActive = false;
    _profileHydration = ProfileHydrationStatus.unresolved;
    _resolvingImageMediaId = null;
    _discardLastKnownGood();
    _subscribeToUserUpdates(null);
    _resolvedDisplayName = '';
    notifyListeners();
    if (!reconciling) unawaited(reconcileAccountDeletion(uid));
  }

  /// Settles a deletion of [uid] whose outcome this device never learned, and
  /// always ends the session for [uid] on this device.
  ///
  /// Supabase Auth's answer for the live session decides only what is said
  /// about it, never whether the session survives:
  ///  * the account does not exist -> [AccountDeletionConvergence.deleted];
  ///  * the account exists, the session is rejected, or there is no answer ->
  ///    [AccountDeletionConvergence.sessionEnded]. An account that still exists
  ///    signs in again and may retry; ambiguity is never taken as success.
  ///
  /// If a different account holds the live session, nothing is done and
  /// [AccountDeletionConvergence.none] is returned — before the check, and
  /// again after it. Concurrent calls for [uid] share one run. Nothing here
  /// deletes or unlocks anything on a server.
  @override
  Future<AccountDeletionConvergence> reconcileAccountDeletion(String uid) {
    if (uid.isEmpty) return Future.value(AccountDeletionConvergence.none);
    final inFlight = _deletionReconciliation;
    if (inFlight != null && _deletionReconciliationUid == uid) return inFlight;
    final liveUid = _authRepository.currentUserId;
    if (liveUid != null && liveUid != uid) {
      return Future.value(AccountDeletionConvergence.none);
    }

    late final Future<AccountDeletionConvergence> run;
    run = _runDeletionReconciliation(uid).whenComplete(() {
      if (identical(_deletionReconciliation, run)) {
        _deletionReconciliation = null;
        _deletionReconciliationUid = null;
      }
    });
    _deletionReconciliation = run;
    _deletionReconciliationUid = uid;
    return run;
  }

  Future<AccountDeletionConvergence>? _deletionReconciliation;
  String? _deletionReconciliationUid;

  Future<AccountDeletionConvergence> _runDeletionReconciliation(
    String uid,
  ) async {
    var existence = AccountExistence.unknown;
    final repository = _authRepository;
    if (repository is AccountExistenceProbe) {
      try {
        existence =
            await (repository as AccountExistenceProbe).probeCurrentAccount();
      } catch (_) {
        existence = AccountExistence.unknown;
      }
    }

    // A different account signed in meanwhile: the answer is not about [uid]
    // and that session is never touched.
    final liveUid = _authRepository.currentUserId;
    if (liveUid != null && liveUid != uid) {
      if (_accountDeletionQuarantineUid == uid) {
        _accountDeletionQuarantineUid = null;
      }
      return AccountDeletionConvergence.none;
    }

    await completeAccountDeletion(uid);
    return existence == AccountExistence.deleted
        ? AccountDeletionConvergence.deleted
        : AccountDeletionConvergence.sessionEnded;
  }

  /// Hydration, signed-URL resolution and profile saves all complete
  /// asynchronously. None may notify a disposed object.
  @override
  void notifyListeners() {
    if (_disposed) return;
    // Every auth-state snapshot passes through here in one piece. Offer media
    // uploads may run only for an application-authenticated account: never a
    // recovery session, never one held in the deletion quarantine.
    OfferMediaSession.onAuthState(
      uid: _currentUser?.uid,
      active: isAuthenticated && !_passwordRecoveryActive,
    );
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sessionSupersededSubscription?.cancel();
    _sessionCheckUnavailableSubscription?.cancel();
    _sessionCheckProgressSubscription?.cancel();
    _authSubscription?.cancel();
    _userStreamSubscription?.cancel();
    super.dispose();
  }
}
