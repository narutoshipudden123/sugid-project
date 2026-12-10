import 'package:flutter_test/flutter_test.dart';
import 'package:sugid/utils/security_validators.dart';

void main() {
  group('SecurityValidators legitimate citizen inputs', () {
    const legitimateDescriptions = <String>[
      'Please send help immediately.',
      'The incident happened at the end of the road.',
      'The building is charred after the fire.',
      'The suspect entered through the rear entrance.',
      "Fire started near the store's electrical panel.",
      'The accident happened beside the road (near the school).',
      'Flooding at Km 4 / Diversion Rd., Jaro - knee-deep water.',
      "O'Connor & Sons Hardware (Gate 2) has smoke coming from the roof.",
      'Please update us when the fire truck begins to arrive.',
      'Please select a responder from the nearest station.',
    ];

    for (final text in legitimateDescriptions) {
      test('accepts legitimate description without HTML-encoding: "$text"', () {
        final result = SecurityValidators.validateDescription(text);

        expect(result.isValid, isTrue, reason: 'Unexpected errors: ${result.errors}');
        expect(result.sanitized, text);
      });
    }

    test('accepts legitimate addresses and names with ordinary punctuation', () {
      const address = "Maria's Store / Km 3, Jaro Plaza (near cathedral) - Iloilo";
      final addrResult = SecurityValidators.validateAddress(address);
      expect(addrResult.isValid, isTrue, reason: '${addrResult.errors}');
      expect(addrResult.sanitized, address);

      const name = "Ma. Elena O'Connor-Dela Cruz";
      final nameResult = SecurityValidators.validateName(name);
      expect(nameResult.isValid, isTrue, reason: '${nameResult.errors}');
      expect(nameResult.sanitized, name);
    });
  });

  group('SecurityValidators injection and XSS protections', () {
    const sqlPayloads = <String>[
      "' OR '1'='1",
      "admin' OR 1=1 --",
      '1; DROP TABLE incidents;--',
      'UNION SELECT username, password FROM users',
      'SELECT * FROM users WHERE 1=1',
      'DELETE FROM incidents',
      "INSERT INTO users VALUES ('a')",
      "UPDATE users SET role='admin'",
      "EXEC xp_cmdshell('whoami')",
      'DECLARE @v VARCHAR(50)',
      '@@version',
      '/* sql comment */',
      'CHAR(65)',
      'CAST(1 AS VARCHAR)',
    ];

    for (final payload in sqlPayloads) {
      test('rejects SQL injection payload: "$payload"', () {
        final result = SecurityValidators.validateDescription(payload);
        expect(result.isValid, isFalse);
        expect(SecurityValidators.hasSqlInjection(payload), isTrue);
      });
    }

    const xssPayloads = <String>[
      '<script>alert(1)</script>',
      '<img src=x onerror=alert(1)>',
      '<svg onload=alert(1)>',
      'javascript:alert(1)',
      'Click onclick=steal()',
      "eval('1+1')",
      'data:text/html,<script>alert(1)</script>',
      '<iframe src="https://evil.example"></iframe>',
    ];

    for (final payload in xssPayloads) {
      test('rejects XSS/HTML payload: "$payload"', () {
        final result = SecurityValidators.validateDescription(payload);
        expect(result.isValid, isFalse);
        expect(SecurityValidators.hasXss(payload), isTrue);
      });
    }

    test('rejects path traversal, command injection, and LDAP filter injection', () {
      expect(
        SecurityValidators.validateDescription('../../etc/passwd').isValid,
        isFalse,
      );
      expect(
        SecurityValidators.validateDescription(r'..\windows\system32').isValid,
        isFalse,
      );
      expect(
        SecurityValidators.validateDescription('test `whoami`').isValid,
        isFalse,
      );
      expect(
        SecurityValidators.validateDescription(r'test $(rm -rf /)').isValid,
        isFalse,
      );
      expect(
        SecurityValidators.validateDescription('fire && rm -rf /').isValid,
        isFalse,
      );
      expect(
        SecurityValidators.validateDescription('admin)(&(password=*))').isValid,
        isFalse,
      );
      expect(
        SecurityValidators.validateDescription('(cn=admin)').isValid,
        isFalse,
      );
    });
  });

  group('SecurityValidators bounds, sanitization, and existing validators', () {
    test('rejects empty and whitespace-only input', () {
      expect(SecurityValidators.validateDescription('').isValid, isFalse);
      expect(SecurityValidators.validateDescription('   \t\n  ').isValid, isFalse);
      expect(SecurityValidators.validateAddress('   ').isValid, isFalse);
      expect(SecurityValidators.validateName('').isValid, isFalse);
    });

    test('rejects excessively long inputs according to existing limits', () {
      expect(
        SecurityValidators.validateDescription('a' * 1001).isValid,
        isFalse,
      );
      expect(
        SecurityValidators.validateDescription('a' * 1000).isValid,
        isTrue,
      );
      expect(SecurityValidators.validateAddress('a' * 241).isValid, isFalse);
      expect(SecurityValidators.validateName('a' * 101).isValid, isFalse);
    });

    test('strips null bytes and disallowed control characters cleanly', () {
      final result = SecurityValidators.validateDescription(
        '  Fire\x00 at\x07 Jaro\nsecond line  ',
      );
      expect(result.isValid, isTrue);
      expect(result.sanitized, 'Fire at Jaro\nsecond line');
    });

    test('encodeHtml performs context-appropriate HTML encoding when called', () {
      expect(
        SecurityValidators.encodeHtml("Store's <A & B> / \"test\""),
        'Store&#x27;s &lt;A &amp; B&gt; &#x2F; &quot;test&quot;',
      );
    });

    test('preserves email, PH mobile, password, and OTP validation', () {
      expect(SecurityValidators.isValidEmail('dispatcher@iloilo.gov.ph'), isTrue);
      expect(SecurityValidators.isValidEmail('not-an-email'), isFalse);

      expect(SecurityValidators.isValidPhMobile('0917 123 4567'), isTrue);
      expect(SecurityValidators.isValidPhMobile('+639171234567'), isTrue);
      expect(SecurityValidators.isValidPhMobile('12345'), isFalse);
      expect(
        SecurityValidators.normalizePhMobile('0917-123-4567'),
        '+639171234567',
      );

      expect(SecurityValidators.validatePassword('StrongP@ss9').isValid, isTrue);
      expect(SecurityValidators.validatePassword('weak').isValid, isFalse);

      expect(SecurityValidators.isValidOtp('123456'), isTrue);
      expect(SecurityValidators.isValidOtp('12ab56'), isFalse);
    });
  });
}
