class OrganizerProfile {
  const OrganizerProfile({
    required this.userId,
    required this.displayName,
    this.email,
    required this.isActive,
  });

  final String userId;
  final String displayName;
  final String? email;
  final bool isActive;

  factory OrganizerProfile.fromJson(Map<String, dynamic> json) {
    return OrganizerProfile(
      userId: json['user_id'] as String,
      displayName: (json['display_name'] as String?) ?? 'Club Organizer',
      email: json['email'] as String?,
      isActive: (json['is_active'] as bool?) ?? false,
    );
  }
}
