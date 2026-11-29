
part of '../main.dart';

class TermsService {
  TermsService._();

  static final instance = TermsService._();

  static const String currentVersion = '1.0';
  static const String privacyVersion = '1.0';

  String _acceptanceKey(String email) {
    return 'legal_acceptance_${email.trim().toLowerCase()}';
  }

  Future<Map<String, dynamic>?> _readAcceptance(
    String email,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_acceptanceKey(email));

    if (saved == null) return null;

    try {
      final decoded = jsonDecode(saved);

      if (decoded is Map<String, dynamic>) {
        return decoded;
      }

      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasAccepted(String email) async {
    final data = await _readAcceptance(email);

    if (data == null) return false;

    return data['terms_version'] == currentVersion &&
        data['privacy_version'] == privacyVersion &&
        data['terms_accepted_at'] is String &&
        data['privacy_acknowledged_at'] is String;
  }

  Future<void> accept(String email) async {
    final prefs = await SharedPreferences.getInstance();

    final acceptedAt =
        DateTime.now().toUtc().toIso8601String();

    final data = {
      'terms_version': currentVersion,
      'privacy_version': privacyVersion,
      'terms_accepted_at': acceptedAt,
      'privacy_acknowledged_at': acceptedAt,
    };

    final saved = await prefs.setString(
      _acceptanceKey(email),
      jsonEncode(data),
    );

    if (!saved) {
      throw StateError(
        'Não foi possível registrar o aceite dos documentos.',
      );
    }
  }

  Future<String?> acceptedAt(String email) async {
    final data = await _readAcceptance(email);

    return data?['terms_accepted_at'] as String?;
  }

  Future<String?> privacyAcceptedAt(String email) async {
    final data = await _readAcceptance(email);

    return data?['privacy_acknowledged_at'] as String?;
  }

  Future<void> clearAcceptance(String email) async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.remove(_acceptanceKey(email));
  }
}
