import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../../domain/repositories/auth_repository.dart';

/// What to tell someone whose texted-code request was refused.
String smsCodeMessage(SmsCodeResult result) => switch (result) {
  SmsCodeResult.wrongCode => Strings.otpError,
  SmsCodeResult.expiredCode => Strings.otpExpired,
  SmsCodeResult.weakPin => Strings.pinTooWeak,
  SmsCodeResult.notRegistered => Strings.phoneNotFound,
  SmsCodeResult.alreadyRegistered => Strings.phoneAlreadyRegistered,
  SmsCodeResult.tooMany => Strings.otpTooMany,
  SmsCodeResult.accountDisabled => Strings.loginAccountDisabled,
  SmsCodeResult.storeArchived => Strings.loginStoreArchived,
  SmsCodeResult.ok || SmsCodeResult.failed => Strings.otpNotSent,
};

String? validateSmsCode(String? value) => switch ((value ?? '').length) {
  0 => Strings.otpRequired,
  8 => null,
  _ => Strings.otpLengthError,
};

/// "Resend", counting down until the server accepts another request. Give it a
/// new key after each send to restart the countdown.
class ResendCodeButton extends StatefulWidget {
  const ResendCodeButton({
    super.key,
    required this.retryAfter,
    required this.onPressed,
  });

  final int retryAfter;
  final VoidCallback? onPressed;

  @override
  State<ResendCodeButton> createState() => _ResendCodeButtonState();
}

class _ResendCodeButtonState extends State<ResendCodeButton> {
  late int _wait = widget.retryAfter;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _wait--);
      if (_wait <= 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: _wait > 0 ? null : widget.onPressed,
    child: Text(
      _wait > 0 ? Strings.resendOtpIn(_wait) : Strings.resendOtp,
      textAlign: TextAlign.center,
    ),
  );
}
