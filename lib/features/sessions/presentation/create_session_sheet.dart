import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';

class CreateSessionSheet extends ConsumerStatefulWidget {
  const CreateSessionSheet({super.key});

  @override
  ConsumerState<CreateSessionSheet> createState() => _CreateSessionSheetState();
}

class _CreateSessionSheetState extends ConsumerState<CreateSessionSheet> {
  final _nameCtrl = TextEditingController();
  final _quickFriendCtrl = TextEditingController();
  final _customTargetCtrl = TextEditingController(text: '11');
  final _scoreCapCtrl = TextEditingController();
  final _courtCountCtrl = TextEditingController(text: '2');
  String _format = 'doubles';
  SessionCategory _category = SessionCategory.open;
  MatchmakingMode _mode = MatchmakingMode.rotatingDoubles;
  PlayerGender _quickGender = PlayerGender.male;
  int _targetPreset = 11;
  bool _isCustomTarget = false;
  bool _winByTwo = true;
  int _bestOf = 1;
  final Set<String> _selectedPlayerIds = {};
  bool _addingFriend = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text =
        'Open Play • ${AppConstants.formatLocalDate(DateTime.now().toUtc())}';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _quickFriendCtrl.dispose();
    _customTargetCtrl.dispose();
    _scoreCapCtrl.dispose();
    _courtCountCtrl.dispose();
    super.dispose();
  }

  Future<void> _quickAddFriend() async {
    final name = _quickFriendCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _addingFriend = true;
      _error = null;
    });
    try {
      final created = await ref.read(playersProvider.notifier).addPlayer(
            fullName: name,
            gender: _quickGender,
          );
      setState(() {
        _selectedPlayerIds.add(created.id);
        _quickFriendCtrl.clear();
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _addingFriend = false);
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Session name is required.');
      return;
    }
    final courts = int.tryParse(_courtCountCtrl.text.trim()) ?? 0;
    if (courts < 1) {
      setState(() => _error = 'At least 1 court is required.');
      return;
    }
    final target = _isCustomTarget
        ? (int.tryParse(_customTargetCtrl.text.trim()) ?? 11)
        : _targetPreset;
    if (target < 1) {
      setState(() => _error = 'Target score must be positive.');
      return;
    }
    final cap = _scoreCapCtrl.text.trim().isEmpty
        ? null
        : int.tryParse(_scoreCapCtrl.text.trim());
    if (cap != null && cap < target) {
      setState(() => _error = 'Score cap must be >= target score.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await ref.read(activeSessionProvider.notifier).createSession(
            name: name,
            format: _format,
            category: _category,
            isRanked: false,
            matchmakingMode: _mode,
            partnerMode: 'rotating',
            targetScore: target,
            winByTwo: _winByTwo,
            scoreCap: cap,
            bestOf: _bestOf,
            restPeriodMinutes: 0,
            courtCount: courts,
            playerIds: _selectedPlayerIds.toList(),
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(playersProvider);
    final activePlayers =
        (playersAsync.value ?? []).where((p) => !p.isArchived).toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      maxChildSize: 0.96,
      minChildSize: 0.5,
      expand: false,
      builder: (context, scrollCtrl) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: ListView(
            controller: scrollCtrl,
            children: [
              Text(
                'Start New Queue Session',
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
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Session Name'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _format,
                      decoration: const InputDecoration(labelText: 'Format'),
                      items: const [
                        DropdownMenuItem(
                            value: 'doubles', child: Text('Doubles')),
                        DropdownMenuItem(
                            value: 'singles', child: Text('Singles')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _format = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<SessionCategory>(
                      initialValue: _category,
                      decoration: const InputDecoration(labelText: 'Division'),
                      items: SessionCategory.values
                          .map((c) =>
                              DropdownMenuItem(value: c, child: Text(c.label)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _category = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _courtCountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Courts'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<MatchmakingMode>(
                      initialValue: _mode,
                      decoration:
                          const InputDecoration(labelText: 'Rotation Mode'),
                      items: MatchmakingMode.values
                          .map((m) =>
                              DropdownMenuItem(value: m, child: Text(m.label)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _mode = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _isCustomTarget ? -1 : _targetPreset,
                      decoration:
                          const InputDecoration(labelText: 'Target Score'),
                      items: const [
                        DropdownMenuItem(value: 11, child: Text('11')),
                        DropdownMenuItem(value: 15, child: Text('15')),
                        DropdownMenuItem(value: 21, child: Text('21')),
                        DropdownMenuItem(value: -1, child: Text('Custom')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          if (v == -1) {
                            _isCustomTarget = true;
                          } else {
                            _isCustomTarget = false;
                            _targetPreset = v;
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _bestOf,
                      decoration:
                          const InputDecoration(labelText: 'Match Length'),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('Best of 1')),
                        DropdownMenuItem(value: 3, child: Text('Best of 3')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _bestOf = v);
                      },
                    ),
                  ),
                ],
              ),
              if (_isCustomTarget) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _customTargetCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Custom Target Score'),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Win by 2'),
                      value: _winByTwo,
                      onChanged: (v) => setState(() => _winByTwo = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _scoreCapCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Score Cap (Opt.)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Friends Playing (${_selectedPlayerIds.length})',
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (activePlayers.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        setState(() {
                          if (_selectedPlayerIds.length ==
                              activePlayers.length) {
                            _selectedPlayerIds.clear();
                          } else {
                            _selectedPlayerIds
                                .addAll(activePlayers.map((p) => p.id));
                          }
                        });
                      },
                      child: Text(
                        _selectedPlayerIds.length == activePlayers.length
                            ? 'Clear All'
                            : 'Select All',
                      ),
                    ),
                ],
              ),
              // Quick Add Friend inline
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _quickFriendCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        hintText: 'Quick add friend name...',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _quickAddFriend(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ToggleButtons(
                    isSelected: [
                      _quickGender == PlayerGender.male,
                      _quickGender == PlayerGender.female,
                    ],
                    onPressed: (i) => setState(() => _quickGender =
                        i == 0 ? PlayerGender.male : PlayerGender.female),
                    borderRadius: BorderRadius.circular(8),
                    constraints:
                        const BoxConstraints(minHeight: 40, minWidth: 36),
                    children: const [
                      Text('M', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text('F', style: TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _addingFriend ? null : _quickAddFriend,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (activePlayers.isEmpty)
                const Text('Add friends above to start queuing.')
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: activePlayers.map((p) {
                    final selected = _selectedPlayerIds.contains(p.id);
                    return FilterChip(
                      label: Text('${p.shortName} (${p.gender.dbValue})'),
                      selected: selected,
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _selectedPlayerIds.add(p.id);
                          } else {
                            _selectedPlayerIds.remove(p.id);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? 'Starting Session...' : 'Start Session'),
              ),
            ],
          ),
        );
      },
    );
  }
}
