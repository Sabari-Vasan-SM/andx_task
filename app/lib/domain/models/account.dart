import 'package:equatable/equatable.dart';

/// Account balance and chain metadata.
class AccountInfo extends Equatable {
  const AccountInfo({
    required this.userId,
    required this.balanceUnits,
    required this.asset,
    required this.decimals,
    required this.chainId,
  });

  final String userId;
  final String balanceUnits;
  final String asset;
  final int decimals;
  final int chainId;

  BigInt get balanceBigInt => BigInt.parse(balanceUnits);

  factory AccountInfo.fromJson(Map<String, dynamic> json) {
    return AccountInfo(
      userId: json['userId'] as String,
      balanceUnits: json['balanceUnits'] as String,
      asset: json['asset'] as String,
      decimals: (json['decimals'] as num).toInt(),
      chainId: (json['chainId'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'balanceUnits': balanceUnits,
    'asset': asset,
    'decimals': decimals,
    'chainId': chainId,
  };

  @override
  List<Object?> get props => [userId, balanceUnits, asset, decimals, chainId];
}
