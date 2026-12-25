import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/players/data/players_repository.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';

class PlayersScreen extends ConsumerStatefulWidget {
  const PlayersScreen({super.key});

  @override
  ConsumerState<PlayersScreen> createState() => _PlayersScreenState();
}

class _PlayersScreenState extends ConsumerState<PlayersScreen> {
  String _search = '';
  bool _showArchived = false;
  PlayerGender? _genderFilter;
  String _sortBy = 'name'; // name | stars

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(playersProvider);
    final activeCount =
        (playersAsync.value ?? []).where((p) => !p.isArchived).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(activeCount > 0
            ? 'Friends & Players ($activeCount)'
            : 'Friends & Players'),
        actions: [
          IconButton(
            tooltip: 'Quick Add Multiple',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => _openBatchAddSheet(context),
          ),
          IconButton(
            tooltip: 'Add Player',
            icon: const Icon(Icons.person_add_alt_1),
            onPressed: () => _openPlayerFormSheet(context),
          ),
        ],
      ),
      floatingActionButton: _showArchived
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openPlayerFormSheet(context),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add Friend'),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search by name or nickname...',
                    prefixIcon: Icon(Icons.search, size: 20),
                    isDense: true,
                  ),
                  onChanged: (v) =>
                      setState(() => _search = v.trim().toLowerCase()),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: Text(_showArchived ? 'Archived' : 'Active'),
                        selected: _showArchived,
                        onSelected: (v) => setState(() => _showArchived = v),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _genderFilter == null,
                        onSelected: (_) => setState(() => _genderFilter = null),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Male'),
                        selected: _genderFilter == PlayerGender.male,
                        onSelected: (sel) => setState(() =>
                            _genderFilter = sel ? PlayerGender.male : null),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Female'),
                        selected: _genderFilter == PlayerGender.female,
                        onSelected: (sel) => setState(() =>
                            _genderFilter = sel ? PlayerGender.female : null),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('By Stars ★'),
                        selected: _sortBy == 'stars',
                        onSelected: (v) =>
                            setState(() => _sortBy = v ? 'stars' : 'name'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: playersAsync.when(
              loading: () =>
                  const LoadingStateView(message: 'Loading players...'),
              error: (err, _) => ErrorStateView(
                message: err.toString(),
                onRetry: () => ref.read(playersProvider.notifier).refresh(),
              ),
              data: (players) {
                final filtered = players.where((p) {
                  if (p.isArchived != _showArchived) return false;
                  if (_genderFilter != null && p.gender != _genderFilter) {
                    return false;
                  }
                  if (_search.isNotEmpty) {
                    final hay =
                        '${p.fullName} ${p.nickname ?? ''}'.toLowerCase();
                    if (!hay.contains(_search)) return false;
                  }
                  return true;
                }).toList();

                if (_sortBy == 'stars') {
                  filtered.sort((a, b) {
                    final sa = StarRatingHelper.starsForPlayer(
                      elo: a.doublesRating,
                      explicitSkillRating: a.skillRating,
                      rankedMatchesPlayed: a.doublesRankedMatches,
                    );
                    final sb = StarRatingHelper.starsForPlayer(
                      elo: b.doublesRating,
                      explicitSkillRating: b.skillRating,
                      rankedMatchesPlayed: b.doublesRankedMatches,
                    );
                    final cmp = sb.compareTo(sa);
                    if (cmp != 0) return cmp;
                    return a.displayName
                        .toLowerCase()
                        .compareTo(b.displayName.toLowerCase());
                  });
                } else {
                  filtered.sort(
                    (a, b) => a.displayName
                        .toLowerCase()
                        .compareTo(b.displayName.toLowerCase()),
                  );
                }

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.people_outline,
                    title: _showArchived
                        ? 'No archived players'
                        : 'No players yet',
                    subtitle: _showArchived
                        ? 'Archived players will appear here.'
                        : 'Add your friends here or directly from the Play queue.',
                    action: _showArchived
                        ? null
                        : FilledButton.icon(
                            onPressed: () => _openPlayerFormSheet(context),
                            icon: const Icon(Icons.person_add),
                            label: const Text('Add Friend'),
                          ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () => ref.read(playersProvider.notifier).refresh(),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final player = filtered[index];
                      return _PlayerTile(
                        player: player,
                        onTap: () => context.push('/players/${player.id}'),
                        onEdit: () =>
                            _openPlayerFormSheet(context, existing: player),
                        onToggleArchive: () => ref
                            .read(playersProvider.notifier)
                            .setArchived(player.id,
                                archived: !player.isArchived),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openPlayerFormSheet(BuildContext context,
      {Player? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _PlayerFormSheet(existing: existing),
    );
  }

  Future<void> _openBatchAddSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _BatchAddPlayersSheet(),
    );
  }
}

class _PlayerTile extends StatelessWidget {
  const _PlayerTile({
    required this.player,
    required this.onTap,
    required this.onEdit,
    required this.onToggleArchive,
  });

  final Player player;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onToggleArchive;

  @override
  Widget build(BuildContext context) {
    final genderColor = player.gender == PlayerGender.male
        ? AppColors.courtBlue
        : AppColors.courtPurple;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              PlayerAvatar(name: player.fullName, highlightColor: genderColor),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      player.displayName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        StatusBadge(
                          label: player.gender.label,
                          color: genderColor,
                        ),
                        const SizedBox(width: 6),
                        StarRatingBadge(
                          stars: StarRatingHelper.starsForPlayer(
                            elo: player.doublesRating,
                            explicitSkillRating: player.skillRating,
                            rankedMatchesPlayed: player.doublesRankedMatches,
                          ),
                          compact: true,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '${player.wins}W–${player.losses}L',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.tabular.copyWith(
                              fontSize: 12,
                              color: Theme.of(context).textTheme.bodySmall?.color,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') onEdit();
                  if (value == 'archive') onToggleArchive();
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(player.isArchived ? 'Restore' : 'Archive'),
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

class _PlayerFormSheet extends ConsumerStatefulWidget {
  const _PlayerFormSheet({this.existing});

  final Player? existing;

  @override
  ConsumerState<_PlayerFormSheet> createState() => _PlayerFormSheetState();
}

class _PlayerFormSheetState extends ConsumerState<_PlayerFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _nickCtrl;
  late final TextEditingController _duprCtrl;
  late PlayerGender _gender;
  late double _stars;
  List<Player> _duplicates = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.fullName ?? '');
    _nickCtrl = TextEditingController(text: widget.existing?.nickname ?? '');
    _duprCtrl = TextEditingController(text: widget.existing?.duprId ?? '');
    _gender = widget.existing?.gender ?? PlayerGender.male;
    _stars = widget.existing != null
        ? StarRatingHelper.starsForPlayer(
            elo: widget.existing!.doublesRating,
            explicitSkillRating: widget.existing!.skillRating,
            rankedMatchesPlayed: widget.existing!.doublesRankedMatches,
          )
        : 3.0;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nickCtrl.dispose();
    _duprCtrl.dispose();
    super.dispose();
  }

  SkillLevel _deriveSkillLevel(double stars) {
    if (stars < 2.5) return SkillLevel.beginner;
    if (stars < 3.5) return SkillLevel.intermediate;
    if (stars < 4.5) return SkillLevel.advanced;
    return SkillLevel.open;
  }

  Future<void> _checkDuplicates(String value) async {
    if (value.trim().length < 2) {
      if (_duplicates.isNotEmpty) setState(() => _duplicates = []);
      return;
    }
    try {
      final matches =
          await ref.read(playersRepositoryProvider).findPotentialDuplicates(
                value,
                excludePlayerId: widget.existing?.id,
              );
      if (mounted) setState(() => _duplicates = matches);
    } catch (_) {}
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final derivedLevel = _deriveSkillLevel(_stars);
      if (widget.existing == null) {
        await ref.read(playersProvider.notifier).addPlayer(
              fullName: _nameCtrl.text,
              nickname: _nickCtrl.text,
              gender: _gender,
              skillLevel: derivedLevel,
              skillRating: _stars,
              duprId: _duprCtrl.text,
            );
      } else {
        await ref.read(playersProvider.notifier).updatePlayer(
              playerId: widget.existing!.id,
              fullName: _nameCtrl.text,
              nickname: _nickCtrl.text,
              gender: _gender,
              skillLevel: derivedLevel,
              skillRating: _stars,
              updateSkillRating: true,
              duprId: _duprCtrl.text,
              updateDuprId: true,
            );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEdit ? 'Edit Friend' : 'Add Friend',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              if (_error != null) ...[
                Text(_error!, style: const TextStyle(color: AppColors.error)),
                const SizedBox(height: 8),
              ],
              TextFormField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Full Name *'),
                onChanged: _checkDuplicates,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Name is required'
                    : null,
              ),
              if (_duplicates.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    'Same name already exists: ${_duplicates.map((d) => d.displayName).join(', ')}.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              SegmentedButton<PlayerGender>(
                segments: const [
                  ButtonSegment(
                      value: PlayerGender.male, label: Text('Male')),
                  ButtonSegment(
                      value: PlayerGender.female, label: Text('Female')),
                ],
                selected: {_gender},
                onSelectionChanged: (s) => setState(() => _gender = s.first),
              ),
              const SizedBox(height: 14),
              StarRatingPicker(
                value: _stars,
                onChanged: (s) => setState(() => _stars = s),
              ),
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 10, bottom: 4),
                title: const Text(
                  'Optional Details (Nickname, DUPR ID)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                children: [
                  TextFormField(
                    controller: _nickCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Nickname'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _duprCtrl,
                    decoration: const InputDecoration(labelText: 'DUPR ID'),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving
                    ? 'Saving...'
                    : (isEdit ? 'Save Changes' : 'Add Friend')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BatchAddPlayersSheet extends ConsumerStatefulWidget {
  const _BatchAddPlayersSheet();

  @override
  ConsumerState<_BatchAddPlayersSheet> createState() =>
      _BatchAddPlayersSheetState();
}

class _BatchAddPlayersSheetState extends ConsumerState<_BatchAddPlayersSheet> {
  final _ctrl = TextEditingController();
  PlayerGender _defaultGender = PlayerGender.male;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final lines = _ctrl.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      setState(() => _error = 'Enter at least one name.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final entries = lines.map((line) {
        final parts = line.split(',');
        final name = parts[0].trim();
        final nick = parts.length > 1 ? parts[1].trim() : null;
        return (fullName: name, nickname: nick, gender: _defaultGender);
      }).toList();

      final count =
          await ref.read(playersProvider.notifier).addPlayersBatch(entries);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added $count friends.')),
        );
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Quick Add Multiple Friends',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'One name per line. Optionally add a comma for nickname (e.g. "Juan Dela Cruz, Juan").',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_error != null) ...[
              Text(_error!, style: const TextStyle(color: AppColors.error)),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _ctrl,
              maxLines: 6,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                hintText: 'Mark Santos\nJoy Reyes, Joy\nPeter Lim',
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<PlayerGender>(
              segments: const [
                ButtonSegment(value: PlayerGender.male, label: Text('Male')),
                ButtonSegment(
                    value: PlayerGender.female, label: Text('Female')),
              ],
              selected: {_defaultGender},
              onSelectionChanged: (s) =>
                  setState(() => _defaultGender = s.first),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _submit,
              child: Text(_saving ? 'Adding...' : 'Add All Friends'),
            ),
          ],
        ),
      ),
    );
  }
}
