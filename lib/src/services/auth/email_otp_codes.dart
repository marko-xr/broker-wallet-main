// Pure logic for the email one-time codes. No Flutter, no Supabase client, no
// I/O: every rule here can be run and mutated under the plain Dart VM.
//
// It decides nothing about delivery and generates nothing. The codes are
// GoTrue's own: this file only says which official verification type each
// operation uses, turns what the user typed into what GoTrue will accept, and
// holds the resend and attempt policy that mirrors the hosted settings.

/// The authentication operation a code was sent for.
///
/// Each value maps to exactly one official Supabase `OtpType`
/// ([gotrueTypeName]); there is no value here that GoTrue cannot verify.
enum EmailOtpPurpose {
  /// A new account confirming its address. GoTrue: `signup`.
  signUpConfirmation,

  /// Forgotten password. GoTrue: `recovery`. Verifying it returns a session
  /// in which, and only in which, a new password may be set.
  passwordRecovery,

  /// Secure email change, the code sent to the address already on the
  /// account. GoTrue: `email_change`.
  emailChangeCurrent,

  /// Secure email change, the code sent to the new address. GoTrue:
  /// `email_change`. Two separate codes exist whenever the hosted project has
  /// "Secure email change" on, and BOTH must be verified.
  emailChangeNew,

  /// Adding an address to an account that has none (provider-only accounts).
  /// GoTrue: `email_change` as well: GoTrue treats it as a change from empty.
  addEmail,
}

extension EmailOtpPurposeTypes on EmailOtpPurpose {
  /// The wire name of the official GoTrue verification type.
  ///
  /// Kept as a string so this file stays free of the Supabase packages and can
  /// run under the plain Dart VM; the repository maps it to the SDK's enum.
  String get gotrueTypeName => switch (this) {
        EmailOtpPurpose.signUpConfirmation => 'signup',
        EmailOtpPurpose.passwordRecovery => 'recovery',
        EmailOtpPurpose.emailChangeCurrent => 'email_change',
        EmailOtpPurpose.emailChangeNew => 'email_change',
        EmailOtpPurpose.addEmail => 'email_change',
      };

  /// Whether verifying this code establishes a signed-in session.
  ///
  /// `signup` and `recovery` do; an email-change confirmation does not, it
  /// only advances the change. Callers must not treat a change confirmation as
  /// a sign-in.
  bool get establishesSession => switch (this) {
        EmailOtpPurpose.signUpConfirmation => true,
        EmailOtpPurpose.passwordRecovery => true,
        EmailOtpPurpose.emailChangeCurrent => false,
        EmailOtpPurpose.emailChangeNew => false,
        EmailOtpPurpose.addEmail => false,
      };

  /// Whether the hosted "Secure email change" setting means a second code is
  /// still owed after this one.
  bool get isHalfOfAPair => switch (this) {
        EmailOtpPurpose.emailChangeCurrent => true,
        EmailOtpPurpose.emailChangeNew => true,
        _ => false,
      };
}

/// What this build believes the hosted GoTrue email-OTP settings are.
///
/// **These MIRROR the hosted project; they do not control it.** Supabase
/// decides the real length and lifetime, and a build that disagrees with the
/// dashboard will show the wrong number of boxes or the wrong countdown. The
/// values must be read from Authentication -> Providers -> Email and supplied
/// with `--dart-define`; the defaults here are only Supabase's documented
/// defaults, which is why [assertMirrorsHostedSettings] exists.
class EmailOtpSettings {
  const EmailOtpSettings({
    required this.length,
    required this.expiry,
    required this.resendCooldown,
    this.maxAttempts = 5,
  });

  /// How many digits the code has. GoTrue allows 6 to 10.
  final int length;

  /// How long a code stays valid. GoTrue's own expiry; the countdown shown to
  /// the user must never outlast it.
  final Duration expiry;

  /// The shortest gap between two sends, mirroring the hosted `max_frequency`.
  final Duration resendCooldown;

