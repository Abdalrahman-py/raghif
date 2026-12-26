import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:raghif/data/repositories/supabase_auth_repository.dart';
import 'package:raghif/domain/repositories/auth_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockSupabaseClient extends Mock implements SupabaseClient {}

class MockGoTrueClient extends Mock implements GoTrueClient {}

class MockFunctionsClient extends Mock implements FunctionsClient {}

/// Texted codes: Supabase Auth makes and checks them, the gateway acts on the
/// session it returns.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const phone = '0599111111';

  late MockFunctionsClient functions;
  late MockGoTrueClient auth;
  late MockGoTrueClient otpAuth;
  late SupabaseAuthRepository repo;

  /// Every gateway call: its action and the token it carried.
  late List<(String, String?)> calls;
  late Object Function(String action) gateway;

  setUpAll(() => registerFallbackValue(OtpType.sms));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final client = MockSupabaseClient();
    functions = MockFunctionsClient();
    auth = MockGoTrueClient();
    otpAuth = MockGoTrueClient();
    calls = [];
    gateway = (_) => {'phoneExists': false};
    when(() => client.functions).thenReturn(functions);
    when(() => client.auth).thenReturn(auth);
    when(
      () => functions.invoke(
        'auth-gateway',
        body: any(named: 'body'),
        headers: any(named: 'headers'),
      ),
    ).thenAnswer((call) async {
      final action = (call.namedArguments[#body] as Map)['action'] as String;
      final headers = call.namedArguments[#headers] as Map<String, String>?;
      calls.add((action, headers?['Authorization']));
      final reply = gateway(action);
      if (reply is Exception) throw reply;
      return FunctionResponse(status: 200, data: reply);
    });
    when(
      () => otpAuth.signInWithOtp(
        phone: any(named: 'phone'),
        shouldCreateUser: any(named: 'shouldCreateUser'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => otpAuth.verifyOTP(
        phone: any(named: 'phone'),
        token: any(named: 'token'),
        type: any(named: 'type'),
      ),
    ).thenAnswer(
      (_) async => AuthResponse(
        session: Session(
          accessToken: 'proof',
          tokenType: 'bearer',
          user: const User(
            id: 'u1',
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-12-26T09:00:00Z',
          ),
        ),
      ),
    );
    repo = SupabaseAuthRepository(client: client, otpAuth: otpAuth);
  });

  void sendingFails(Exception error) => when(
    () => otpAuth.signInWithOtp(
      phone: any(named: 'phone'),
      shouldCreateUser: any(named: 'shouldCreateUser'),
    ),
  ).thenThrow(error);

  Future<SmsCodeResult> reset() =>
      repo.confirmPinReset(phone: phone, code: '12345678', newPin: '5921');

  test('codes are asked for from Auth, in international form', () async {
    expect(
      (await repo.requestCode(phone, signUp: true)).result,
      SmsCodeResult.ok,
    );
    verify(
      () =>
          otpAuth.signInWithOtp(phone: '+970599111111', shouldCreateUser: true),
    ).called(1);

    // A forgotten PIN never creates an account.
    await repo.requestCode(phone);
    verify(
      () => otpAuth.signInWithOtp(
        phone: '+970599111111',
        shouldCreateUser: false,
      ),
    ).called(1);
  });

  test('signing up with a registered number texts nothing', () async {
    gateway = (_) => {'phoneExists': true};
    expect(
      (await repo.requestCode(phone, signUp: true)).result,
      SmsCodeResult.alreadyRegistered,
    );
    verifyZeroInteractions(otpAuth);
  });

  test('refusals from Auth and from its SMS hook are told apart', () async {
    for (final (error, expected) in [
      (
        const AuthApiException(
          'SMS rate limit exceeded',
          code: 'over_sms_send_rate_limit',
        ),
        SmsCodeResult.tooMany,
      ),
      (
        const AuthApiException(
          'Signups not allowed for otp',
          code: 'otp_disabled',
        ),
        SmsCodeResult.notRegistered,
      ),
      (const AuthApiException('rate_limited'), SmsCodeResult.tooMany),
      (
        const AuthApiException('account_disabled'),
        SmsCodeResult.accountDisabled,
      ),
      (const AuthApiException('sms_failed'), SmsCodeResult.failed),
    ]) {
      sendingFails(error);
      expect((await repo.requestCode(phone)).result, expected);
    }
  });

  test('asking twice within a minute keeps the code already texted', () async {
    sendingFails(
      const AuthApiException(
        'For security purposes, you can only request this after 42 seconds.',
        code: 'over_sms_send_rate_limit',
      ),
    );
    expect(await repo.requestCode(phone), (
      result: SmsCodeResult.ok,
      retryAfter: 42,
    ));
  });

  test('no connection is not a refusal: it throws', () async {
    sendingFails(AuthRetryableFetchException());
    await expectLater(
      repo.requestCode(phone),
      throwsA(isA<AuthRetryableFetchException>()),
    );
  });

  test('a right code resets the PIN without signing the app in', () async {
    gateway = (_) => {'ok': true};
    expect(await reset(), SmsCodeResult.ok);
    expect(calls, [('pin-reset', 'Bearer proof')]);
    verifyZeroInteractions(auth);
  });

  test('a wrong code never reaches the gateway', () async {
    when(
      () => otpAuth.verifyOTP(
        phone: any(named: 'phone'),
        token: any(named: 'token'),
        type: any(named: 'type'),
      ),
    ).thenThrow(
      const AuthApiException(
        'Token has expired or is invalid',
        code: 'otp_expired',
      ),
    );
    expect(await reset(), SmsCodeResult.wrongCode);
    expect(calls, isEmpty);
    await expectLater(
      repo.register(phone: phone, pin: '5921', name: 'x', code: '00000000'),
      throwsA(
        isA<AccountBlockedException>().having(
          (e) => e.reason,
          'reason',
          'wrong_code',
        ),
      ),
    );
  });

  test('a failure after the code can be repeated without a new text', () async {
    gateway = (_) => const FunctionException(status: 500);
    expect(await reset(), SmsCodeResult.failed);
    gateway = (_) => {'ok': true};
    expect(await reset(), SmsCodeResult.ok);
    verify(
      () => otpAuth.verifyOTP(
        phone: any(named: 'phone'),
        token: any(named: 'token'),
        type: any(named: 'type'),
      ),
    ).called(1);
  });
}
