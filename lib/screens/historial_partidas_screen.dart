import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_swipe_action_cell/flutter_swipe_action_cell.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:sliding_up_panel2/sliding_up_panel2.dart';

import '../l10n/app_localizations.dart';
import '../models/models.dart';
import '../providers/partida_provider.dart';
import '../providers/premium_provider.dart';
import '../providers/slide_up_provider.dart';
import '../services/historial_partidas_service.dart';
import '../shared_preferences/preferences.dart';
import '../themes/app_themes.dart';
import '../utils/alert_dialog.dart';
import '../widgets/custom_icon_buttom.dart';
import '../widgets/layout.dart';

class HistorialPartidasScreen extends StatefulWidget {
  const HistorialPartidasScreen({super.key});

  @override
  State<HistorialPartidasScreen> createState() =>
      _HistorialPartidasScreenState();
}

class _HistorialPartidasScreenState extends State<HistorialPartidasScreen>
    with WidgetsBindingObserver {
  Future<List<PartidaFinalizada>>? _history;
  int? _limit;
  final PanelController _panelController = PanelController();
  bool _busy = false;
  late final Timer _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshTimer = Timer.periodic(const Duration(hours: 1), (_) {
      if (mounted && !_busy && Preferences.historyRetentionDays > 0) _retry();
    });
  }

  @override
  void dispose() {
    _refreshTimer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _retry();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final premium = context.watch<PremiumProvider>();
    if (premium.isLoading) return;
    final limit = premium.getHistoryLimit();
    if (_limit != limit) {
      _limit = limit;
      _history = _loadHistory(limit);
    }
  }

  Future<List<PartidaFinalizada>> _loadHistory(int limit) async {
    await HistorialPartidasService.purgeExpired();
    // Fetch one extra result to determine whether older games are available.
    return PartidaFinalizada.getHistorial(limit: limit < 0 ? null : limit + 1);
  }

  void _retry() {
    final limit = _limit;
    if (limit != null) setState(() => _history = _loadHistory(limit));
  }

  void _showActionError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.historyActionError)),
    );
  }

  void _openSettings() {
    if (_busy) return;
    context.read<SlideUpProvider>().openSlideUp(
      controller: _panelController,
      bodyContent: _HistoryRetentionPanel(
        initialDays: Preferences.historyRetentionDays,
        onSave: _saveRetention,
        onCancel: _closeSettings,
      ),
    );
  }

  void _closeSettings() {
    context.read<SlideUpProvider>().closeSlideUp(controller: _panelController);
  }

  Future<void> _saveRetention(int days) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await Preferences.setHistoryRetentionDays(days)) {
        _showActionError();
        return;
      }
      await HistorialPartidasService.purgeExpired();
      if (mounted) {
        _retry();
        _closeSettings();
      }
    } catch (_) {
      _showActionError();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteGame(PartidaFinalizada game) async {
    if (_busy || game.id == null) return;
    final l10n = AppLocalizations.of(context)!;
    CustomAlertDialog.show(
      context,
      title: l10n.confirm,
      menssage:
          '${l10n.deleteHistoryTitle}: ${game.nombre ?? l10n.noName}.\n${l10n.deleteHistoryDescription}',
      dialogType: DialogType.error,
      buttonsList: [
        CustomActionsButtons.cancelButton({
          'label': l10n.cancel,
          'onTap': () => Navigator.of(context, rootNavigator: true).pop(),
        }),
        CustomActionsButtons.aceptarButton({
          'label': l10n.accept,
          'onTap': () {
            Navigator.of(context, rootNavigator: true).pop();
            unawaited(_deleteConfirmed(game.id!));
          },
        }),
      ],
    );
  }

  Future<void> _deleteConfirmed(int id) async {
    if (!mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await HistorialPartidasService.delete(id);
      if (mounted) _retry();
    } catch (_) {
      _showActionError();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startGame(PartidaFinalizada game) async {
    if (_busy) return;
    final games = context.read<PartidaProvider>();
    final premium = context.read<PremiumProvider>();
    final l10n = AppLocalizations.of(context)!;
    if (!premium.canCreateGame(games.partidas.length)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.freeVersionLimitGames(PremiumProvider.freeMaxGames),
          ),
          action: SnackBarAction(
            label: l10n.getPro,
            onPressed: () => Navigator.of(context).pushNamed('premium'),
          ),
        ),
      );
      return;
    }
    final partida = game.toPartidaForRematch();
    if (partida.cantJugadores < 2) {
      _showActionError();
      return;
    }
    if (!premium.isPremium &&
        partida.cantJugadores > PremiumProvider.freeMaxPlayers) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.freeVersionLimitPlayers(PremiumProvider.freeMaxPlayers),
          ),
          action: SnackBarAction(
            label: l10n.getPro,
            onPressed: () => Navigator.of(context).pushNamed('premium'),
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final response = await games.newPartida(partida, context);
      if (!mounted) return;
      if (response.hasError == true || response.data is! Partida) {
        _showActionError();
        return;
      }
      games.changePartidaEnTurno(response.data as Partida);
      await Navigator.of(context).pushNamed('partida');
      if (mounted) _retry();
    } catch (_) {
      _showActionError();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final premiumLoading = context.watch<PremiumProvider>().isLoading;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return Scaffold(
      body: Layout(
        panelController: _panelController,
        appBarTitle: l10n.gameHistory,
        appBarLeading: CustomIconButtom(
          iconSize: landscape ? 19 : 20,
          iconColor: Colors.white,
          icon: Icons.arrow_back_ios_new,
          onTap: () => Navigator.of(context).pop(),
        ),
        appBarTrailing: IconButton(
          tooltip: l10n.historySettings,
          onPressed: _busy ? null : _openSettings,
          icon: const Icon(Icons.settings_outlined, color: Colors.white),
        ),
        bodyContent: SafeArea(
          top: false,
          child: premiumLoading || _history == null
              ? const Center(child: CircularProgressIndicator())
              : FutureBuilder<List<PartidaFinalizada>>(
                  future: _history,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return _HistoryMessage(
                        icon: Icons.error_outline_rounded,
                        title: l10n.historyLoadError,
                        action: TextButton(
                          onPressed: _retry,
                          child: Text(l10n.historyRetry),
                        ),
                      );
                    }
                    final all = snapshot.data ?? [];
                    if (all.isEmpty) {
                      return _HistoryMessage(
                        icon: Icons.history_rounded,
                        title: l10n.noFinishedGames,
                        description: l10n.noFinishedGamesDescription,
                      );
                    }
                    final limit = _limit!;
                    final hasOlder = limit >= 0 && all.length > limit;
                    final games = hasOlder ? all.take(limit).toList() : all;
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
                          itemCount: games.length + 1 + (hasOlder ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return Padding(
                                padding: const EdgeInsets.only(
                                  left: 4,
                                  bottom: 14,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            l10n.finishedGames,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppThemes.colorPrimero
                                                .withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.layers_rounded,
                                                size: 14,
                                                color: AppThemes.colorPrimero,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                '${games.length}',
                                                style: TextStyle(
                                                  color: AppThemes.colorPrimero,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      l10n.historySwipeHint,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              );
                            }
                            if (index > games.length) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Column(
                                  children: [
                                    Text(
                                      l10n.historyLimitDescription,
                                      textAlign: TextAlign.center,
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(context)
                                              .pushNamed('premium'),
                                      child: Text(l10n.getPro),
                                    ),
                                  ],
                                ),
                              );
                            }
                            return _FinishedGameCard(
                              key: ValueKey(games[index - 1].id),
                              game: games[index - 1],
                              index: index - 1,
                              onStart: _busy
                                  ? null
                                  : () => _startGame(games[index - 1]),
                              onDelete: _busy
                                  ? null
                                  : () => _deleteGame(games[index - 1]),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _HistoryMessage extends StatelessWidget {
  const _HistoryMessage({
    required this.icon,
    required this.title,
    this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppThemes.colorPrimero.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 38, color: AppThemes.colorPrimero),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (description != null) ...[
              const SizedBox(height: 8),
              Text(description!, textAlign: TextAlign.center),
            ],
            ?action,
          ],
        ),
      ),
    );
  }
}

class _HistoryRetentionPanel extends StatefulWidget {
  const _HistoryRetentionPanel({
    required this.initialDays,
    required this.onSave,
    required this.onCancel,
  });

  final int initialDays;
  final Future<void> Function(int) onSave;
  final VoidCallback onCancel;

  @override
  State<_HistoryRetentionPanel> createState() => _HistoryRetentionPanelState();
}

class _HistoryRetentionPanelState extends State<_HistoryRetentionPanel> {
  late int _days = widget.initialDays;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final accent = AppThemes.colorPrimero;
    return SingleChildScrollView(
      controller: SlideUpScrollController.of(context),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.settings_outlined, color: accent, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.historySettings,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontFamily: 'Poppins',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l10n.historyRetentionDescription,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              for (final days in [0, 7, 30, 90, 365])
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: _days == days
                        ? accent.withValues(alpha: 0.12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Icon(
                        _days == days
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: _days == days ? accent : null,
                      ),
                      title: Text(
                        days == 0
                            ? l10n.historyKeepForever
                            : l10n.historyRetentionDays(days),
                      ),
                      selected: _days == days,
                      onTap: () => setState(() => _days = days),
                    ),
                  ),
                ),
              if (_days > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8),
                  child: Text(
                    l10n.historyRetentionWarning,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: widget.onCancel,
                      child: Text(l10n.cancel),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => unawaited(widget.onSave(_days)),
                      child: Text(l10n.save),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FinishedGameCard extends StatefulWidget {
  const _FinishedGameCard({
    required this.game,
    required this.index,
    required this.onStart,
    required this.onDelete,
    super.key,
  });

  final PartidaFinalizada game;
  final int index;
  final Future<void> Function()? onStart;
  final Future<void> Function()? onDelete;

  @override
  State<_FinishedGameCard> createState() => _FinishedGameCardState();
}

class _FinishedGameCardState extends State<_FinishedGameCard> {
  bool _expanded = false;
  final SwipeActionController _swipeController = SwipeActionController();

  @override
  void dispose() {
    _swipeController.dispose();
    super.dispose();
  }

  int _score(Map<String, dynamic> player) {
    final value = player['puntuacion'];
    return value is num
        ? value.toInt()
        : int.tryParse(value?.toString() ?? '') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final accent = AppThemes.colorPrimero;
    final foreground = theme.colorScheme.onSurface;
    final muted = foreground.withValues(alpha: 0.65);
    final players = List<Map<String, dynamic>>.from(game.jugadoresFinales ?? [])
      ..sort((a, b) => _score(b).compareTo(_score(a)));
    final storedWinner = game.ganador?.trim();
    final isTie =
        storedWinner?.toLowerCase() == 'empate' ||
        ((storedWinner == null || storedWinner.isEmpty) &&
            players.length > 1 &&
            _score(players[0]) == _score(players[1]));
    final winner = isTie
        ? l10n.tie
        : (storedWinner != null && storedWinner.isNotEmpty
              ? storedWinner
              : (players.isNotEmpty
                    ? players.first['nombre']?.toString()
                    : null));
    final date = game.finalizadaAt?.toLocal();
    final locale = Localizations.localeOf(context).toLanguageTag();
    final dateText = date == null
        ? null
        : DateFormat.yMMMd(locale).add_jm().format(date);
    final radius = BorderRadius.circular(22);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppThemes.themeColor_2,
          borderRadius: radius,
          border: Border.all(color: accent.withValues(alpha: 0.18)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: SwipeActionCell(
            key: ValueKey(game.id),
            controller: _swipeController,
            index: widget.index,
            backgroundColor: Colors.transparent,
            isDraggable: widget.onStart != null || widget.onDelete != null,
            trailingActions: [
              SwipeAction(
                title: l10n.startFromHistory,
                icon: const Icon(Icons.replay_rounded, color: Colors.white),
                style: const TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12,
                  color: Colors.white,
                ),
                color: AppThemes.colorSegundo,
                onTap: (handler) async {
                  await handler(false);
                  await widget.onStart?.call();
                },
              ),
              SwipeAction(
                title: l10n.delete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.white,
                ),
                style: const TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12,
                  color: Colors.white,
                ),
                color: Colors.red.shade400,
                onTap: (handler) async {
                  await handler(false);
                  await widget.onDelete?.call();
                },
              ),
            ],
            child: Material(
              color: Colors.transparent,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    button: true,
                    expanded: _expanded,
                    customSemanticsActions: {
                      if (widget.onStart != null)
                        CustomSemanticsAction(
                          label: l10n.startFromHistory,
                        ): () =>
                            unawaited(widget.onStart!()),
                      if (widget.onDelete != null)
                        CustomSemanticsAction(label: l10n.delete): () =>
                            unawaited(widget.onDelete!()),
                    },
                    child: InkWell(
                      onTap: () => setState(() => _expanded = !_expanded),
                      onLongPress:
                          widget.onStart == null && widget.onDelete == null
                          ? null
                          : () => _swipeController.openCellAt(
                              index: widget.index,
                              trailing: true,
                            ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (game.nombre?.trim().isNotEmpty ??
                                                false)
                                            ? game.nombre!
                                            : l10n.noName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleLarge
                                            ?.copyWith(
                                              color:
                                                  theme.brightness ==
                                                      Brightness.dark
                                                  ? accent
                                                  : AppThemes.colorCuarto,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 19,
                                            ),
                                      ),
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 4,
                                        children: [
                                          if (dateText != null)
                                            _CardMeta(
                                              icon:
                                                  Icons.calendar_today_rounded,
                                              text: dateText,
                                              color: muted,
                                            ),
                                          _CardMeta(
                                            icon: Icons.people_alt_rounded,
                                            text:
                                                '${l10n.players}: ${players.length}',
                                            color: muted,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: AnimatedRotation(
                                    turns: _expanded ? 0.5 : 0,
                                    duration: const Duration(milliseconds: 200),
                                    child: Icon(
                                      Icons.expand_more_rounded,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (winner != null && winner.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(13),
                                  color: accent.withValues(alpha: 0.09),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.15),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      isTie
                                          ? Icons.handshake_rounded
                                          : Icons.emoji_events_rounded,
                                      color: isTie
                                          ? accent
                                          : const Color(0xFFD49218),
                                      size: 22,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        isTie
                                            ? winner
                                            : '${l10n.gameWinner}: $winner',
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: foreground,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeInOut,
                    alignment: Alignment.topCenter,
                    child: _expanded
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: Column(
                              children: [
                                Divider(
                                  color: accent.withValues(alpha: 0.2),
                                  height: 16,
                                ),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      l10n.players,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    Text(
                                      game.tipo == 'Rondas'
                                          ? l10n.rounds
                                          : l10n.scoreLabel,
                                      textAlign: TextAlign.right,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                for (var i = 0; i < players.length; i++)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 5,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 30,
                                          height: 30,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: accent.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              9,
                                            ),
                                          ),
                                          child: Text(
                                            '${players.indexWhere((p) => _score(p) == _score(players[i])) + 1}',
                                            style: TextStyle(
                                              color: accent,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            players[i]['nombre']?.toString() ??
                                                l10n.noName,
                                          ),
                                        ),
                                        Text(
                                          '${_score(players[i])}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CardMeta extends StatelessWidget {
  const _CardMeta({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
        ),
      ],
    );
  }
}
