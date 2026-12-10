import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/config/app_config.dart';
import '../../../data/network/api_client.dart';
import '../../../data/repositories/transfer_repository.dart';
import '../../../data/workers/history_worker.dart';
import '../../../domain/models/account.dart';
import '../../../domain/models/activity_item.dart';

abstract class HistoryEvent extends Equatable {
  const HistoryEvent();
  @override
  List<Object?> get props => [];
}

class HistorySessionChanged extends HistoryEvent {
  const HistorySessionChanged({required this.userId, required this.generation});
  final String? userId;
  final int generation;
  @override
  List<Object?> get props => [userId, generation];
}

class HistoryRefreshRequested extends HistoryEvent {
  const HistoryRefreshRequested();
}

class HistoryLoadMoreRequested extends HistoryEvent {
  const HistoryLoadMoreRequested();
}

class HistoryWorkerNormalizeRequested extends HistoryEvent {
  const HistoryWorkerNormalizeRequested({
    this.simulateFirstCrash = false,
    this.simulateAlwaysCrash = false,
  });
  final bool simulateFirstCrash;
  final bool simulateAlwaysCrash;
  @override
  List<Object?> get props => [simulateFirstCrash, simulateAlwaysCrash];
}

class HistoryWorkerCancelRequested extends HistoryEvent {
  const HistoryWorkerCancelRequested();
}

class HistoryConnectivityChanged extends HistoryEvent {
  const HistoryConnectivityChanged(this.isOnline);
  final bool isOnline;
  @override
  List<Object?> get props => [isOnline];
}

class HistoryItemReconciled extends HistoryEvent {
  const HistoryItemReconciled({
    required this.accountId,
    required this.item,
  });
  final String accountId;
  final ActivityItem item;
  @override
  List<Object?> get props => [accountId, item];
}

enum WorkerUiStatus { idle, running, completed, cancelled, failed }

class HistoryState extends Equatable {
  const HistoryState({
    this.accountId,
    this.generation = 0,
    this.account,
    this.items = const [],
    this.nextCursor,
    this.snapshot,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.isOffline = false,
    this.isStale = false,
    this.errorMessage,
    this.workerStatus = WorkerUiStatus.idle,
    this.workerMessage,
  });

  final String? accountId;
  final int generation;
  final AccountInfo? account;
  final List<ActivityItem> items;
  final String? nextCursor;
  final int? snapshot;
  final bool isLoading;
  final bool isLoadingMore;
  final bool isOffline;
  final bool isStale;
  final String? errorMessage;
  final WorkerUiStatus workerStatus;
  final String? workerMessage;

  HistoryState copyWith({
    String? accountId,
    bool clearAccountId = false,
    int? generation,
    AccountInfo? account,
    bool clearAccount = false,
    List<ActivityItem>? items,
    String? nextCursor,
    bool clearNextCursor = false,
    int? snapshot,
    bool clearSnapshot = false,
    bool? isLoading,
    bool? isLoadingMore,
    bool? isOffline,
    bool? isStale,
    String? errorMessage,
    bool clearError = false,
    WorkerUiStatus? workerStatus,
    String? workerMessage,
    bool clearWorkerMessage = false,
  }) {
    return HistoryState(
      accountId: clearAccountId ? null : (accountId ?? this.accountId),
      generation: generation ?? this.generation,
      account: clearAccount ? null : (account ?? this.account),
      items: items ?? this.items,
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isOffline: isOffline ?? this.isOffline,
      isStale: isStale ?? this.isStale,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      workerStatus: workerStatus ?? this.workerStatus,
      workerMessage:
          clearWorkerMessage ? null : (workerMessage ?? this.workerMessage),
    );
  }

  @override
  List<Object?> get props => [
    accountId,
    generation,
    account,
    items,
    nextCursor,
    snapshot,
    isLoading,
    isLoadingMore,
    isOffline,
    isStale,
    errorMessage,
    workerStatus,
    workerMessage,
  ];
}

