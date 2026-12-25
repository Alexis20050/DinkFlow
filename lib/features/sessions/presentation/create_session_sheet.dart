import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/features/players/domain/player.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/sessions/domain/session_models.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';

const _prefLastCourts = 'sheeshaball_last_courts';
const _prefLastMode = 'sheeshaball_last_mode';
const _prefLastTarget = 'sheeshaball_last_target';
const _prefLastFeeMode = 'sheeshaball_last_fee_mode';
const _prefLastRentRate = 'sheeshaball_last_rent_rate';
const _prefLastHours = 'sheeshaball_last_hours';
const _prefLastPeakSurcharge = 'sheeshaball_last_peak_surcharge';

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
  final _feeAmountCtrl = TextEditingController(text: '250');
  final _courtRentRateCtrl = TextEditingController(text: '400');
  final _sessionHoursCtrl = TextEditingController(text: '2');
  final _extraFeesCtrl = TextEditingController(text: '0');

  String _format = 'doubles';
  SessionCategory _category = SessionCategory.open;
  MatchmakingMode _mode = MatchmakingMode.rotatingDoubles;
  PlayerGender _quickGender = PlayerGender.male;
  int _courtCount = 2;
  int _targetPreset = 11;
  bool _isCustomTarget = false;
  bool _winByTwo = true;
  int _bestOf = 1;
  int? _maxConsecutiveWins = 2;
  int _restPeriodMinutes = 0;
  int _targetMatchMinutes = 15;
  SessionFeeMode _feeMode = SessionFeeMode.none;
  double _peakSurcharge = 0;
  double? _peakHoursOverride;
  String _playerSearch = '';
  String _activePreset = 'custom';
  final Set<String> _selectedPlayerIds = {};
  bool _addingFriend = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text =
        'Open Play • ${AppConstants.formatLocalDate(DateTime.now().toUtc())}';
    _loadLastUsed();
  }

  Future<void> _loadLastUsed() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _courtCount = (prefs.getInt(_prefLastCourts) ?? 2).clamp(1, 20);
      final savedMode = prefs.getString(_prefLastMode);
      if (savedMode != null) _mode = MatchmakingMode.fromDb(savedMode);
      final savedTarget = prefs.getInt(_prefLastTarget);
      if (savedTarget != null && [11, 15, 21].contains(savedTarget)) {
        _targetPreset = savedTarget;
      }
      final savedFee = prefs.getString(_prefLastFeeMode);
      if (savedFee != null) _feeMode = SessionFeeMode.fromDb(savedFee);
      final savedRent = prefs.getDouble(_prefLastRentRate);
      if (savedRent != null && savedRent > 0) {
        _courtRentRateCtrl.text = savedRent.toStringAsFixed(0);
      }
      final savedHrs = prefs.getDouble(_prefLastHours);
      if (savedHrs != null && savedHrs > 0) {
        _sessionHoursCtrl.text = savedHrs.truncateToDouble() == savedHrs
            ? savedHrs.toStringAsFixed(0)
            : savedHrs.toStringAsFixed(1);
      }
      _peakSurcharge = prefs.getDouble(_prefLastPeakSurcharge) ?? 0;
    });
  }

  Future<void> _persistLastUsed(int target, double rentRate, double hrs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefLastCourts, _courtCount);
    await prefs.setString(_prefLastMode, _mode.dbValue);
    await prefs.setInt(_prefLastTarget, target);
    await prefs.setString(_prefLastFeeMode, _feeMode.dbValue);
    if (rentRate > 0) await prefs.setDouble(_prefLastRentRate, rentRate);
    if (hrs > 0) await prefs.setDouble(_prefLastHours, hrs);
    await prefs.setDouble(_prefLastPeakSurcharge, _peakSurcharge);
  }

  void _applyPreset(String id) {
    setState(() {
      _activePreset = id;
      switch (id) {
        case 'social':
          _format = 'doubles';
          _category = SessionCategory.open;
          _mode = MatchmakingMode.rotatingDoubles;
          _isCustomTarget = false;
          _targetPreset = 11;
          _winByTwo = true;
          _bestOf = 1;
        case 'winners':
          _format = 'doubles';
          _category = SessionCategory.open;
          _mode = MatchmakingMode.winnersStay;
          _maxConsecutiveWins = 2;
          _isCustomTarget = false;
          _targetPreset = 11;
          _winByTwo = true;
        case 'balanced':
          _format = 'doubles';
          _category = SessionCategory.open;
          _mode = MatchmakingMode.balanced;
          _isCustomTarget = false;
          _targetPreset = 11;
          _winByTwo = true;
        case 'paddle':
          _format = 'doubles';
          _category = SessionCategory.open;
          _mode = MatchmakingMode.paddleStack;
          _isCustomTarget = false;
          _targetPreset = 11;
          _winByTwo = true;
        case 'mixed':
          _format = 'doubles';
          _category = SessionCategory.mixed;
          _mode = MatchmakingMode.rotatingDoubles;
          _isCustomTarget = false;
          _targetPreset = 11;
          _winByTwo = true;
      }
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _quickFriendCtrl.dispose();
    _customTargetCtrl.dispose();
    _scoreCapCtrl.dispose();
    _feeAmountCtrl.dispose();
    _courtRentRateCtrl.dispose();
    _sessionHoursCtrl.dispose();
    _extraFeesCtrl.dispose();
    super.dispose();
  }

  ({double total, double perPlayer, double peakHours, double peakTotal})
      _liveFeePreview() {
    final players = _selectedPlayerIds.isEmpty ? 1 : _selectedPlayerIds.length;
    return switch (_feeMode) {
      SessionFeeMode.none => (
          total: 0,
          perPlayer: 0,
          peakHours: 0,
          peakTotal: 0,
        ),
      SessionFeeMode.fixed => () {
          final v = double.tryParse(_feeAmountCtrl.text.trim()) ?? 0;
          return (
            total: v * players,
            perPlayer: v,
            peakHours: 0.0,
            peakTotal: 0.0,
          );
        }(),
      SessionFeeMode.splitTotal => () {
          final v = double.tryParse(_feeAmountCtrl.text.trim()) ?? 0;
          return (
            total: v,
            perPlayer: (v / players).ceilToDouble(),
            peakHours: 0.0,
            peakTotal: 0.0,
          );
        }(),
      SessionFeeMode.courtRent => () {
          final rate = double.tryParse(_courtRentRateCtrl.text.trim()) ?? 0;
          final hrs = double.tryParse(_sessionHoursCtrl.text.trim()) ?? 0;
          final extras = double.tryParse(_extraFeesCtrl.text.trim()) ?? 0;
          final autoPeak = PlayingSession.computePeakHours(
            startLocal: DateTime.now(),
            sessionHours: hrs,
            peakStartHour: 18,
          );
          final effPeak = (_peakHoursOverride ?? autoPeak).clamp(0.0, hrs);
          final peakTotal = _peakSurcharge * _courtCount * effPeak;
          final total = (rate * _courtCount * hrs) + peakTotal + extras;
          return (
            total: total,
            perPlayer: (total / players).ceilToDouble(),
            peakHours: effPeak,
            peakTotal: peakTotal,
          );
        }(),
    };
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
    if (_courtCount < 1) {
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
      final feeVal = (_feeMode == SessionFeeMode.fixed ||
              _feeMode == SessionFeeMode.splitTotal)
          ? (double.tryParse(_feeAmountCtrl.text.trim()) ?? 0.0)
          : 0.0;
      final rentRate = _feeMode == SessionFeeMode.courtRent
          ? (double.tryParse(_courtRentRateCtrl.text.trim()) ?? 0.0)
          : 0.0;
      final hrs = _feeMode == SessionFeeMode.courtRent
          ? (double.tryParse(_sessionHoursCtrl.text.trim()) ?? 2.0)
          : 2.0;
      final extras = _feeMode == SessionFeeMode.courtRent
          ? (double.tryParse(_extraFeesCtrl.text.trim()) ?? 0.0)
          : 0.0;

      await _persistLastUsed(target, rentRate, hrs);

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
            restPeriodMinutes: _restPeriodMinutes,
            maxConsecutiveWins: _maxConsecutiveWins,
            targetMatchMinutes: _targetMatchMinutes,
            autoStage: true,
            feeMode: _feeMode,
            feeAmount: feeVal,
            courtRentRate: rentRate,
            sessionHours: hrs,
            extraFees: extras,
            peakSurchargePerHour:
                _feeMode == SessionFeeMode.courtRent ? _peakSurcharge : 0,
            peakStartHour: 18,
            peakHoursOverride:
                _feeMode == SessionFeeMode.courtRent ? _peakHoursOverride : null,
            courtCount: _courtCount,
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
    final filteredPlayers = _playerSearch.isEmpty
        ? activePlayers
        : activePlayers
            .where((p) => p.displayName.toLowerCase().contains(_playerSearch))
            .toList();

    final feePreview = _liveFeePreview();
    final theme = Theme.of(context);
    final minNeeded = _format == 'singles' ? 2 : 4;
    final readyCourts =
        (_selectedPlayerIds.length ~/ minNeeded).clamp(0, _courtCount);

    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      expand: false,
      builder: (context, scrollCtrl) {
        return Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Start New Queue Session',
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Pick a preset or customize below',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Body
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  MediaQuery.of(context).viewInsets.bottom + 20,
                ),
                children: [
                  if (_error != null) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // 1-Tap Quick Presets Strip
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ('social', '⚡ Social Rotate'),
                        ('winners', '🔥 Winners Stay'),
                        ('balanced', '★ Star Balanced'),
                        ('paddle', '🎾 Paddle Stack'),
                        ('mixed', '👫 Mixed'),
                      ].map((item) {
                        final selected = _activePreset == item.$1;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(item.$2),
                            selected: selected,
                            onSelected: (_) => _applyPreset(item.$1),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Section 1: Session Setup Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _MicroHeader('SESSION SETUP'),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Session Name',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: SegmentedButton<String>(
                                  segments: const [
                                    ButtonSegment(
                                      value: 'doubles',
                                      label: Text('Doubles'),
                                    ),
                                    ButtonSegment(
                                      value: 'singles',
                                      label: Text('Singles'),
                                    ),
                                  ],
                                  selected: {_format},
                                  onSelectionChanged: (s) => setState(() {
                                    _format = s.first;
                                    _activePreset = 'custom';
                                  }),
                                ),
                              ),
                              const SizedBox(width: 10),
                              _CourtsStepper(
                                count: _courtCount,
                                onChanged: (next) =>
                                    setState(() => _courtCount = next),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<MatchmakingMode>(
                            initialValue: _mode,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Rotation Mode',
                              isDense: true,
                            ),
                            items: MatchmakingMode.values
                                .where((m) => m != MatchmakingMode.manual)
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(m.label),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() {
                                  _mode = v;
                                  _activePreset = 'custom';
                                });
                              }
                            },
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: SessionCategory.values.map((c) {
                              return ChoiceChip(
                                label: Text(c.label),
                                selected: _category == c,
                                onSelected: (_) => setState(() {
                                  _category = c;
                                  _activePreset = 'custom';
                                }),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Section 2: Scoring Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _MicroHeader('SCORING'),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final pts in [11, 15, 21])
                                ChoiceChip(
                                  label: Text('To $pts'),
                                  selected:
                                      !_isCustomTarget && _targetPreset == pts,
                                  onSelected: (_) => setState(() {
                                    _isCustomTarget = false;
                                    _targetPreset = pts;
                                  }),
                                ),
                              ChoiceChip(
                                label: const Text('Custom'),
                                selected: _isCustomTarget,
                                onSelected: (_) =>
                                    setState(() => _isCustomTarget = true),
                              ),
                              FilterChip(
                                label: const Text('Win by 2'),
                                selected: _winByTwo,
                                onSelected: (v) =>
                                    setState(() => _winByTwo = v),
                              ),
                              FilterChip(
                                label:
                                    Text(_bestOf == 3 ? 'Best of 3' : '1 Game'),
                                selected: _bestOf == 3,
                                onSelected: (v) =>
                                    setState(() => _bestOf = v ? 3 : 1),
                              ),
                            ],
                          ),
                          if (_isCustomTarget) ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _customTargetCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Custom Target Score',
                                isDense: true,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Section 3: Court Rent & Fees
                  Card(
                    child: Theme(
                      data: theme.copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        leading: const Icon(Icons.payments_outlined, size: 20),
                        title: const Text(
                          'Court Rent & Fees',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          _feeMode == SessionFeeMode.none
                              ? 'Off • Tap to split court rent'
                              : '${_feeMode.label} • ₱${feePreview.total.toStringAsFixed(0)} total',
                          style: theme.textTheme.bodySmall,
                        ),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        children: [
                          DropdownButtonFormField<SessionFeeMode>(
                            initialValue: _feeMode,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Fee Mode',
                              isDense: true,
                            ),
                            items: SessionFeeMode.values
                                .map((m) => DropdownMenuItem(
                                      value: m,
                                      child: Text(m.label),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _feeMode = v);
                            },
                          ),
                          if (_feeMode == SessionFeeMode.fixed ||
                              _feeMode == SessionFeeMode.splitTotal) ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _feeAmountCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: _feeMode == SessionFeeMode.fixed
                                    ? 'Fee per Player (₱)'
                                    : 'Total Cost to Split (₱)',
                                isDense: true,
                              ),
                            ),
                          ],
                          if (_feeMode == SessionFeeMode.courtRent) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: _courtRentRateCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      labelText: 'Rate / Court / Hr (₱)',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _sessionHoursCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      labelText: 'Hours',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            // Quick 1-tap Hours & Rate presets
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final h in ['1', '2', '3', '4'])
                                  ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text('${h}h'),
                                    onPressed: () => setState(
                                      () => _sessionHoursCtrl.text = h,
                                    ),
                                  ),
                                for (final r in ['300', '400', '500', '600'])
                                  ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text('₱$r'),
                                    onPressed: () => setState(
                                      () => _courtRentRateCtrl.text = r,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Evening / Lights Surcharge (6 PM onwards)',
                              style: theme.textTheme.labelMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final add in [0.0, 50.0, 100.0, 150.0])
                                  ChoiceChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      add == 0
                                          ? 'Off'
                                          : '+₱${add.toStringAsFixed(0)}/hr',
                                    ),
                                    selected: (_peakSurcharge - add).abs() < 0.01,
                                    onSelected: (_) =>
                                        setState(() => _peakSurcharge = add),
                                  ),
                              ],
                            ),
                            if (_peakSurcharge > 0) ...[
                              const SizedBox(height: 6),
                              Builder(
                                builder: (context) {
                                  final hrs = double.tryParse(
                                          _sessionHoursCtrl.text.trim()) ??
                                      2.0;
                                  final autoPeak =
                                      PlayingSession.computePeakHours(
                                    startLocal: DateTime.now(),
                                    sessionHours: hrs,
                                    peakStartHour: 18,
                                  );
                                  return Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      ChoiceChip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          'Auto 6PM+ (${autoPeak.toStringAsFixed(autoPeak.truncateToDouble() == autoPeak ? 0 : 1)}h)',
                                        ),
                                        selected: _peakHoursOverride == null,
                                        onSelected: (_) => setState(
                                          () => _peakHoursOverride = null,
                                        ),
                                      ),
                                      for (final ph in [1.0, 2.0, hrs])
                                        if (ph > 0 && ph <= hrs)
                                          ChoiceChip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            label: Text(
                                              ph == hrs
                                                  ? 'All (${hrs.toStringAsFixed(hrs.truncateToDouble() == hrs ? 0 : 1)}h)'
                                                  : '${ph.toStringAsFixed(0)}h peak',
                                            ),
                                            selected: _peakHoursOverride !=
                                                    null &&
                                                (_peakHoursOverride! - ph)
                                                        .abs() <
                                                    0.01,
                                            onSelected: (_) => setState(
                                              () => _peakHoursOverride = ph,
                                            ),
                                          ),
                                    ],
                                  );
                                },
                              ),
                            ],
                            const SizedBox(height: 10),
                            TextField(
                              controller: _extraFeesCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Balls / Extras (₱, Optional)',
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color:
                                    AppColors.courtTeal.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$_courtCount ct × ₱${_courtRentRateCtrl.text.trim().isEmpty ? '0' : _courtRentRateCtrl.text.trim()}/hr × ${_sessionHoursCtrl.text.trim().isEmpty ? '0' : _sessionHoursCtrl.text.trim()}h${feePreview.peakTotal > 0 ? ' + ${feePreview.peakHours.toStringAsFixed(feePreview.peakHours.truncateToDouble() == feePreview.peakHours ? 0 : 1)}h 6PM+ (₱${feePreview.peakTotal.toStringAsFixed(0)})' : ''} = ₱${feePreview.total.toStringAsFixed(0)} total${_selectedPlayerIds.isNotEmpty ? ' • ₱${feePreview.perPlayer.toStringAsFixed(0)}/player' : ''}',
                                style: AppTextStyles.tabular.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.courtTeal,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Section 4: Advanced Rules & Timers
                  Card(
                    child: Theme(
                      data: theme.copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        leading: const Icon(Icons.tune, size: 20),
                        title: const Text(
                          'Advanced Rules & Timers',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          'Cooldown, rally alert, score cap',
                          style: theme.textTheme.bodySmall,
                        ),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        children: [
                          if (_mode == MatchmakingMode.winnersStay) ...[
                            DropdownButtonFormField<int?>(
                              initialValue: _maxConsecutiveWins,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Win Streak Cap',
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(value: 1, child: Text('1 win')),
                                DropdownMenuItem(
                                    value: 2, child: Text('2 wins')),
                                DropdownMenuItem(
                                    value: 3, child: Text('3 wins')),
                                DropdownMenuItem(
                                    value: null, child: Text('Unlimited')),
                              ],
                              onChanged: (v) =>
                                  setState(() => _maxConsecutiveWins = v),
                            ),
                            const SizedBox(height: 10),
                          ],
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<int>(
                                  initialValue: _restPeriodMinutes,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Rest Cooldown',
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 0, child: Text('None')),
                                    DropdownMenuItem(
                                        value: 3, child: Text('3 min')),
                                    DropdownMenuItem(
                                        value: 5, child: Text('5 min')),
                                    DropdownMenuItem(
                                        value: 10, child: Text('10 min')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _restPeriodMinutes = v);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: DropdownButtonFormField<int>(
                                  initialValue: _targetMatchMinutes,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Rally Alert',
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 10, child: Text('10 min')),
                                    DropdownMenuItem(
                                        value: 15, child: Text('15 min')),
                                    DropdownMenuItem(
                                        value: 20, child: Text('20 min')),
                                    DropdownMenuItem(
                                        value: 30, child: Text('30 min')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _targetMatchMinutes = v);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _scoreCapCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Score Cap (Optional, e.g. 15)',
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Section 5: Friends Playing Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Friends Playing (${_selectedPlayerIds.length})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              if (activePlayers.isNotEmpty)
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      if (_selectedPlayerIds.length ==
                                          activePlayers.length) {
                                        _selectedPlayerIds.clear();
                                      } else {
                                        _selectedPlayerIds.addAll(
                                          activePlayers.map((p) => p.id),
                                        );
                                      }
                                    });
                                  },
                                  child: Text(
                                    _selectedPlayerIds.length ==
                                            activePlayers.length
                                        ? 'Clear All'
                                        : 'Select All',
                                  ),
                                ),
                            ],
                          ),
                          if (activePlayers.length > 6) ...[
                            TextField(
                              decoration: const InputDecoration(
                                hintText: 'Filter friends...',
                                prefixIcon: Icon(Icons.search, size: 18),
                                isDense: true,
                              ),
                              onChanged: (v) => setState(
                                () => _playerSearch = v.trim().toLowerCase(),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _quickFriendCtrl,
                                  textCapitalization: TextCapitalization.words,
                                  decoration: const InputDecoration(
                                    hintText: 'Quick add new friend...',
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
                                    i == 0
                                        ? PlayerGender.male
                                        : PlayerGender.female),
                                borderRadius: BorderRadius.circular(8),
                                constraints: const BoxConstraints(
                                    minHeight: 40, minWidth: 34),
                                children: const [
                                  Text('M',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  Text('F',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700)),
                                ],
                              ),
                              const SizedBox(width: 6),
                              FilledButton(
                                onPressed:
                                    _addingFriend ? null : _quickAddFriend,
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 42),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                ),
                                child: const Text('Add'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (filteredPlayers.isEmpty)
                            Text(
                              activePlayers.isEmpty
                                  ? 'Add friends above or let them QR check in live.'
                                  : 'No matching friends.',
                              style: theme.textTheme.bodySmall,
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: filteredPlayers.map((p) {
                                final selected =
                                    _selectedPlayerIds.contains(p.id);
                                final stars = StarRatingHelper.starsForPlayer(
                                  elo: p.doublesRating,
                                  explicitSkillRating: p.skillRating,
                                  rankedMatchesPlayed: p.doublesRankedMatches,
                                );
                                return FilterChip(
                                  label: Text(
                                    '${p.shortName} • ★${stars.toStringAsFixed(1)}',
                                  ),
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
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),

            // Sticky Bottom CTA Bar
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      readyCourts > 0
                          ? '$_courtCount ${_courtCount == 1 ? 'Court' : 'Courts'} • ${_selectedPlayerIds.length} Players ($readyCourts match${readyCourts == 1 ? '' : 'es'} ready)${_feeMode != SessionFeeMode.none ? ' • ₱${feePreview.perPlayer.toStringAsFixed(0)}/ea' : ''}'
                          : '$_courtCount ${_courtCount == 1 ? 'Court' : 'Courts'} • ${_selectedPlayerIds.length} Players${_feeMode != SessionFeeMode.none ? ' • ₱${feePreview.total.toStringAsFixed(0)} total' : ''} (or check in via QR)',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: readyCourts > 0 ? AppColors.courtTeal : null,
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _saving ? null : _submit,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(
                          _saving ? 'Starting Session...' : 'Start Session'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MicroHeader extends StatelessWidget {
  const _MicroHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
            color: AppColors.courtTeal,
          ),
    );
  }
}

class _CourtsStepper extends StatelessWidget {
  const _CourtsStepper({required this.count, required this.onChanged});

  final int count;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final border = Theme.of(context).colorScheme.outline;
    return Container(
      height: 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Remove court',
            onPressed: count > 1 ? () => onChanged(count - 1) : null,
            icon: const Icon(Icons.remove, size: 18),
          ),
          Text(
            '$count Ct',
            style: AppTextStyles.tabular.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Add court',
            onPressed: count < 20 ? () => onChanged(count + 1) : null,
            icon: const Icon(Icons.add, size: 18),
          ),
        ],
      ),
    );
  }
}
