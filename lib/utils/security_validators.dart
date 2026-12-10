library;

class SecurityValidators {
  SecurityValidators._();

  static final RegExp _emailRegex = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$",
  );

  static final RegExp _phMobileRegex = RegExp(r'^(63|0)9\d{9}$');

  static final RegExp _sqlInjectionRegex = RegExp(
    r'(\bUNION\s+(?:ALL\s+)?SELECT\b)'
    r'|(\bSELECT\s+(?:\*|\d+|[\w`"\[\].]+(?:\s*,\s*[\w`"\[\].]+)*)\s+FROM\b)'
    r'|(\bINSERT\s+INTO\b)'
    r'|(\bUPDATE\s+[\w`"\[\].]+\s+SET\b)'
    r'|(\bDELETE\s+FROM\b)'
    r'|(\b(?:DROP|ALTER|CREATE|TRUNCATE)\s+(?:TABLE|DATABASE|SCHEMA|INDEX|VIEW|USER|PROCEDURE|FUNCTION)\b)'
    r'|(\b(?:EXEC|EXECUTE)\s+(?:sp_|xp_|\w+\s*\())'
    r'|(\bDECLARE\s+@\w+)'
    r'|(\b(?:CHAR|NCHAR|VARCHAR|NVARCHAR|CONVERT)\s*\()'
    r'|(\bCAST\s*\(.+\bAS\b)'
    r'|((?:^|[\s\x27"])(?:OR|AND)\s+(?:\x27[^\x27]*\x27\s*=\s*\x27[^\x27]*\x27?|"[^"]*"\s*=\s*"[^"]*"?|\d+\s*=\s*\d+|TRUE\b))'
    r'|(\x27\s*(?:OR|AND)\s+\d+\s*=\s*\d+)'
    r'|(;\s*(?:SELECT|INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|EXEC|EXECUTE|UNION)\b)'
    r'|(/\*|\*/|@@\w+|(?:\x27|"|;)\s*--(?:\s|$))',
    caseSensitive: false,
  );

  static final RegExp _xssRegex = RegExp(
    r'(<script\b|</script>|javascript:|vbscript:|data\s*:\s*text/html|\bon[a-z]+\s*=|<iframe\b|<object\b|<embed\b|<form\b|<input\b|<img\b|<svg\b|<style\b|<link\b|\balert\s*\(|\beval\s*\(|\bexpression\s*\(|document\.cookie|window\.location)',
    caseSensitive: false,
  );

  static final RegExp _pathTraversalRegex = RegExp(r'\.\./|\.\.\\');

  static final RegExp _commandInjectionRegex = RegExp(
    r'(`|\$\(|\$\{|&&|\|\||;\s*(?:sh|bash|cmd|powershell|pwsh|curl|wget|nc|rm|cat|chmod|chown|python|node|perl|php)\b|\|\s*(?:sh|bash|cmd|powershell|pwsh|curl|wget|nc|rm|cat)\b)',
    caseSensitive: false,
  );

  static final RegExp _ldapInjectionRegex = RegExp(
    r'(\)\s*\(|\(\*\)|\([|&!]\(|\([a-zA-Z0-9_-]+\s*=\s*[^)]*\))',
  );

  static bool isValidEmail(String email) {
    final trimmed = email.trim();
    return _emailRegex.hasMatch(trimmed) && trimmed.length <= 254;
  }

  static bool isValidPhMobile(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    return _phMobileRegex.hasMatch(digits);
  }

  static String? normalizePhMobile(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('0') && digits.length == 11) {
      return '+63${digits.substring(1)}';
    }
    if (digits.startsWith('63') && digits.length == 12) {
      return '+$digits';
    }
    if (digits.startsWith('9') && digits.length == 10) {
      return '+63$digits';
    }
    return null;
  }

  static bool hasSqlInjection(String input) {
    return _sqlInjectionRegex.hasMatch(input);
  }

  static bool hasXss(String input) {
    return _xssRegex.hasMatch(input);
  }

  static bool hasPathTraversal(String input) {
    return _pathTraversalRegex.hasMatch(input);
  }

  static bool hasCommandInjection(String input) {
    return _commandInjectionRegex.hasMatch(input);
  }

  static bool hasLdapInjection(String input) {
    return _ldapInjectionRegex.hasMatch(input);
  }

  static String encodeHtml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#x27;')
        .replaceAll('/', '&#x2F;');
  }

  static SecurityValidationResult validateInput({
    required String input,
    required String fieldName,
    int maxLength = 1000,
    bool allowHtml = false,
    bool allowEmpty = false,
  }) {
    final sanitized = _sanitizePlainText(input);
    final errors = <String>[];

    if (!allowEmpty && sanitized.isEmpty) {
      errors.add('$fieldName cannot be empty');
    }

    if (sanitized.length > maxLength) {
      errors.add('$fieldName exceeds maximum length of $maxLength characters');
    }

    if (hasSqlInjection(sanitized)) {
      errors.add('$fieldName contains potentially dangerous SQL patterns');
    }

    if (!allowHtml && hasXss(sanitized)) {
      errors.add('$fieldName contains potentially dangerous script patterns');
    }

    if (hasPathTraversal(sanitized)) {
      errors.add('$fieldName contains path traversal patterns');
    }

    if (hasCommandInjection(sanitized)) {
      errors.add('$fieldName contains command injection patterns');
    }

    if (hasLdapInjection(sanitized)) {
      errors.add('$fieldName contains LDAP injection patterns');
    }

    return SecurityValidationResult(
      isValid: errors.isEmpty,
      errors: errors,
      sanitized: sanitized,
    );
  }

  static String _sanitizePlainText(String input) {
    String sanitized = input;

    sanitized = sanitized.replaceAll('\x00', '');

    sanitized = sanitized.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'),
      '',
    );

    return sanitized.trim();
  }

  static PasswordValidationResult validatePassword(String password) {
    final errors = <String>[];

    if (password.length < 8) {
      errors.add('Password must be at least 8 characters');
    }
    if (password.length > 128) {
      errors.add('Password must not exceed 128 characters');
    }
    if (!RegExp(r'[A-Z]').hasMatch(password)) {
      errors.add('Password must contain at least one uppercase letter');
    }
    if (!RegExp(r'[a-z]').hasMatch(password)) {
      errors.add('Password must contain at least one lowercase letter');
    }
    if (!RegExp(r'\d').hasMatch(password)) {
      errors.add('Password must contain at least one number');
    }
    if (!RegExp(r'[!@#$%^&*(),.?":{}|<>]').hasMatch(password)) {
      errors.add('Password must contain at least one special character');
    }

    if (RegExp(r'(.)\1{2,}').hasMatch(password)) {
      errors.add('Password should not contain repeating characters');
    }
    if (RegExp(
      r'(012345|123456|234567|345678|456789|567890|abcdef|qwerty)',
      caseSensitive: false,
    ).hasMatch(password)) {
      errors.add('Password should not contain common sequences');
    }

    return PasswordValidationResult(
      isValid: errors.isEmpty,
      errors: errors,
      strength: _calculateStrength(password),
    );
  }

  static PasswordStrength _calculateStrength(String password) {
    int score = 0;
    if (password.length >= 8) score++;
    if (password.length >= 12) score++;
    if (RegExp(r'[A-Z]').hasMatch(password)) score++;
    if (RegExp(r'[a-z]').hasMatch(password)) score++;
    if (RegExp(r'\d').hasMatch(password)) score++;
    if (RegExp(r'[!@#$%^&*(),.?":{}|<>]').hasMatch(password)) score++;
    if (!RegExp(r'(.)\1{2,}').hasMatch(password)) score++;

    if (score <= 2) return PasswordStrength.weak;
    if (score <= 4) return PasswordStrength.fair;
    if (score <= 6) return PasswordStrength.good;
    return PasswordStrength.strong;
  }

  static SecurityValidationResult validateName(String name) {
    return validateInput(input: name, fieldName: 'Name', maxLength: 100);
  }

  static SecurityValidationResult validateAddress(String address) {
    return validateInput(input: address, fieldName: 'Address', maxLength: 240);
  }

  static SecurityValidationResult validateDescription(String description) {
    return validateInput(
      input: description,
      fieldName: 'Description',
      maxLength: 1000,
    );
  }

  static bool isValidOtp(String otp) {
    return RegExp(r'^\d{6}$').hasMatch(otp);
  }
}

class SecurityValidationResult {
  final bool isValid;
  final List<String> errors;
  final String sanitized;

  const SecurityValidationResult({
    required this.isValid,
    required this.errors,
    required this.sanitized,
  });

  String get firstError => errors.isNotEmpty ? errors.first : '';
}

class PasswordValidationResult {
  final bool isValid;
  final List<String> errors;
  final PasswordStrength strength;

  const PasswordValidationResult({
    required this.isValid,
    required this.errors,
    required this.strength,
  });

  String get firstError => errors.isNotEmpty ? errors.first : '';
}

enum PasswordStrength { weak, fair, good, strong }
