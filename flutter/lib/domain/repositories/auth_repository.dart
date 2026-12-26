import '../models/user_model.dart';

/// The server answered the sign-in, but this account may not use the app right
/// now: an administrator disabled it, or its bakery was archived. Not a wrong
/// PIN and not a network failure, so it gets its own message.
class AccountBlockedException implements Exception {
  const AccountBlockedException(this.reason);

  /// `account_disabled`, `store_archived`, `login_locked` (too many wrong
  /// PINs), `rate_limited` (too many sign-ups from one network), or for a
  /// sign-up code `wrong_code` / `code_expired`.
  final String reason;

  @override
  String toString() => 'AccountBlockedException($reason)';
}

/// What the server said to a PIN change (`change_my_pin`).
enum ChangePinResult {
  ok,
  wrongPin,
  locked,
  weakPin,
  invalidPin,
  samePin,
  notAllowed;

  /// The server's status word -> result. Anything unrecognized is treated as
  /// not allowed rather than as success.
  static ChangePinResult fromServer(String? word) => switch (word) {
    'ok' => ok,
    'wrong_pin' => wrongPin,
    'locked' => locked,
    'weak_pin' => weakPin,
    'invalid_pin' => invalidPin,
    'same_pin' => samePin,
    _ => notAllowed,
  };
}

/// What the server said about a texted code (sign-up or forgotten PIN).
enum SmsCodeResult {
  ok,
  wrongCode,
  expiredCode,
  weakPin,
  notRegistered,
  alreadyRegistered,
  tooMany,
  accountDisabled,
  storeArchived,

  /// The text could not be sent, or any refusal this app does not know.
  failed;

  static SmsCodeResult fromServer(String? error) => switch (error) {
    'wrong_code' => wrongCode,
    'code_expired' => expiredCode,
    'weak_pin' || 'invalid_pin' => weakPin,
    'phone_not_found' || 'invalid_phone' => notRegistered,
    'phone already registered' => alreadyRegistered,
    'rate_limited' => tooMany,
    'account_disabled' => accountDisabled,
    'store_archived' => storeArchived,
    _ => failed,
  };
}

/// What the server said to a self-serve account deletion (`delete_my_account`).
enum DeleteAccountResult {
  deleted,

  /// A booking still to collect today or later holds a bag (and maybe a
  /// wallet payment to refund); deletion waits until it is done.
  activeBooking,

  /// Bakery owners and admins are deleted by support.
  managedBySupport,
}

abstract class AuthRepository {
  Future<UserModel?> login({required String phone, required String pin});

  /// The signed-in user from the persisted Supabase session, with their
  /// profile read from the server; null when nobody is signed in.
  Future<UserModel?> restoreSession();

  Future<UserModel?> findById(String id);

  Future<bool> phoneExists(String phone);

  String? validateRegistration({
    required String phone,
    required String pin,
    required String name,
  });

  /// [code] is the one [requestCode] texted. Throws [AccountBlockedException]
  /// with `wrong_code` or `code_expired` when it is refused.
  Future<UserModel> register({
    required String phone,
    required String pin,
    required String name,
    required String code,
  });

  /// Only the name is editable here; the phone number is changed by support.
  Future<UserModel> updateProfile({required String name});

  /// An owner replaces their own PIN. Checked on the server: the current PIN
  /// must be right, five misses lock it for 15 minutes, and trivial PINs are
  /// refused. Throws when the server could not be reached.
  Future<ChangePinResult> changePin({
    required String currentPin,
    required String newPin,
  });

  /// Texts a code to [phone]: to choose a new PIN, or with [signUp] to prove
  /// the number before [register]. `retryAfter` is how many
  /// seconds until another code may be asked for. Throws when the server could
  /// not be reached.
  Future<({SmsCodeResult result, int retryAfter})> requestCode(
    String phone, {
    bool signUp = false,
  });

  /// Sets [newPin] if [code] is the one texted to [phone]. Does not sign in.
  /// Throws when the server could not be reached.
  Future<SmsCodeResult> confirmPinReset({
    required String phone,
    required String code,
    required String newPin,
  });

  /// Deletes the signed-in account on the server. Payment records are kept,
  /// detached from it. Throws when the server could not be reached. The
  /// caller signs out afterwards.
  Future<DeleteAccountResult> deleteAccount();

  Future<void> logout();
}
