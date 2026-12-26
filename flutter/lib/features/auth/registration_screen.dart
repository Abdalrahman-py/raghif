import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/auth/pin_rules.dart';
import '../../core/di/injection.dart';
import '../../core/input/digits_formatter.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/labeled_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../domain/repositories/auth_repository.dart';
import 'bloc/auth_bloc.dart';
import 'sms_code.dart';

/// Account creation, one question per screen: name, phone, PIN, then
/// the code texted to that phone (it is also the Jawwal Pay wallet number).
///
/// The code is texted once the PIN is chosen, so only people who got that far
/// cost a message. The server decides whether the phone is
/// already registered; when it says so the form jumps back to the phone step
/// instead of leaving the person on the last screen with an error about
/// something they typed earlier.
class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({
    super.key,
    this.initialPhone,
    this.storeName,
    this.authRepository,
  });

  /// For tests; the app uses the registered one.
  final AuthRepository? authRepository;

  final String? initialPhone;

  /// The bakery the visitor was looking at when they decided to book; shown as
  /// context above the steps.
  final String? storeName;

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  static const _total = 4;
  static const _nameStep = 0;
  static const _phoneStep = 1;
  static const _pinStep = 2;
  static const _codeStep = 3;

  final _formKeys = List.generate(_total, (_) => GlobalKey<FormState>());

  late final _phoneController = TextEditingController(
    text: widget.initialPhone,
  );
  final _pinController = TextEditingController();
  final _confirmPinController = TextEditingController();
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();

  int _step = 0;
  bool _showPin = false;
  String? _formError;

  bool _sending = false;

  /// The number the last code went to: going back and forth texts again only
  /// when the number changed.
  String? _codePhone;
  int _sends = 0;
  int _retryAfter = 0;

  // Jawwal / Wataniya: this number is also the Jawwal Pay wallet number.
  static final _palestinianMobile = RegExp(r'^05[69]\d{7}$');

  @override
  void dispose() {
    _phoneController.dispose();
    _pinController.dispose();
    _confirmPinController.dispose();
    _nameController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  String? _validateName(String? value) =>
      (value ?? '').trim().isEmpty ? Strings.nameRequired : null;

  String? _validatePhone(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return Strings.phoneRequired;
    return _palestinianMobile.hasMatch(text) ? null : Strings.phoneInvalid;
  }

  String? _validateConfirmPin(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return Strings.pinRequired;
    return text == _pinController.text.trim() ? null : Strings.pinMismatch;
  }

  void _goTo(int step) {
    setState(() {
      _step = step;
      _formError = null;
    });
  }

  void _back() {
    if (_step == 0) {
      Navigator.of(context).maybePop();
    } else {
      _goTo(_step - 1);
    }
  }

  void _next() {
    FocusScope.of(context).unfocus();
    final form = _formKeys[_step].currentState;
    if (form == null || !form.validate()) return;
    if (_step == _pinStep && _codePhone != _phoneController.text.trim()) {
      _sendCode();
    } else if (_step < _total - 1) {
      _goTo(_step + 1);
    } else {
      _submit();
    }
  }

  Future<void> _sendCode() async {
    if (_sending) return;
    final phone = _phoneController.text.trim();
    setState(() {
      _sending = true;
      _formError = null;
    });
    try {
      final reply = await (widget.authRepository ?? sl<AuthRepository>())
          .requestCode(phone, signUp: true);
      if (!mounted) return;
      if (reply.result == SmsCodeResult.ok) {
        setState(() {
          _codePhone = phone;
          _codeController.clear();
          _sends++;
          _retryAfter = reply.retryAfter;
          _step = _codeStep;
        });
      } else {
        _showFailure(smsCodeMessage(reply.result));
      }
    } catch (_) {
      if (mounted) setState(() => _formError = Strings.loginOffline);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _submit() {
    setState(() => _formError = null);
    context.read<AuthBloc>().add(
      RegisterRequestedEvent(
        phone: _phoneController.text.trim(),
        pin: _pinController.text.trim(),
        name: _nameController.text.trim(),
        code: _codeController.text.trim(),
      ),
    );
  }

  /// Where an error from the server belongs, so the person lands on the step
  /// they can fix.
  void _showFailure(String message) {
    final target = switch (message) {
      Strings.phoneAlreadyRegistered => _phoneStep,
      _ => null,
    };
    setState(() {
      if (target != null) _step = target;
      _formError = message;
    });
  }

  Widget _stepBody(bool isLoading) {
    switch (_step) {
      case _nameStep:
        return _single(
          title: Strings.stepNameTitle,
          hint: Strings.stepNameHint,
          label: Strings.nameLabel,
          controller: _nameController,
          validator: _validateName,
          enabled: !isLoading,
          keyboardType: TextInputType.name,
          autofill: const [AutofillHints.name],
          capitalization: TextCapitalization.words,
        );
      case _phoneStep:
        return _single(
          title: Strings.stepPhoneTitle,
          hint: Strings.stepPhoneHint,
          label: Strings.phoneLabel,
          controller: _phoneController,
          validator: _validatePhone,
          enabled: !isLoading,
          keyboardType: TextInputType.phone,
          formatters: [
            AsciiDigitsFormatter(),
            LengthLimitingTextInputFormatter(10),
          ],
          autofill: const [AutofillHints.telephoneNumber],
        );
      case _codeStep:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _single(
              title: Strings.loginOtpTitle,
              hint: Strings.otpSentTo(_phoneController.text.trim()),
              label: Strings.otpLabel,
              controller: _codeController,
              validator: validateSmsCode,
              enabled: !isLoading,
              keyboardType: TextInputType.number,
              formatters: [
                const AsciiDigitsFormatter(),
                LengthLimitingTextInputFormatter(8),
              ],
              autofill: const [AutofillHints.oneTimeCode],
            ),
            const SizedBox(height: AppSpacing.sm),
            ResendCodeButton(
              key: ValueKey(_sends),
              retryAfter: _retryAfter,
              onPressed: isLoading ? null : _sendCode,
            ),
          ],
        );
      default:
        return _pinFields(isLoading);
    }
  }

  Widget _heading(String title, String? hint) {
    final textTheme = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (hint != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(hint, style: textTheme.bodyLarge?.copyWith(color: muted)),
        ],
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }

  Widget _single({
    required String title,
    required String hint,
    required String label,
    required TextEditingController controller,
    required String? Function(String?) validator,
    required bool enabled,
    TextInputType? keyboardType,
    List<TextInputFormatter>? formatters,
    Iterable<String>? autofill,
    TextCapitalization capitalization = TextCapitalization.none,
    String? helper,
  }) {
    return Form(
      key: _formKeys[_step],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(title, hint),
          LabeledField(
            label: label,
            child: TextFormField(
              controller: controller,
              enabled: enabled,
              autofocus: true,
              keyboardType: keyboardType,
              inputFormatters: formatters,
              autofillHints: autofill,
              textCapitalization: capitalization,
              textInputAction: TextInputAction.next,
              validator: validator,
              onChanged: (_) {
                if (_formError != null) setState(() => _formError = null);
              },
              onFieldSubmitted: (_) => _next(),
              decoration: InputDecoration(helperText: helper),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pinFields(bool isLoading) {
    return Form(
      key: _formKeys[_pinStep],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(Strings.stepPinTitle, Strings.pinHelper),
          LabeledField(
            label: Strings.pinLabel,
            child: TextFormField(
              controller: _pinController,
              enabled: !isLoading,
              autofocus: true,
              obscureText: !_showPin,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                AsciiDigitsFormatter(),
                LengthLimitingTextInputFormatter(4),
              ],
              validator: validateNewPin,
              onChanged: (_) {
                if (_formError != null) setState(() => _formError = null);
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _showPin = !_showPin),
                  tooltip: _showPin ? Strings.hidePin : Strings.showPin,
                  icon: Icon(
                    _showPin ? Icons.visibility_off : Icons.visibility,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          LabeledField(
            label: Strings.confirmPinLabel,
            child: TextFormField(
              controller: _confirmPinController,
              enabled: !isLoading,
              obscureText: !_showPin,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                AsciiDigitsFormatter(),
                LengthLimitingTextInputFormatter(4),
              ],
              validator: _validateConfirmPin,
              onFieldSubmitted: (_) => _next(),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.lock_outline_rounded),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return BlocListener<AuthBloc, AuthState>(
      listener: (context, state) {
        if (state is AuthFailure) {
          _showFailure(state.errorMessage);
        } else if (state is Authenticated) {
          // This screen is a pushed route; the base route already swapped to
          // the post-registration flow underneath, so pop back to it rather
          // than leaving the form stuck on top.
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      },
      child: BlocBuilder<AuthBloc, AuthState>(
        builder: (context, state) {
          final isLoading = state is AuthLoading || _sending;
          final last = _step == _total - 1;
          return PopScope(
            canPop: _step == 0,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _back();
            },
            child: Scaffold(
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                scrolledUnderElevation: 0,
                title: const Text(Strings.registrationTitle),
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: Strings.back,
                  onPressed: isLoading ? null : _back,
                ),
              ),
              body: SafeArea(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.lg,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.storeName != null) ...[
                            Text(
                              Strings.registrationFor(widget.storeName!),
                              style: textTheme.bodyLarge?.copyWith(
                                color: muted,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                          ],
                          Text(
                            Strings.stepOf(_step + 1, _total),
                            style: textTheme.bodyMedium?.copyWith(color: muted),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: (_step + 1) / _total,
                              minHeight: 8,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          _stepBody(isLoading),
                          if (_formError != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.md,
                              ),
                              child: Text(
                                _formError!,
                                key: const Key('registration-error'),
                                style: textTheme.bodyLarge?.copyWith(
                                  color: AppColors.danger,
                                ),
                              ),
                            ),
                          const SizedBox(height: AppSpacing.lg),
                          PrimaryButton(
                            text: last
                                ? Strings.registerButton
                                : Strings.stepsNext,
                            loading: isLoading,
                            onPressed: _next,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
