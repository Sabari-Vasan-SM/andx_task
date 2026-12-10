import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/config/app_config.dart';
import 'data/network/api_client.dart';
import 'data/repositories/transfer_repository.dart';
import 'data/scheduler/retry_scheduler.dart';
import 'data/storage/local_database.dart';
import 'data/storage/secure_token_store.dart';
import 'data/workers/history_worker.dart';
import 'domain/models/activity_item.dart';
import 'domain/models/transfer_intent.dart';
import 'presentation/blocs/auth/auth_bloc.dart';
import 'presentation/blocs/history/history_bloc.dart';
import 'presentation/blocs/transfer/transfer_bloc.dart';
import 'presentation/screens/account_history_screen.dart';
import 'presentation/screens/session_screen.dart';
import 'presentation/screens/splash_screen.dart';
import 'presentation/theme/andx_theme.dart';

class AndxApp extends StatefulWidget {
  const AndxApp({
    super.key,
    required this.repository,
    required this.workerManager,
    required this.config,
    this.connectivityStream,
    this.onRegisterCallbacks,
    this.showSplashOnStart = true,
  });

  final TransferRepository repository;
  final HistoryWorkerManager workerManager;
  final AppConfig config;
  final Stream<List<ConnectivityResult>>? connectivityStream;
  final void Function({
    required void Function(String userId) onSessionExpired,
    required void Function(TransferIntent intent) onIntentUpdated,
    required void Function(String accountId, ActivityItem item) onTransferSucceeded,
  })? onRegisterCallbacks;
  final bool showSplashOnStart;

  @override
  State<AndxApp> createState() => _AndxAppState();
}

class _AndxAppState extends State<AndxApp> with WidgetsBindingObserver {
  late final AuthBloc _authBloc;
  late final HistoryBloc _historyBloc;
  late final TransferBloc _transferBloc;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  late bool _showSplash;

  @override
  void initState() {
    super.initState();
    _showSplash = widget.showSplashOnStart;
    WidgetsBinding.instance.addObserver(this);

    _authBloc = AuthBloc(
      repository: widget.repository,
      workerManager: widget.workerManager,
    );
    _historyBloc = HistoryBloc(
      repository: widget.repository,
      workerManager: widget.workerManager,
      config: widget.config,
    );
    _transferBloc = TransferBloc(repository: widget.repository);

    widget.onRegisterCallbacks?.call(
      onSessionExpired: (userId) => _authBloc.add(AuthSessionExpired(userId)),
      onIntentUpdated: (intent) => _transferBloc.add(TransferIntentUpdated(intent)),
      onTransferSucceeded: (accountId, item) => _historyBloc.add(
        HistoryItemReconciled(accountId: accountId, item: item),
      ),
    );

    if (widget.connectivityStream != null) {
      _connectivitySub = widget.connectivityStream!.listen((results) {
        final isOnline = results.any((r) => r != ConnectivityResult.none);
        _historyBloc.add(HistoryConnectivityChanged(isOnline));
      });
    }

    _authBloc.add(const AuthRestoreRequested());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final userId = _authBloc.currentUserId;
      if (userId != null) {
        unawaited(widget.repository.flushDue());
        _historyBloc.add(const HistoryRefreshRequested());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySub?.cancel();
    _authBloc.close();
    _historyBloc.close();
    _transferBloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: _authBloc),
        BlocProvider<HistoryBloc>.value(value: _historyBloc),
        BlocProvider<TransferBloc>.value(value: _transferBloc),
      ],
      child: BlocListener<AuthBloc, AuthState>(
        listenWhen: (prev, curr) =>
            curr is AuthAuthenticated || curr is AuthUnauthenticated,
        listener: (context, state) {
          if (state is AuthAuthenticated) {
            _historyBloc.add(
              HistorySessionChanged(
                userId: state.userId,
                generation: state.generation,
              ),
            );
            _transferBloc.add(
              TransferSessionChanged(
                userId: state.userId,
                generation: state.generation,
              ),
            );
          } else if (state is AuthUnauthenticated) {
            _historyBloc.add(
              HistorySessionChanged(
                userId: null,
                generation: _authBloc.currentGeneration,
              ),
            );
            _transferBloc.add(
              TransferSessionChanged(
                userId: null,
                generation: _authBloc.currentGeneration,
              ),
            );
          }
        },
        child: MaterialApp(
          title: 'ANDX Transfer',
          theme: AndxTheme.light(),
          home: BlocBuilder<AuthBloc, AuthState>(
            buildWhen: (prev, curr) =>
                (prev is AuthAuthenticated) != (curr is AuthAuthenticated) ||
                prev.runtimeType != curr.runtimeType,
            builder: (context, state) {
              if (state is AuthAuthenticated) {
                return const AccountHistoryScreen();
              }
              if (_showSplash &&
                  (state is AuthInitial ||
                      (state is AuthUnauthenticated &&
                          state.message == null))) {
                return SplashScreen(
                  onOpenSession: () {
                    setState(() => _showSplash = false);
                  },
                );
              }
              return const SessionScreen();
            },
          ),
        ),
      ),
    );
  }
}

/// Helper to wire production dependencies for [main.dart].
Future<AndxApp> buildProductionApp({AppConfig? config}) async {
  final resolvedConfig = config ?? AppConfig.fromEnvironment();
  resolvedConfig.validateEndpointSecurity();

  final tokenStore = FlutterSecureTokenStore();
  final database = await LocalDatabase.open(
    maxPersistedHistory: resolvedConfig.maxPersistedHistory,
  );

  void Function(String userId)? onSessionExpired;
  void Function(TransferIntent intent)? onIntentUpdated;
  void Function(String accountId, ActivityItem item)? onTransferSucceeded;

  final apiClient = AndxApiClient(
    config: resolvedConfig,
    tokenStore: tokenStore,
    onSessionExpired: (userId) => onSessionExpired?.call(userId),
  );

  final scheduler = RetryScheduler(
    database: database,
    apiClient: apiClient,
    config: resolvedConfig,
    onIntentUpdated: (intent) => onIntentUpdated?.call(intent),
    onTransferSucceeded: (accountId, item) =>
        onTransferSucceeded?.call(accountId, item),
  );

  final repository = TransferRepository(
    apiClient: apiClient,
    database: database,
    tokenStore: tokenStore,
    scheduler: scheduler,
    config: resolvedConfig,
  );

  final workerManager = HistoryWorkerManager();

  void setCallbacks({
    required void Function(String userId) expired,
    required void Function(TransferIntent intent) intent,
    required void Function(String accountId, ActivityItem item) tx,
  }) {
    onSessionExpired = expired;
    onIntentUpdated = intent;
    onTransferSucceeded = tx;
  }

  return AndxApp(
    repository: repository,
    workerManager: workerManager,
    config: resolvedConfig,
    connectivityStream: Connectivity().onConnectivityChanged,
    onRegisterCallbacks: ({
      required void Function(String userId) onSessionExpired,
      required void Function(TransferIntent intent) onIntentUpdated,
      required void Function(String accountId, ActivityItem item)
          onTransferSucceeded,
    }) {
      // Captured in outer closures via local setters:
      setCallbacks(
        expired: onSessionExpired,
        intent: onIntentUpdated,
        tx: onTransferSucceeded,
      );
    },
  );
}
