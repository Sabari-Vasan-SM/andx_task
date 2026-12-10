import 'package:equatable/equatable.dart';

/// Explicit durable intent state machine:
/// draft -> queued -> submitting -> succeeded | rejected | unknown
/// unknown -> submitting (reconcile/retry) -> succeeded | rejected | unknown
enum IntentStatus {
  draft,
  queued,
  submitting,
  succeeded,
  rejected,
  unknown;

  bool get isTerminal => this == succeeded || this == rejected;

  bool get needsReconciliation =>
      this == queued || this == submitting || this == unknown;

  static IntentStatus fromString(String value) {
    return IntentStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => IntentStatus.unknown,
    );
  }
}

/// Durable account-scoped transfer intent.
class TransferIntent extends Equatable {
  const TransferIntent({
    required this.idempotencyKey,
    required this.accountId,
    required this.recipient,
    required this.chainId,
    required this.amountUnits,
    required this.status,
    required this.attemptCount,
    required this.nextRetryAtMs,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.lastErrorCode,
    this.lastErrorMessage,
    this.serverTransferId,
  });

  final String idempotencyKey;
  final String accountId;
  final String recipient;
  final int chainId;
  final String amountUnits;
  final IntentStatus status;
  final int attemptCount;
  final int nextRetryAtMs;
  final int createdAtMs;
  final int updatedAtMs;
  final String? lastErrorCode;
  final String? lastErrorMessage;
  final String? serverTransferId;

  TransferIntent copyWith({
    IntentStatus? status,
    int? attemptCount,
    int? nextRetryAtMs,
    int? updatedAtMs,
    String? lastErrorCode,
    bool clearErrorCode = false,
    String? lastErrorMessage,
    bool clearErrorMessage = false,
    String? serverTransferId,
  }) {
    return TransferIntent(
      idempotencyKey: idempotencyKey,
      accountId: accountId,
      recipient: recipient,
      chainId: chainId,
      amountUnits: amountUnits,
      status: status ?? this.status,
      attemptCount: attemptCount ?? this.attemptCount,
      nextRetryAtMs: nextRetryAtMs ?? this.nextRetryAtMs,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      lastErrorCode:
          clearErrorCode ? null : (lastErrorCode ?? this.lastErrorCode),
      lastErrorMessage: clearErrorMessage
          ? null
          : (lastErrorMessage ?? this.lastErrorMessage),
      serverTransferId: serverTransferId ?? this.serverTransferId,
    );
  }

  /// Canonical POST /v1/transfers request body (exact 3 fields, lowercase recipient).
  Map<String, dynamic> toTransferPayload() => {
    'recipient': recipient.toLowerCase(),
    'chainId': chainId,
    'amountUnits': amountUnits,
  };

  @override
  List<Object?> get props => [
    idempotencyKey,
    accountId,
    recipient,
    chainId,
    amountUnits,
    status,
    attemptCount,
    nextRetryAtMs,
    createdAtMs,
    updatedAtMs,
    lastErrorCode,
    lastErrorMessage,
    serverTransferId,
  ];
}