  /// How many wrong codes this build accepts before it stops asking and sends
  /// the user back. A client-side limit on top of GoTrue's own: it protects
  /// the user's rate budget, it is not the security boundary.
  final int maxAttempts;

  /// Throws when the values cannot be a real GoTrue configuration, so a bad
  /// `--dart-define` fails at startup instead of drawing a broken screen.
  void assertMirrorsHostedSettings() {
    if (length < 6 || length > 10) {
      throw ArgumentError.value(
        length,
        'length',
        'GoTrue email OTP length is 6 to 10 digits',
      );
    }
    if (expiry <= Duration.zero || expiry > const Duration(hours: 24)) {
      throw ArgumentError.value(
        expiry,
        'expiry',
        'GoTrue email OTP expiry must be positive and at most 24 hours',
      );
    }
    if (resendCooldown < Duration.zero || resendCooldown > expiry) {
      throw ArgumentError.value(
        resendCooldown,
        'resendCooldown',
        'a resend cooldown longer than the expiry would strand the user',
      );
    }
    if (maxAttempts < 1) {
      throw ArgumentError.value(maxAttempts, 'maxAttempts', 'must be positive');
    }
  }
}

/// Turns what the user typed into what GoTrue will accept, or null.
///
/// Arabic is a first-class language here, and an Arabic keyboard produces
/// Arabic-Indic digits, which GoTrue would reject as a wrong code. Pasting a
/// code out of a mail client brings spaces, bidirectional marks and sometimes
/// the surrounding sentence. Both are the user entering the right code, so
/// both are normalized rather than refused:
///
/// * Arabic-Indic (U+0660..U+0669) and Extended Arabic-Indic (U+06F0..U+06F9)
///   digits become ASCII.
/// * Everything that is not a digit is dropped, bidi marks included.
/// * The result must be exactly [length] digits, otherwise null.
///
/// Returns null rather than a guess: a 12-digit paste is not a 6-digit code
/// with extra characters, and submitting its first six would burn an attempt.
String? normalizeEmailOtpCode(String raw, {required int length}) {
  final digits = StringBuffer();
  for (final rune in raw.runes) {
    if (rune >= 0x30 && rune <= 0x39) {
      digits.writeCharCode(rune);
    } else if (rune >= 0x0660 && rune <= 0x0669) {
      digits.writeCharCode(0x30 + (rune - 0x0660));
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      digits.writeCharCode(0x30 + (rune - 0x06F0));
    }
  }
  final code = digits.toString();
  return code.length == length ? code : null;
}

/// Arabic-Indic (U+0660-0669) and Extended Arabic-Indic / Persian
/// (U+06F0-06F9) digits as ASCII; every other character unchanged.
///
/// One-to-one, so a text field can apply it while the user types without
/// moving the cursor: an Arabic or Persian keyboard then types a code the
/// digits-only field keeps, instead of one it silently drops.
String foldLocalDigits(String text) {
  final folded = StringBuffer();
  for (final rune in text.runes) {
    if (rune >= 0x0660 && rune <= 0x0669) {
      folded.writeCharCode(0x30 + (rune - 0x0660));
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      folded.writeCharCode(0x30 + (rune - 0x06F0));
    } else {
      folded.writeCharCode(rune);
    }
  }
  return folded.toString();
}

/// An address shown where someone else might read the screen: the first and
/// last character of the local part, the domain in full. Enough for the
/// owner to recognise their own mailbox, not enough to learn it.
///
/// Used for an account's EXISTING address in security prompts. An address
/// the user has just typed is shown in full instead, so a typo can be seen.
String maskEmailAddress(String email) {
  final address = email.trim();
  final at = address.lastIndexOf('@');
  if (at <= 0 || at == address.length - 1) return address.isEmpty ? '' : '•••';
  final local = address.substring(0, at);
  final domain = address.substring(at);
  final runes = local.runes.toList();
  final String shown;
  if (runes.length == 1) {
    shown = '•';
  } else if (runes.length == 2) {
    shown = '${String.fromCharCode(runes.first)}•';
  } else {
    shown = '${String.fromCharCode(runes.first)}•••'
        '${String.fromCharCode(runes.last)}';
  }
  return '$shown$domain';
}

