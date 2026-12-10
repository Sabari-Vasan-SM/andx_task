/// Result wrapper for pure input validation without floating point.
class ValidationResult<T> {
  const ValidationResult._({this.value, this.error});

  const ValidationResult.ok(T value) : this._(value: value);
  const ValidationResult.err(String error) : this._(error: error);

  final T? value;
  final String? error;

  bool get isValid => error == null;
}

/// Validates monetary amounts, EVM addresses, and chain IDs without floating-point arithmetic.
class TransferValidator {
  TransferValidator._();

  static const int requiredChainId = 31337;
  static const int decimals = 6;
  static const int maxIntegerDigits = 78;
  static const String zeroAddress =
      '0x0000000000000000000000000000000000000000';

  static final RegExp _amountPattern = RegExp(r'^\d+(\.\d+)?$');
  static final RegExp _addressPattern = RegExp(r'^0x[0-9a-fA-F]{40}$');

  /// Parses a human decimal string (up to 6 fractional digits) into integer base units (BigInt).
  /// Never uses `double` or `num.parse`, preserving precision well above 2^53.
  static ValidationResult<BigInt> validateAmount(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return const ValidationResult.err('Amount is required');
    }
    if (trimmed.contains('e') || trimmed.contains('E')) {
      return const ValidationResult.err('Exponent notation is not allowed');
    }
    if (trimmed.startsWith('-')) {
      return const ValidationResult.err('Amount must be positive');
    }
    if (!_amountPattern.hasMatch(trimmed)) {
      return const ValidationResult.err('Malformed decimal amount');
    }

    final parts = trimmed.split('.');
    final wholePart = parts[0];
    final fracPart = parts.length == 2 ? parts[1] : '';

    if (fracPart.length > decimals) {
      return const ValidationResult.err(
        'Maximum $decimals decimal places allowed',
      );
    }

    final paddedFrac = fracPart.padRight(decimals, '0');
    final combined = '$wholePart$paddedFrac'.replaceFirst(RegExp(r'^0+'), '');
    if (combined.isEmpty) {
      return const ValidationResult.err('Amount must be greater than zero');
    }
    if (combined.length > maxIntegerDigits) {
      return const ValidationResult.err('Amount exceeds maximum 78 digits');
    }

    final units = BigInt.parse(combined);
    if (units <= BigInt.zero) {
      return const ValidationResult.err('Amount must be greater than zero');
    }
    return ValidationResult.ok(units);
  }

  /// Formats integer base units into a human decimal string without floating-point math.
  static String formatUnits(BigInt units, {int scale = decimals}) {
    final isNeg = units.isNegative;
    final absStr = units.abs().toString();
    final padded = absStr.padLeft(scale + 1, '0');
    final splitIdx = padded.length - scale;
    final whole = padded.substring(0, splitIdx);
    final frac = padded.substring(splitIdx).replaceFirst(RegExp(r'0+$'), '');
    final prefix = isNeg ? '-' : '';
    return frac.isEmpty ? '$prefix$whole' : '$prefix$whole.$frac';
  }

  static String formatUnitsString(String unitsStr, {int scale = decimals}) {
    final parsed = BigInt.tryParse(unitsStr);
    if (parsed == null) return unitsStr;
    return formatUnits(parsed, scale: scale);
  }

  /// Validates a nonzero 20-byte hexadecimal EVM address and normalizes to lowercase.
  static ValidationResult<String> validateEvmAddress(String rawAddress) {
    final trimmed = rawAddress.trim();
    if (!_addressPattern.hasMatch(trimmed)) {
      return const ValidationResult.err(
        'Enter a valid 20-byte hex EVM address (0x + 40 hex chars)',
      );
    }
    final normalized = trimmed.toLowerCase();
    if (normalized == zeroAddress) {
      return const ValidationResult.err('Zero address is not allowed');
    }
    return ValidationResult.ok(normalized);
  }

  /// Validates that chainId matches the lab chain (31337).
  static ValidationResult<int> validateChainId(int chainId) {
    if (chainId != requiredChainId) {
      return ValidationResult.err(
        'Unsupported chainId $chainId (expected $requiredChainId)',
      );
    }
    return ValidationResult.ok(chainId);
  }
}
