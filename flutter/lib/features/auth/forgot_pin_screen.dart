import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/auth/pin_rules.dart';
import '../../core/i18n/strings.dart';
import '../../core/input/digits_formatter.dart';
import '../../core/support/support_contact.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/labeled_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/status_chip.dart';
import '../../domain/repositories/auth_repository.dart';
import 'sms_code.dart';

/// A forgotten PIN: text a code to the account's number, then choose a new PIN.
/// Pops with the new PIN; the login screen signs in with it. Nothing is sent
/// until the person asks, because every text costs money.
class ForgotPinScreen extends StatefulWidget {
  const ForgotPinScreen({
    super.key,
    required this.phone,
    required this.authRepository,
  });

  final String phone;
  final AuthRepository authRepository;

  @override
  State<ForgotPinScreen> createState() => _ForgotPinScreenState();
}

class _ForgotPinScreenState extends State<ForgotPinScreen> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();

  bool _sent = false;
  bool _busy = false;
  String? _error;

  /// Texts asked for so far; restarts the resend countdown.
  int _sends = 0;
  int _retryAfter = 0;

  @override
  void dispose() {
    _code.dispose();
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// Runs one request with the button busy; no answer at all is its own message.
  Future<void> _run(Future<void> Function() request) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await request();
    } catch (_) {
      if (mounted) setState(() => _error = Strings.loginOffline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(() async {
    final reply = await widget.authRepository.requestCode(widget.phone);
    if (!mounted) return;
    setState(() {
      if (reply.result == SmsCodeResult.ok) {
        _sent = true;
        _code.clear();
        _sends++;
        _retryAfter = reply.retryAfter;
      } else {
        _error = smsCodeMessage(reply.result);
      }
    });
  });

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await _run(() async {
      final pin = _pin.text.trim();
      final result = await widget.authRepository.confirmPinReset(
        phone: widget.phone,
        code: _code.text.trim(),
        newPin: pin,
      );
      if (!mounted) return;
      if (result == SmsCodeResult.ok) {
        Navigator.of(context).pop(pin);
      } else {
        setState(
          () => _error = result == SmsCodeResult.failed
              ? Strings.offlineWriteFailed
              : smsCodeMessage(result),
        );
      }
    });
  }

  Widget _digits({
    required String label,
    required TextEditingController controller,
    required int length,
    required String? Function(String?) validator,
    bool obscure = false,
    bool last = false,
    Iterable<String>? autofill,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: LabeledField(
      label: label,
      child: TextFormField(
        controller: controller,
        enabled: !_busy,
        obscureText: obscure,
        keyboardType: TextInputType.number,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        autofillHints: autofill,
        inputFormatters: [
          const AsciiDigitsFormatter(),
          LengthLimitingTextInputFormatter(length),
        ],
        validator: validator,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onFieldSubmitted: last ? (_) => _save() : null,
      ),
    ),
  );

  List<Widget> _codeStep() => [
    _digits(
      label: Strings.otpLabel,
      controller: _code,
      length: 8,
      autofill: const [AutofillHints.oneTimeCode],
      validator: validateSmsCode,
    ),
    _digits(
      label: Strings.newPinLabel,
      controller: _pin,
      length: 4,
      obscure: true,
      autofill: const [AutofillHints.newPassword],
      validator: validateNewPin,
    ),
    _digits(
      label: Strings.confirmPinLabel,
      controller: _confirm,
      length: 4,
      obscure: true,
      last: true,
      validator: (value) => value == _pin.text ? null : Strings.pinMismatch,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text(Strings.forgotPinTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _sent
                          ? Strings.otpSentTo(widget.phone)
                          : Strings.forgotPinBody(widget.phone),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (_sent) ..._codeStep(),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: Semantics(
                          liveRegion: true,
                          child: StatusChip(
                            text: error,
                            tone: StatusTone.danger,
                          ),
                        ),
                      ),
                    PrimaryButton(
                      text: _sent ? Strings.saveNewPin : Strings.sendOtp,
                      loading: _busy,
                      onPressed: _sent ? _save : _send,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_sent)
                      ResendCodeButton(
                        key: ValueKey(_sends),
                        retryAfter: _retryAfter,
                        onPressed: _busy ? null : _send,
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    const SupportWhatsAppButton(
                      message: 'مرحبًا، نسيت الرمز السري لحسابي في تطبيق رغيف.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