/// Whole minutes a code stays valid, rounded UP so the screen never promises
/// less than the server allows (and never "0 minutes").
int emailOtpValidityMinutes(Duration expiry) {
  final seconds = expiry.inSeconds;
  if (seconds <= 0) return 0;
  return (seconds + 59) ~/ 60;
}

/// Why a code could not be submitted, without saying anything a caller could
/// use to tell a real address from an unknown one.
enum EmailOtpRefusal {
  /// Not the expected number of digits yet, or not digits at all.
  incomplete,

  /// The same code was just submitted and refused; resubmitting it would
  /// spend an attempt on a known-wrong value.
  alreadyTried,

  /// This build's attempt limit is used up.
  tooManyAttempts,

  /// The code GoTrue sent has expired; a new one must be requested.
  expired,
}

/// One screen's worth of code entry: the attempt budget, the resend cooldown
/// and the expiry clock, with no timers and no I/O.
///
/// Time is injected, so every boundary is exercised exactly rather than waited
/// for. The guard never *verifies* - it only decides whether a submission is
/// worth making - and it is deliberately ignorant of the code's value: it
/// remembers only hashes of what was already refused.
class EmailOtpEntryGuard {
  EmailOtpEntryGuard({
    required this.settings,
    required DateTime sentAt,
  }) : _sentAt = sentAt;

  final EmailOtpSettings settings;
  DateTime _sentAt;
  final Set<int> _refused = <int>{};
  int _attempts = 0;

  /// When the current code stops being valid.
  DateTime get expiresAt => _sentAt.add(settings.expiry);

  /// When another code may be asked for.
  DateTime get resendAllowedAt => _sentAt.add(settings.resendCooldown);

  int get attemptsUsed => _attempts;
  int get attemptsLeft => settings.maxAttempts - _attempts;

  bool isExpired(DateTime now) => !now.isBefore(expiresAt);

  bool canResend(DateTime now) => !now.isBefore(resendAllowedAt);

  /// How long until a resend is allowed, never negative.
  Duration resendIn(DateTime now) {
    final left = resendAllowedAt.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  /// A new code was sent: the clock restarts and the refused values are
  /// forgotten, because they say nothing about the new code. The attempt
  /// budget is NOT refilled - otherwise resending would be a way around it.
  void onCodeResent(DateTime sentAt) {
    _sentAt = sentAt;
    _refused.clear();
  }

  /// The normalized code to submit, or the reason not to.
  ///
  /// Call [onRefused] when the server rejects it and [onAccepted] when it
  /// succeeds; nothing here infers the outcome.
  ({String? code, EmailOtpRefusal? refusal}) prepare(
    String raw, {
    required DateTime now,
  }) {
    if (isExpired(now)) return (code: null, refusal: EmailOtpRefusal.expired);
    if (attemptsLeft <= 0) {
      return (code: null, refusal: EmailOtpRefusal.tooManyAttempts);
    }
    final code = normalizeEmailOtpCode(raw, length: settings.length);
    if (code == null) {
      return (code: null, refusal: EmailOtpRefusal.incomplete);
    }
    if (_refused.contains(code.hashCode)) {
      return (code: null, refusal: EmailOtpRefusal.alreadyTried);
    }
    return (code: code, refusal: null);
  }

  /// The server refused [code]: it is remembered as wrong and an attempt is
  /// spent. Only a code [prepare] returned should reach this.
  void onRefused(String code) {
    _refused.add(code.hashCode);
    _attempts++;
  }

  /// The server accepted a code. The budget is closed so a late second
  /// submission of the same screen cannot start another verification.
  void onAccepted() {
    _attempts = settings.maxAttempts;
  }
}
