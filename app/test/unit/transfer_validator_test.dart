import 'package:andx_transfer/core/config/app_config.dart';
import 'package:andx_transfer/domain/validators/transfer_validator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TransferValidator.validateAmount', () {
    test('parses valid integer and up to 6 decimal places into BigInt units', () {
      expect(TransferValidator.validateAmount('1').value, BigInt.from(1000000));
      expect(
        TransferValidator.validateAmount('1.5').value,
        BigInt.from(1500000),
      );
      expect(
        TransferValidator.validateAmount('0.000001').value,
        BigInt.one,
      );
      expect(
        TransferValidator.validateAmount(' 42.123456 ').value,
        BigInt.from(42123456),
      );
    });

    test('preserves exact precision above 2^53 without floating point', () {
      // 2^53 = 9007199254740992
      const hugeInput = '9007199254740993.123456';
      final result = TransferValidator.validateAmount(hugeInput);
      expect(result.isValid, isTrue);
      expect(
        result.value,
        BigInt.parse('9007199254740993123456'),
      );
      expect(
        TransferValidator.formatUnits(result.value!),
        '9007199254740993.123456',
      );
    });

    test('rejects zero, negative, exponent notation, extra decimals, malformed', () {
      for (final invalid in [
        '',
        '   ',
        '0',
        '0.0',
        '0.000000',
        '-1',
        '-0.000001',
        '1e6',
        '1E-2',
        '1.1234567',
        '12.34.56',
        'abc',
        '1,000',
        '.5',
        '1.',
      ]) {
        final res = TransferValidator.validateAmount(invalid);
        expect(res.isValid, isFalse, reason: 'Expected "$invalid" to fail');
      }
    });

    test('rejects amounts exceeding 78 integer digits', () {
      final tooBig = '9' * 79;
      final res = TransferValidator.validateAmount(tooBig);
      expect(res.isValid, isFalse);
    });
  });

  group('TransferValidator.validateEvmAddress', () {
    test('accepts valid 20-byte hex address and normalizes to lowercase', () {
      const mixed = '0xAbCdEf1234567890aBcDeF1234567890AbCdEf12';
      final res = TransferValidator.validateEvmAddress(mixed);
      expect(res.isValid, isTrue);
      expect(res.value, mixed.toLowerCase());
    });

    test('rejects zero address and malformed addresses', () {
      for (final bad in [
        '0x0000000000000000000000000000000000000000',
        '0x1234',
        '1111111111111111111111111111111111111111',
        '0xGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGG',
        '',
      ]) {
        final res = TransferValidator.validateEvmAddress(bad);
        expect(res.isValid, isFalse, reason: 'Expected "$bad" to be rejected');
      }
    });
  });

  group('TransferValidator.validateChainId', () {
    test('accepts 31337 and rejects all other chain IDs', () {
      expect(TransferValidator.validateChainId(31337).isValid, isTrue);
      expect(TransferValidator.validateChainId(1).isValid, isFalse);
      expect(TransferValidator.validateChainId(0).isValid, isFalse);
      expect(TransferValidator.validateChainId(-31337).isValid, isFalse);
    });
  });

  group('AppConfig.validateEndpointSecurity', () {
    test('allows HTTPS in production and local HTTP only in debug/lab', () {
      expect(
        () => const AppConfig(
          apiBaseUrl: 'https://api.example.com',
          allowInsecureLocalHttp: false,
        ).validateEndpointSecurity(),
        returnsNormally,
      );
      expect(
        () => const AppConfig(
          apiBaseUrl: 'http://127.0.0.1:8080',
          allowInsecureLocalHttp: false,
        ).validateEndpointSecurity(),
        throwsStateError,
      );
      expect(
        () => const AppConfig(
          apiBaseUrl: 'http://10.0.2.2:8080',
          allowInsecureLocalHttp: true,
        ).validateEndpointSecurity(),
        returnsNormally,
      );
      expect(
        () => const AppConfig(
          apiBaseUrl: 'http://evil.example.com:8080',
          allowInsecureLocalHttp: true,
        ).validateEndpointSecurity(),
        throwsStateError,
      );
    });
  });
}