class HistoryBloc extends Bloc<HistoryEvent, HistoryState> {
  HistoryBloc({
    required this.repository,
    required this.workerManager,
    this.config = const AppConfig(apiBaseUrl: 'http://10.0.2.2:8080'),
  }) : super(const HistoryState()) {
    on<HistorySessionChanged>(_onSessionChanged, transformer: restartable());
    on<HistoryRefreshRequested>(_onRefresh, transformer: restartable());
    on<HistoryLoadMoreRequested>(_onLoadMore, transformer: droppable());
    on<HistoryWorkerNormalizeRequested>(
      _onWorkerNormalize,
      transformer: restartable(),
    );
    on<HistoryWorkerCancelRequested>(_onWorkerCancel, transformer: droppable());
    on<HistoryConnectivityChanged>(_onConnectivityChanged);
    on<HistoryItemReconciled>(_onItemReconciled);
  }

  final TransferRepository repository;
  final HistoryWorkerManager workerManager;
  final AppConfig config;

  bool _isCurrent(String accountId, int generation) =>
      state.accountId == accountId && state.generation == generation;

  /// Pure version-monotonic merge bounded to [config.maxMemoryHistory].
  static List<ActivityItem> mergeItems({
    required List<ActivityItem> existing,
    required List<ActivityItem> incoming,
    required int maxMemoryRows,
  }) {
    final byId = <String, ActivityItem>{
      for (final item in existing) item.id: item,
    };
    for (final item in incoming) {
      final prev = byId[item.id];
      if (prev == null || item.version > prev.version) {
        byId[item.id] = item;
      }
    }
    final merged = byId.values.toList(growable: false)
      ..sort(ActivityItem.compareCanonical);
    if (merged.length <= maxMemoryRows) return merged;
    return merged.sublist(0, maxMemoryRows);
  }

  Future<void> _onSessionChanged(
    HistorySessionChanged event,
    Emitter<HistoryState> emit,
  ) async {
    await workerManager.cancelActive();

    if (event.userId == null) {
      emit(HistoryState(generation: event.generation));
      return;
    }

    final userId = event.userId!;
    final gen = event.generation;

    final cachedAccount = await repository.loadCachedAccount(userId);
    final cachedItems = await repository.loadCachedHistory(userId);
    if (emit.isDone) return;

    emit(
      HistoryState(
        accountId: userId,
        generation: gen,
        account: cachedAccount,
        items: cachedItems,
        isLoading: true,
        isStale: cachedAccount != null || cachedItems.isNotEmpty,
      ),
    );

    await _fetchFresh(userId, gen, emit);
  }

  Future<void> _onRefresh(
    HistoryRefreshRequested event,
    Emitter<HistoryState> emit,
  ) async {
    final userId = state.accountId;
    final gen = state.generation;
    if (userId == null) return;

    emit(state.copyWith(isLoading: true, clearError: true));
    await _fetchFresh(userId, gen, emit);
  }

