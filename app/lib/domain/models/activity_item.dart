import 'package:equatable/equatable.dart';

/// Immutable historical or reconciled transfer activity item.
class ActivityItem extends Equatable {
  const ActivityItem({
    required this.id,
    required this.sequence,
    required this.version,
    required this.status,
    required this.amountUnits,
    required this.recipient,
    required this.chainId,
    required this.asset,
    this.idempotencyKey,
  });

  final String id;
  final int sequence;
  final int version;
  final String status;
  final String amountUnits;
  final String recipient;
  final int chainId;
  final String asset;
  final String? idempotencyKey;

  /// Canonical order: descending sequence, then ascending id for ties.
  static int compareCanonical(ActivityItem a, ActivityItem b) {
    final seqCmp = b.sequence.compareTo(a.sequence);
    if (seqCmp != 0) return seqCmp;
    return a.id.compareTo(b.id);
  }

  factory ActivityItem.fromJson(Map<String, dynamic> json) {
    return ActivityItem(
      id: json['id'] as String,
      sequence: (json['sequence'] as num).toInt(),
      version: (json['version'] as num).toInt(),
      status: json['status'] as String,
      amountUnits: json['amountUnits'] as String,
      recipient: (json['recipient'] as String).toLowerCase(),
      chainId: (json['chainId'] as num).toInt(),
      asset: json['asset'] as String,
      idempotencyKey: json['idempotencyKey'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'sequence': sequence,
    'version': version,
    'status': status,
    'amountUnits': amountUnits,
    'recipient': recipient,
    'chainId': chainId,
    'asset': asset,
    'idempotencyKey': idempotencyKey,
  };

  @override
  List<Object?> get props => [
    id,
    sequence,
    version,
    status,
    amountUnits,
    recipient,
    chainId,
    asset,
    idempotencyKey,
  ];
}

/// Paginated history response from /v1/history.
class HistoryPage extends Equatable {
  const HistoryPage({
    required this.userId,
    required this.items,
    required this.nextCursor,
    required this.snapshot,
  });

  final String userId;
  final List<ActivityItem> items;
  final String? nextCursor;
  final int snapshot;

  factory HistoryPage.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>? ?? const []);
    return HistoryPage(
      userId: json['userId'] as String,
      items: rawItems
          .map((e) => ActivityItem.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      nextCursor: json['nextCursor'] as String?,
      snapshot: (json['snapshot'] as num).toInt(),
    );
  }

  @override
  List<Object?> get props => [userId, items, nextCursor, snapshot];
}
