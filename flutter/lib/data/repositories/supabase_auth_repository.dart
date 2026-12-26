import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/i18n/strings.dart';
import '../../core/notifications/fcm_service.dart';
import '../../domain/models/user_model.dart';
import '../../domain/repositories/auth_repository.dart';
import '../receipt_store.dart';

/// Auth backed by Supabase (phone number + PIN, verified server-side by the
/// `auth-gateway` Edge Function, which mints a real Supabase session — see
/// docs/supabase-migration-plan.md).
///
/// Texted codes are Supabase Auth's own phone OTP. The session it answers with
/// is only proof for the gateway (`register`, `pin-reset`): it lives in
/// [_otpAuth], in memory, and never becomes the app's signed-in session.
///
/// Who is signed in is Supabase's own persisted session; the profile behind
/// it is read from `profiles` every time. Nothing about the user is kept on
/// the phone, except what the buyer's saved receipt already carries
/// ([ReceiptStore]), which lets an offline restart still reach the receipt.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({
    required SupabaseClient client,
    required GoTrueClient otpAuth,
    FcmService? fcmService,
    ReceiptStore? receipts,
  }) : _client = client,
       _otpAuth = otpAuth,
       _fcmService = fcmService,
       _receipts = receipts ?? ReceiptStore();

  final SupabaseClient _client;
  final GoTrueClient _otpAuth;

  /// The session for the last code entered, kept so that a step failing after
  /// it (no signal) can be repeated without paying for another text.
  ({String phone, String token})? _proof;
  final FcmService? _fcmService;
  final ReceiptStore _receipts;

  /// Every profile column the app reads. Named, never `*`: `pin_hash` is
  /// revoked in SQL and asking for it fails the whole request.
  static const _profileColumns = 'id, phone, name, role, verification_status';

  static UserModel _userFromRow(Map<String, dynamic> row) => UserModel(
    id: row['id'] as String,
    phone: (row['phone'] as String?) ?? '',
    name: (row['name'] as String?) ?? '',
    role: row['role'] == 'owner' ? UserRole.owner : UserRole.buyer,
    verificationStatus: row['verification_status'] == 'verified'
        ? VerificationStatus.verified
        : VerificationStatus.pending,
  );

  Future<Map<String, dynamic>> _invoke(
    String action,
    Map<String, dynamic> payload, {
    String? token,
  }) async {
    final res = await _client.functions.invoke(
      'auth-gateway',
      body: {'action': action, ...payload},
      headers: token == null ? null : {'Authorization': 'Bearer $token'},
    );
    final data = res.data;
    if (data is Map && data['error'] != null) {
      throw Exception(data['error'].toString());
    }
    return Map<String, dynamic>.from(data as Map);
  }

  /// A gateway call where the server saying no (401 wrong PIN/code, 404 unknown
  /// number) is an answer, not a failure: null. Anything else -- no connection, a
  /// timeout, a 5xx -- is rethrown, so the caller never reports "wrong PIN" or
  /// "not registered" for a network that never answered.
  Future<T?> _answered<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on FunctionException catch (e) {
      if (e.status == 401 || e.status == 404) return null;
      if (e.status == 429) {
        throw const AccountBlockedException('login_locked');
      }
      if (e.status == 403) {
        final details = e.details;
        final reason = details is Map ? details['error'] : null;
        if (reason == 'account_disabled' || reason == 'store_archived') {
          throw AccountBlockedException(reason as String);
        }
      }
      rethrow;
    }
  }

  Future<UserModel> _applySession(Map<String, dynamic> result) async {
    await _client.auth.setSession(result['refreshToken'] as String);
    final profile = Map<String, dynamic>.from(result['profile'] as Map);
    unawaited(_fcmService?.registerCurrentDeviceToken());
    return UserModel(
      id: profile['remoteId'] as String,
      phone: profile['phone'] as String? ?? '',
      name: profile['name'] as String? ?? '',
      role: profile['role'] == 'owner' ? UserRole.owner : UserRole.buyer,
      verificationStatus: profile['verificationStatus'] == 'verified'
          ? VerificationStatus.verified
          : VerificationStatus.pending,
    );
  }

  @override
  Future<UserModel?> login({required String phone, required String pin}) async {
    return _answered(() async {
      final result = await _invoke('login-pin', {
        'phone': phone.trim(),
        'pin': pin.trim(),
      });
      return _applySession(result);
    });
  }

  @override
  Future<UserModel?> restoreSession() async {
    final authUser = _client.auth.currentUser;
    if (authUser == null) return null;
    try {
      return await findById(authUser.id);
    } catch (_) {
      // No signal at startup: a buyer with a saved receipt still gets in, far
      // enough to show it at the bakery. Nobody else does.
      final receipt = await _receipts.load();
      if (receipt == null || receipt.userId != authUser.id) rethrow;
      return UserModel(
        id: receipt.userId,
        phone: receipt.userPhone ?? '',
        name: receipt.userName ?? '',
        verificationStatus: VerificationStatus.verified,
      );
    }
  }

  @override
  Future<UserModel?> findById(String id) async {
    final row = await _client
        .from('profiles')
        .select(_profileColumns)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : _userFromRow(row);
  }

  @override
  Future<bool> phoneExists(String phone) async {
    try {
      final result = await _invoke('check-availability', {
        'phone': phone.trim(),
      });
      return result['phoneExists'] as bool? ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  String? validateRegistration({
    required String phone,
    required String pin,
    required String name,
  }) {
    if (phone.trim().isEmpty || pin.trim().length != 4 || name.trim().isEmpty) {
      return Strings.registerError;
    }
    return null;
  }

  @override
  Future<UserModel> register({
    required String phone,
    required String pin,
    required String name,
    required String code,
  }) async {
    late UserModel user;
    final result = await _withCode(phone, code, (token) async {
      final reply = await _invoke('register', {
        'pin': pin.trim(),
        'name': name.trim(),
      }, token: token);
      user = await _applySession(reply);
    });
    return switch (result) {
      SmsCodeResult.ok => user,
      SmsCodeResult.wrongCode => throw const AccountBlockedException(
        'wrong_code',
      ),
      SmsCodeResult.expiredCode => throw const AccountBlockedException(
        'code_expired',
      ),
      SmsCodeResult.tooMany => throw const AccountBlockedException(
        'rate_limited',
      ),
      _ => throw Exception('register refused: ${result.name}'),
    };
  }

  @override
  Future<UserModel> updateProfile({required String name}) async {
    final row = await _client
        .rpc('update_my_profile', params: {'p_name': name.trim()})
        .single();
    return _userFromRow(row);
  }

  @override
  Future<ChangePinResult> changePin({
    required String currentPin,
    required String newPin,
  }) async {
    final word = await _client.rpc(
      'change_my_pin',
      params: {'p_old': currentPin, 'p_new': newPin},
    );
    return ChangePinResult.fromServer(word as String?);
  }

  static SmsCodeResult _gatewayRefusal(FunctionException e) {
    final details = e.details;
    return SmsCodeResult.fromServer(
      details is Map ? details['error'] as String? : null,
    );
  }

  /// Auth knows numbers in international form.
  static String _international(String phone) =>
      '+970${phone.trim().substring(1)}';

  static final _secondsLeft = RegExp(r'after (\d+) seconds');

  @override
  Future<({SmsCodeResult result, int retryAfter})> requestCode(
    String phone, {
    bool signUp = false,
  }) async {
    ({SmsCodeResult result, int retryAfter}) refused(SmsCodeResult result) =>
        (result: result, retryAfter: 0);
    try {
      // Auth would text a registered number too, and sign it in.
      if (signUp) {
        final reply = await _invoke('check-availability', {
          'phone': phone.trim(),
        });
        if (reply['phoneExists'] == true) {
          return refused(SmsCodeResult.alreadyRegistered);
        }
      }
      _proof = null;
      await _otpAuth.signInWithOtp(
        phone: _international(phone),
        shouldCreateUser: signUp,
      );
      return (result: SmsCodeResult.ok, retryAfter: 60);
    } on FunctionException catch (e) {
      if (e.status >= 500) rethrow;
      return refused(_gatewayRefusal(e));
    } on AuthRetryableFetchException {
      rethrow; // no answer from the server
    } on AuthException catch (e) {
      // Asked again within a minute: the code just texted still works.
      final wait = _secondsLeft.firstMatch(e.message);
      if (wait != null) {
        return (
          result: SmsCodeResult.ok,
          retryAfter: int.parse(wait.group(1)!),
        );
      }
      return refused(switch (e.code) {
        'over_sms_send_rate_limit' ||
        'over_request_rate_limit' => SmsCodeResult.tooMany,
        'otp_disabled' => SmsCodeResult.notRegistered,
        // The send-sms hook's own words.
        _ => SmsCodeResult.fromServer(e.message),
      });
    }
  }

  /// Has Auth check [code], then runs [use] with the session it gives. Returns
  /// why not when the code is refused.
  Future<SmsCodeResult> _withCode(
    String phone,
    String code,
    Future<void> Function(String token) use,
  ) async {
    try {
      var proof = _proof;
      if (proof == null || proof.phone != phone.trim()) {
        final reply = await _otpAuth.verifyOTP(
          phone: _international(phone),
          token: code.trim(),
          type: OtpType.sms,
        );
        proof = (phone: phone.trim(), token: reply.session!.accessToken);
        _proof = proof;
      }
      await use(proof.token);
      _proof = null;
      return SmsCodeResult.ok;
    } on AuthRetryableFetchException {
      rethrow; // no answer from the server
    } on AuthException catch (e) {
      return switch (e.code) {
        // Auth says the same for a wrong code and an old one.
        'otp_expired' => SmsCodeResult.wrongCode,
        'over_request_rate_limit' => SmsCodeResult.tooMany,
        _ => SmsCodeResult.failed,
      };
    } on FunctionException catch (e) {
      final result = _gatewayRefusal(e);
      if (result == SmsCodeResult.expiredCode) _proof = null;
      return result;
    }
  }

  @override
  Future<SmsCodeResult> confirmPinReset({
    required String phone,
    required String code,
    required String newPin,
  }) => _withCode(
    phone,
    code,
    (token) => _invoke('pin-reset', {'pin': newPin.trim()}, token: token),
  );

  @override
  Future<DeleteAccountResult> deleteAccount() async {
    try {
      await _client.rpc('delete_my_account');
      return DeleteAccountResult.deleted;
    } on PostgrestException catch (e) {
      if (e.message.contains('active booking')) {
        return DeleteAccountResult.activeBooking;
      }
      if (e.message.contains('account managed by support')) {
        return DeleteAccountResult.managedBySupport;
      }
      rethrow;
    }
  }

  @override
  Future<void> logout() async {
    // Before signOut: the device_tokens RLS policy needs a live session, and
    // a token left behind keeps pushing this user's batch alerts to whoever
    // holds the phone next. Best-effort — a dead connection must never trap
    // someone in a signed-in state they asked to leave.
    try {
      await _fcmService?.unregisterCurrentDeviceToken();
    } catch (_) {
      // ignored: logout proceeds regardless
    }
    // signOut() revokes the session on the server, so it throws when the
    // backend is down. Signing out is a local decision first: the local
    // session is dropped regardless, or a dead connection leaves the person
    // pressing "sign out" with nothing happening.
    try {
      await _client.auth.signOut();
    } catch (_) {
      // ignored: the server-side revoke is best effort
    }
    // The receipt carries this buyer's name and phone number.
    await _receipts.clear();
  }
}