  Future<void> _fetchFresh(
    String userId,
    int gen,
    Emitter<HistoryState> emit,
  ) async {
    try {
      final account = await repository.fetchAccount(userId);
      final page = await repository.fetchHistoryPage(userId, limit: 50);
      if (emit.isDone || !_isCurrent(userId, gen)) return;

      final merged = mergeItems(
        existing: state.items,
        incoming: page.items,
        maxMemoryRows: config.maxMemoryHistory,
      );

      emit(
        state.copyWith(
          account: account,
          items: merged,
          nextCursor: page.nextCursor,
          clearNextCursor: page.nextCursor == null,
          snapshot: page.snapshot,
          isLoading: false,
          isOffline: false,
          isStale: false,
          clearError: true,
        ),
      );
    } on SessionExpiredException {
      if (emit.isDone || !_isCurrent(userId, gen)) return;
      emit(state.copyWith(isLoading: false));
    } on TransientApiException catch (e) {
      if (emit.isDone || !_isCurrent(userId, gen)) return;
      emit(
        state.copyWith(
          isLoading: false,
          isOffline: true,
          isStale: state.items.isNotEmpty || state.account != null,
          errorMessage: e.message,
        ),
      );
    } catch (e) {
      if (emit.isDone || !_isCurrent(userId, gen)) return;
      emit(state.copyWith(isLoading: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onLoadMore(
    HistoryLoadMoreRequested event,
    Emitter<HistoryState> emit,
  ) async {
    final userId = state.accountId;
    final gen = state.generation;
    final cursor = state.nextCursor;
    if (userId == null ||
        cursor == null ||
        state.isLoadingMore ||
        state.items.length >= config.maxMemoryHistory) {
      return;
    }

    emit(state.copyWith(isLoadingMore: true, clearError: true));
    try {
      final page = await repository.fetchHistoryPage(
        userId,
        cursor: cursor,
        limit: 50,
      );
      if (emit.isDone || !_isCurrent(userId, gen)) return;

      // Guard against stale snapshot responses from an older refresh.
      if (state.snapshot != null && page.snapshot < state.snapshot!) {
        emit(state.copyWith(isLoadingMore: false));
        return;
      }

      final merged = mergeItems(
        existing: state.items,
        incoming: page.items,
        maxMemoryRows: config.maxMemoryHistory,
      );

      emit(
        state.copyWith(
          items: merged,
          nextCursor: page.nextCursor,
          clearNextCursor: page.nextCursor == null,
          snapshot: page.snapshot,
          isLoadingMore: false,
          isOffline: false,
        ),
      );
    } on TransientApiException catch (e) {
      if (emit.isDone || !_isCurrent(userId, gen)) return;
      emit(
        state.copyWith(
          isLoadingMore: false,
          isOffline: true,
          errorMessage: e.message,
        ),
      );
    } catch (e) {
      if (emit.isDone || !_isCurrent(userId, gen)) return;
      emit(state.copyWith(isLoadingMore: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onWorkerNormalize(
    HistoryWorkerNormalizeRequested event,
    Emitter<HistoryState> emit,
  ) async {
    final userId = state.accountId;
    final gen = state.generation;
    if (userId == null) return;

    emit(
      state.copyWith(
        workerStatus: WorkerUiStatus.running,
        workerMessage: 'Normalizing 10,000-row fixture in background isolate...',
      ),
    );

    try {
      final result = await workerManager.normalize10kHistory(
        accountId: userId,
        sessionGeneration: gen,
        isCurrentSession: _isCurrent,
        maxReturnRows: config.maxMemoryHistory,
        simulateFirstCrash: event.simulateFirstCrash,
        simulateAlwaysCrash: event.simulateAlwaysCrash,
      );

      if (emit.isDone || !_isCurrent(userId, gen)) return;
      await repository.mergeWorkerNormalizedItems(userId, result.items);
      if (emit.isDone || !_isCurrent(userId, gen)) return;

      final merged = mergeItems(
        existing: state.items,
        incoming: result.items,
        maxMemoryRows: config.maxMemoryHistory,
      );

      emit(
        state.copyWith(
          items: merged,
          workerStatus: WorkerUiStatus.completed,
          workerMessage:
              'Normalized ${result.rawCount} rows -> ${result.dedupedCount} unique '
              '(displaying ${merged.length}).',
        ),
      );
    } on WorkerCancelledException {
      if (emit.isDone || !_isCurrent(userId, gen)) return;
      emit(
        state.copyWith(
          workerStatus: WorkerUiStatus.cancelled,
          workerMessage: 'Worker cancelled cleanly.',
        ),
      );
    } on WorkerFailedException catch (e) {
      if (emit.isDone || !_isCurrent(userId, gen)) return;
      emit(
        state.copyWith(
          workerStatus: WorkerUiStatus.failed,
          workerMessage: 'Worker failed after retry: ${e.message}',
        ),
      );
    }
  }

  Future<void> _onWorkerCancel(
    HistoryWorkerCancelRequested event,
    Emitter<HistoryState> emit,
  ) async {
    await workerManager.cancelActive();
    if (!emit.isDone && state.accountId != null) {
      emit(
        state.copyWith(
          workerStatus: WorkerUiStatus.cancelled,
          workerMessage: 'Worker cancelled by user.',
        ),
      );
    }
  }

  Future<void> _onConnectivityChanged(
    HistoryConnectivityChanged event,
    Emitter<HistoryState> emit,
  ) async {
    emit(state.copyWith(isOffline: !event.isOnline));
    if (event.isOnline && state.accountId != null) {
      unawaited(repository.flushDue());
      add(const HistoryRefreshRequested());
    }
  }

  Future<void> _onItemReconciled(
    HistoryItemReconciled event,
    Emitter<HistoryState> emit,
  ) async {
    if (state.accountId != event.accountId) return;
    final merged = mergeItems(
      existing: state.items,
      incoming: [event.item],
      maxMemoryRows: config.maxMemoryHistory,
    );
    emit(state.copyWith(items: merged));
    add(const HistoryRefreshRequested());
  }
}
