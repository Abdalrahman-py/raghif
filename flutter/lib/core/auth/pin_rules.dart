import '../i18n/strings.dart';

final _repeatedDigits = RegExp(r'^(\d)\1{3}$');
const _sequentialPins = {
  '0123',
  '1234',
  '2345',
  '3456',
  '4567',
  '5678',
  '6789',
  '3210',
  '4321',
  '5432',
  '6543',
  '7654',
  '8765',
  '9876',
};

/// What is wrong with a PIN someone is choosing, or null. Same rule the server
/// enforces: repeated or sequential PINs are guessed first.
String? validateNewPin(String? value) {
  final text = (value ?? '').trim();
  if (text.isEmpty) return Strings.pinRequired;
  if (text.length != 4) return Strings.pinLengthError;
  if (_repeatedDigits.hasMatch(text) || _sequentialPins.contains(text)) {
    return Strings.pinTooWeak;
  }
  return null;
}
