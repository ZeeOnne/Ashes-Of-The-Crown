import 'dart:math';

/// Thrown when text cannot be parsed as a private invitation code.
class InvitationCodeFormatException implements Exception {
  const InvitationCodeFormatException(this.message);

  final String message;

  @override
  String toString() => 'InvitationCodeFormatException: $message';
}

/// A private invitation code used to locate a hosted game through the
/// rendezvous service without revealing the host's address.
///
/// Codes are 16 characters drawn from a 32-symbol alphabet that omits
/// look-alike characters (`I`, `L`, `O`, `U`). That is 80 bits of entropy,
/// generated with [Random.secure] by default and displayed in groups of four
/// (`XXXX-XXXX-XXXX-XXXX`). Parsing is case-insensitive, ignores spaces and
/// hyphens, and folds the common look-alike characters `O -> 0`, `I -> 1`,
/// and `L -> 1` so codes are easy to read aloud.
///
/// The code is only a rendezvous lookup key. It is never an authentication
/// secret on its own: the rendezvous service rate-limits lookups, and the host
/// still approves every join request before any game connection is accepted.
class InvitationCode {
  const InvitationCode._(this.normalized);

  /// Number of symbols in a normalized invitation code.
  static const int length = 16;

  /// Number of symbols between displayed hyphens.
  static const int groupSize = 4;

  /// Symbols used for generation. Deliberately excludes I, L, O and U.
  static const String alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// Entropy of one generated code, in bits.
  static const int entropyBits = 80;

  /// Default lifetime of a private invitation.
  static const Duration defaultTtl = Duration(minutes: 15);

  /// Longest lifetime a host may request for a private invitation.
  static const Duration maxTtl = Duration(hours: 1);

  /// Shortest allowed lifetime (kept small so tests can exercise expiry).
  static const Duration minTtl = Duration(seconds: 1);

  /// Normalized upper-case form without separators.
  final String normalized;

  /// Human-friendly display form grouped with hyphens.
  String get formatted {
    final groups = <String>[];
    for (var i = 0; i < normalized.length; i += groupSize) {
      final end = (i + groupSize).clamp(0, normalized.length);
      groups.add(normalized.substring(i, end));
    }
    return groups.join('-');
  }

  /// Generates a new random invitation code.
  ///
  /// Uses [Random.secure] unless a test injects a deterministic generator.
  /// Because the alphabet has exactly 32 symbols (a power of two), each call
  /// to [Random.nextInt] draws five unbiased random bits and the 16 symbols
  /// carry the full 80 bits of entropy.
  factory InvitationCode.generate({Random? random}) {
    final source = random ?? Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(alphabet[source.nextInt(alphabet.length)]);
    }
    return InvitationCode._(buffer.toString());
  }

  /// Parses [input] into an invitation code, or returns `null` when invalid.
  static InvitationCode? tryParse(String input) {
    final normalized = normalize(input);
    if (normalized == null) return null;
    return InvitationCode._(normalized);
  }

  /// Parses [input] or throws [InvitationCodeFormatException].
  static InvitationCode parse(String input) {
    final parsed = tryParse(input);
    if (parsed == null) {
      throw const InvitationCodeFormatException(
        'Enter a 16-character invitation code such as ABCD-EFGH-JKMN-PQRS.',
      );
    }
    return parsed;
  }

  /// Normalizes user input (case, separators, look-alike letters) or returns
  /// `null` when it cannot be a valid code.
  static String? normalize(String input) {
    if (input.length > 64) return null;
    final buffer = StringBuffer();
    for (final rune in input.toUpperCase().runes) {
      final char = String.fromCharCode(rune);
      if (char == '-' || char == ' ' || char == '\t' || char == '\n') {
        continue;
      }
      final folded = switch (char) {
        'O' => '0',
        'I' || 'L' => '1',
        _ => char,
      };
      if (folded.length != 1 || !alphabet.contains(folded)) return null;
      buffer.write(folded);
      if (buffer.length > length) return null;
    }
    if (buffer.length != length) return null;
    return buffer.toString();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InvitationCode && other.normalized == normalized;

  @override
  int get hashCode => normalized.hashCode;

  @override
  String toString() => formatted;
}
