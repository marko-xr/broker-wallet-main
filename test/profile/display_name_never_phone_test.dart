// Task 02D, T6 (2026-12-03): a phone-only sign-up whose name had not been saved
// showed its full phone number on Home ("Hi +9715…"). A phone number is the
// account's identifier, never its name: with no saved name the header greets
// generically, and the saved profile name always wins once it exists. Other
// account types keep their fallbacks (an e-mail account still shows the part
// before the @).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/src/data/models/user_model.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/repositories/user_repository.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _uid = '550e8400-e29b-41d4-a716-446655440000';
const _phone = '+971501234542';

UserSubscription _subscription() => UserSubscription(
      plan: 'test',
      isActive: false,
      features: const [],
    );

/// What Supabase Auth publishes for a phone sign-up: no metadata name, no
/// e-mail, the confirmed number.
UserModel _phoneSession() => UserModel(
      uid: _uid,
      name: '',
      email: '',
      phoneNumber: _phone,
      createdAt: DateTime(2026, 12, 3),
      isPhoneVerified: true,
      subscription: _subscription(),
    );

/// The `public.profiles` row as `SupabaseUserRepository` maps it.
UserModel _phoneProfile({String name = ''}) => UserModel(
      uid: _uid,
      name: name,
      email: '',
      phoneNumber: _phone,
      createdAt: DateTime(2026, 12, 3),
      isPhoneVerified: true,
      subscription: _subscription(),
    );

class _AuthRepository implements AuthRepository {
  _AuthRepository(this._currentUser);

  UserModel? _currentUser;

  @override
  Stream<UserModel?> get authStateChanges async* {
    yield _currentUser;
  }

  @override
  UserModel? get currentUser => _currentUser;

  @override
  String? get currentUserId => _currentUser?.uid;

  @override
  Future<void> updateUserProfile({
    String? name,
    String? phoneNumber,
    String? profileImageUrl,
  }) async {
    _currentUser = _currentUser?.copyWith(name: name);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UserRepository implements UserRepository {
  _UserRepository({this.profile, this.throwOnRead = false});

  UserModel? profile;
  bool throwOnRead;

  @override
  Future<UserModel?> getUserById(String uid) => throwOnRead
      ? Future<UserModel?>.error(StateError('offline'))
      : Future<UserModel?>.value(profile);

  @override
  Stream<UserModel?> getUserStream(String uid) => const Stream.empty();

  @override
  Future<void> updateUser(UserModel user) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Map<String, dynamic> _arb(String code) => json.decode(
      File('lib/src/common/localization/app_$code.arb').readAsStringSync(),
    ) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AuthViewModel.displayName never falls back to the phone number', () {
    test('phone sign-up whose profile has no name: empty, not the number',
        () async {
      final vm = AuthViewModel(
        authRepository: _AuthRepository(_phoneSession()),
        userRepository: _UserRepository(profile: _phoneProfile()),
      );
      await _settle();

      expect(vm.status, AuthStatus.authenticated);
      expect(vm.profileHydration, ProfileHydrationStatus.resolved);
      expect(vm.currentUser?.phoneNumber, _phone,
          reason: 'the number itself is kept for the identity line');
      expect(vm.displayName, isEmpty);
      vm.dispose();
    });

    test('the profile cannot be read: still empty, not the number', () async {
      final vm = AuthViewModel(
        authRepository: _AuthRepository(_phoneSession()),
        userRepository: _UserRepository(throwOnRead: true),
      );
      await _settle();

      expect(vm.profileHydration, ProfileHydrationStatus.failed);
      expect(vm.displayName, isEmpty);
      vm.dispose();
    });

    test('the saved profile name is shown', () async {
      final vm = AuthViewModel(
        authRepository: _AuthRepository(_phoneSession()),
        userRepository: _UserRepository(profile: _phoneProfile(name: 'Rana')),
      );
      await _settle();

      expect(vm.displayName, 'Rana');
      vm.dispose();
    });

    test('a name saved later (Edit Profile) replaces the empty one', () async {
      final vm = AuthViewModel(
        authRepository: _AuthRepository(_phoneSession()),
        userRepository: _UserRepository(profile: _phoneProfile()),
      );
      await _settle();
      expect(vm.displayName, isEmpty);

      final result = await vm.saveProfile(name: 'Rana');

      expect(result.namePersisted, isTrue);
      expect(vm.displayName, 'Rana');
      vm.dispose();
    });

    test('an e-mail account keeps its e-mail fallback', () async {
      final session = UserModel(
        uid: _uid,
        name: '',
        email: 'broker.one@example.test',
        createdAt: DateTime(2026, 12, 3),
        isEmailVerified: true,
        subscription: _subscription(),
      );
      final vm = AuthViewModel(
        authRepository: _AuthRepository(session),
        userRepository: _UserRepository(profile: session),
      );
      await _settle();

      expect(vm.displayName, 'broker.one');
      vm.dispose();
    });
  });

  group('screens never present the number as a name', () {
    test('Profile\'s display name has no phone fallback', () {
      final source = _source('lib/src/viewmodels/profile_viewmodel.dart');
      final start = source.indexOf('String get displayName {');
      expect(start, isNot(-1));
      final end = source.indexOf('\n  }\n', start);
      expect(source.substring(start, end).contains('phoneNumber'), isFalse);
    });

    test('the header greets generically when there is no name', () {
      final source = _source('lib/src/views/Widgets/user_screen_header.dart');
      expect(source.contains("translate('greetingNoName')"), isTrue);
      expect(source.contains('phoneNumber'), isFalse);
      expect(source.contains('favoritesGuestUser'), isFalse,
          reason: 'a signed-in account is not a guest');
    });

    for (final code in ['en', 'ar']) {
      test('$code: the generic greeting exists and holds no placeholder', () {
        final text = (_arb(code)['greetingNoName'] as String?)?.trim() ?? '';
        expect(text, isNotEmpty);
        expect(text.contains(RegExp(r'[{}0-9]')), isFalse);
      });
    }
  });
}
