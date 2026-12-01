import '../../domain/models/user_model.dart' show UserRole;
export '../../domain/models/user_model.dart' show UserRole;

/// Presentation-layer view of a logged-in user, decoupled from the domain
/// `UserModel` so screens under features/queue/ don't need to know about
/// the auth layer. Adapted from `AuthBloc`'s `Authenticated` state in
/// main.dart.
class CurrentUser {
  const CurrentUser({
    required this.id,
    required this.phone,
    required this.role,
    required this.name,
  });

  /// Supabase profiles UUID.
  final String id;
  final String phone;
  final UserRole role;
  final String name;
}
