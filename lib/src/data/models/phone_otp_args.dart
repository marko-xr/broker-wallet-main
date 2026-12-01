import 'package:broker_wallet/src/services/phone_input_service.dart';

/// What the phone code screen needs to finish a phone sign-in or sign-up.
///
/// Supabase Auth keeps the pending code on the server, so nothing here is
/// secret and no verification id is carried. [phoneNumber] is the E.164
/// number the code was sent to; [codeSentAt] lets the resend countdown start
/// from when the code was actually requested.
class PhoneOtpArgs {
  final String phoneNumber;
  final bool isSignup;
  final String? displayName;
  final DateTime? codeSentAt;

  const PhoneOtpArgs({
    required this.phoneNumber,
    required this.isSignup,
    this.displayName,
    this.codeSentAt,
  });

  String get formattedPhone => PhoneInputService.formatForDisplay(phoneNumber);

  /// The route `extra` form. GoRouter serializes the whole route stack after
  /// every navigation and rebuilds it from that copy whenever its refresh
  /// listenable fires (here: on every `AuthViewModel` notification, the first
  /// one being the start of verification). Without a JSON form the copy holds
  /// `null`, `/phone-otp` falls back to Sign in, and the code screen is
  /// replaced by Sign in while the code is being verified.
  Map<String, dynamic> toJson() => {
        'phoneNumber': phoneNumber,
        'isSignup': isSignup,
        if (displayName != null) 'displayName': displayName,
        if (codeSentAt != null)
          'codeSentAt': codeSentAt!.toUtc().toIso8601String(),
      };

  /// Reads a `/phone-otp` route `extra`: the object itself after a push, or
  /// its [toJson] form after GoRouter rebuilt the stack. Anything else,
  /// including a map without a number, is null: no pending code.
  static PhoneOtpArgs? fromRouteExtra(Object? extra) {
    if (extra is PhoneOtpArgs) {
      return extra.phoneNumber.isEmpty ? null : extra;
    }
    if (extra is! Map) return null;
    final phone = extra['phoneNumber'];
    if (phone is! String || phone.isEmpty) return null;
    final isSignup = extra['isSignup'];
    final name = extra['displayName'];
    final sentAt = extra['codeSentAt'];
    return PhoneOtpArgs(
      phoneNumber: phone,
      isSignup: isSignup is bool && isSignup,
      displayName: name is String ? name : null,
      codeSentAt: sentAt is String ? DateTime.tryParse(sentAt) : null,
    );
  }

  static PhoneOtpArgs empty() {
    return const PhoneOtpArgs(phoneNumber: '', isSignup: false);
  }

  PhoneOtpArgs copyWith({
    String? phoneNumber,
    bool? isSignup,
    String? displayName,
    DateTime? codeSentAt,
  }) {
    return PhoneOtpArgs(
      phoneNumber: phoneNumber ?? this.phoneNumber,
      isSignup: isSignup ?? this.isSignup,
      displayName: displayName ?? this.displayName,
      codeSentAt: codeSentAt ?? this.codeSentAt,
    );
  }
}
