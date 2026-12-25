import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/tournaments/data/tournaments_repository.dart';
import 'package:sheeshaball/features/tournaments/domain/tournament_models.dart';

class TournamentsScreen extends ConsumerStatefulWidget {
  const TournamentsScreen({super.key});

  @override
  ConsumerState<TournamentsScreen> createState() => _TournamentsScreenState();
}

class _TournamentsScreenState extends ConsumerState<TournamentsScreen> {
  Future<List<TournamentSummary>>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref.read(tournamentsRepositoryProvider).fetchTournaments();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tournaments'),
        actions: [
          IconButton(
            tooltip: 'Create Tournament',
            icon: const Icon(Icons.add),
            onPressed: () => _openCreateSheet(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateSheet(context),
        icon: const Icon(Icons.emoji_events_outlined),
        label: const Text('New Bracket'),
      ),
      body: FutureBuilder<List<TournamentSummary>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const LoadingStateView(message: 'Loading tournaments...');
          }
          if (snap.hasError) {
            return ErrorStateView(
              message: snap.error.toString(),
              onRetry: () => setState(_reload),
            );
          }

          final list = snap.data ?? [];
          if (list.isEmpty) {
            return EmptyStateView(
              icon: Icons.emoji_events_outlined,
              title: 'No tournaments yet',
              subtitle: 'Create a Single Elimination or Round Robin tournament.',
              action: FilledButton.icon(
                onPressed: () => _openCreateSheet(context),
                icon: const Icon(Icons.add),
                label: const Text('New Tournament'),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              setState(_reload);
              await _future;
            },
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final t = list[idx];
                return Card(
                  child: ListTile(
                    onTap: () => context.push('/tournaments/${t.id}'),
                    title: Text(
                      t.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${t.format.replaceAll('_', ' ').toUpperCase()} • ${t.matchFormat.toUpperCase()} • ${AppConstants.formatManilaDate(t.createdAt)}',
                    ),
                    trailing: StatusBadge(
                      label: t.status.toUpperCase(),
                      color: t.status == 'completed'
                          ? AppColors.success
                          : AppColors.primaryNavy,
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _openCreateSheet(BuildContext context) async {
    final createdId = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _CreateTournamentSheet(),
    );
    if (createdId != null && context.mounted) {
      setState(_reload);
      context.push('/tournaments/$createdId');
    }
  }
}

class _CreateTournamentSheet extends ConsumerStatefulWidget {
  const _CreateTournamentSheet();

  @override
  ConsumerState<_CreateTournamentSheet> createState() =>
      _CreateTournamentSheetState();
}

class _CreateTournamentSheetState
    extends ConsumerState<_CreateTournamentSheet> {
  final _nameCtrl = TextEditingController();
  String _format = 'single_elimination';
  String _matchFormat = 'doubles';
  String _seedingMode = 'rating';
  bool _hasThirdPlace = false;
  bool _isRanked = false;
  int _targetScore = 11;
  final List<Player> _selectedPlayers = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text =
        'Sheeshaball Bracket • ${AppConstants.formatLocalDate(DateTime.now().toUtc())}';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Tournament name is required.');
      return;
    }

    final isMixer = _format == 'rotating_round_robin';
    final teamSize = (isMixer || _matchFormat == 'singles') ? 1 : 2;
    final minPlayers = isMixer ? 4 : teamSize * 2;
    if (_selectedPlayers.length < minPlayers) {
      setState(() => _error = 'Select at least $minPlayers players.');
      return;
    }
    if (!isMixer && _selectedPlayers.length % teamSize != 0) {
      setState(() => _error = 'Doubles requires an even number of players.');
      return;
    }

    final teams = <List<Player>>[];
    for (var i = 0; i < _selectedPlayers.length; i += teamSize) {
      teams.add(_selectedPlayers.sublist(i, i + teamSize));
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final id = await ref.read(tournamentsRepositoryProvider).createTournament(
            name: _nameCtrl.text,
            format: _format,
            matchFormat: _matchFormat,
            seedingMode: _seedingMode,
            hasThirdPlace: _hasThirdPlace,
            isRanked: _isRanked,
            targetScore: _targetScore,
            winByTwo: true,
            teamPlayersList: teams,
          );
      if (mounted) Navigator.of(context).pop(id);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activePlayers = (ref.watch(playersProvider).value ?? [])
        .where((p) => !p.isArchived)
        .toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      maxChildSize: 0.96,
      minChildSize: 0.5,
      expand: false,
      builder: (context, scrollCtrl) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: ListView(
            controller: scrollCtrl,
            children: [
              Text(
                'Create Tournament',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              if (_error != null) ...[
                Text(_error!, style: const TextStyle(color: AppColors.error)),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Tournament Name'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _format,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Format'),
                      items: const [
                        DropdownMenuItem(
                          value: 'single_elimination',
                          child: Text('Single Elimination'),
                        ),
                        DropdownMenuItem(
                          value: 'double_elimination',
                          child: Text('Double Elimination'),
                        ),
                        DropdownMenuItem(
                          value: 'round_robin',
                          child: Text('Round Robin'),
                        ),
                        DropdownMenuItem(
                          value: 'rotating_round_robin',
                          child: Text('Mixer (Rotating Partners)'),
                        ),
                        DropdownMenuItem(
                          value: 'king_of_court',
                          child: Text('King of the Court'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _format = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _matchFormat,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Match Type'),
                      items: const [
                        DropdownMenuItem(value: 'doubles', child: Text('Doubles')),
                        DropdownMenuItem(value: 'singles', child: Text('Singles')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _matchFormat = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _seedingMode,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Seeding'),
                      items: const [
                        DropdownMenuItem(value: 'rating', child: Text('By Star Rating')),
                        DropdownMenuItem(value: 'random', child: Text('Random')),
                        DropdownMenuItem(value: 'manual', child: Text('Manual Order')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _seedingMode = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _targetScore,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Target Score'),
                      items: const [
                        DropdownMenuItem(value: 11, child: Text('11')),
                        DropdownMenuItem(value: 15, child: Text('15')),
                        DropdownMenuItem(value: 21, child: Text('21')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _targetScore = v);
                      },
                    ),
                  ),
                ],
              ),
              if (_format == 'single_elimination')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Include 3rd-Place Match'),
                  value: _hasThirdPlace,
                  onChanged: (v) => setState(() => _hasThirdPlace = v),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ranked (Updates Star Rating ★)'),
                value: _isRanked,
                onChanged: (v) => setState(() => _isRanked = v),
              ),
              const SizedBox(height: 10),
              Text(
                'Select Competitors (${_selectedPlayers.length} selected${_format != 'rotating_round_robin' && _matchFormat == 'doubles' ? ' — paired in order' : ''})',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: activePlayers.map((p) {
                  final idx = _selectedPlayers.indexOf(p);
                  final selected = idx != -1;
                  return FilterChip(
                    label: Text(selected ? '${idx + 1}. ${p.shortName}' : p.shortName),
                    selected: selected,
                    onSelected: (v) {
                      setState(() {
                        if (v) {
                          _selectedPlayers.add(p);
                        } else {
                          _selectedPlayers.remove(p);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? 'Generating...' : 'Generate Tournament'),
              ),
            ],
          ),
        );
      },
    );
  }
}
