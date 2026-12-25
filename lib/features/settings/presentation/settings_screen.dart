import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sheeshaball/app/theme/app_theme.dart';
import 'package:sheeshaball/core/constants/app_constants.dart';
import 'package:sheeshaball/core/services/local_database_service.dart';
import 'package:sheeshaball/core/widgets/app_widgets.dart';
import 'package:sheeshaball/features/auth/presentation/auth_controller.dart';
import 'package:sheeshaball/features/players/presentation/players_controller.dart';
import 'package:sheeshaball/features/sessions/presentation/session_controller.dart';

const _clubNamePrefKey = 'sheeshaball_club_name';
const _themeModePrefKey = 'sheeshaball_theme_mode';
const _daylightContrastPrefKey = 'sheeshaball_daylight_contrast';

final clubNameProvider =
    AsyncNotifierProvider<ClubNameNotifier, String>(ClubNameNotifier.new);

class ClubNameNotifier extends AsyncNotifier<String> {
  @override
  Future<String> build() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_clubNamePrefKey) ?? AppConstants.appTagline;
  }

  Future<void> setClubName(String name) async {
    final trimmed = name.trim();
    final value = trimmed.isEmpty ? AppConstants.appTagline : trimmed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_clubNamePrefKey, value);
    state = AsyncData(value);
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _loadSaved();
    return ThemeMode.system;
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_themeModePrefKey);
    final mode = switch (saved) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    if (state != mode) state = mode;
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModePrefKey, mode.name);
  }
}

final highContrastDaylightProvider =
    NotifierProvider<HighContrastDaylightNotifier, bool>(
  HighContrastDaylightNotifier.new,
);

class HighContrastDaylightNotifier extends Notifier<bool> {
  @override
  bool build() {
    _loadSaved();
    return false;
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool(_daylightContrastPrefKey) ?? false;
    if (state != saved) state = saved;
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_daylightContrastPrefKey, enabled);
  }
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _editClubName(
    BuildContext context,
    WidgetRef ref,
    String currentName,
  ) async {
    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _TextPromptDialog(
        title: 'Club / Group Name',
        initialValue: currentName,
        labelText: 'Name shown on home header',
        hintText: 'e.g. Sunset Pickleball Club',
        confirmLabel: 'Save',
      ),
    );
    if (saved != null) {
      await ref.read(clubNameProvider.notifier).setClubName(saved);
    }
  }

  Future<void> _exportBackup(BuildContext context, WidgetRef ref) async {
    try {
      final json = await ref.read(localDatabaseProvider).exportFullDatabaseJson();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/sheeshaball_backup.json');
      await file.writeAsString(json);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: 'Sheeshaball Full Backup',
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e')),
        );
      }
    }
  }

  Future<void> _restoreBackup(BuildContext context, WidgetRef ref) async {
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => const _TextPromptDialog(
        title: 'Restore Backup',
        labelText: 'Paste sheeshaball_backup.json content',
        hintText: '{"players": [...], "sessions": [...]}',
        confirmLabel: 'Restore',
        maxLines: 6,
      ),
    );
    if (raw == null || raw.trim().isEmpty) return;

    try {
      await ref.read(localDatabaseProvider).restoreFromDatabaseJson(raw);
      await ref.read(playersProvider.notifier).refresh();
      await ref.read(activeSessionProvider.notifier).refresh();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Backup restored & star ratings refreshed.'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Restore failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final organizer = ref.watch(authControllerProvider).value;
    final isLocal = ref.watch(localModeProvider).value ?? false;
    final clubName =
        ref.watch(clubNameProvider).value ?? AppConstants.appTagline;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: Icon(
                isLocal ? Icons.phone_android : Icons.cloud_done_outlined,
              ),
              title: Text(organizer?.displayName ?? 'Session Organizer'),
              subtitle: Text(
                isLocal
                    ? 'Offline Local Mode • Saved on this phone'
                    : (organizer?.email ?? 'Cloud Mode (Supabase)'),
              ),
              trailing: StatusBadge(
                label: isLocal ? 'OFFLINE' : 'CLOUD',
                color: isLocal ? AppColors.warning : AppColors.success,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Club & Group',
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.groups_outlined),
              title: const Text('Club / Group Name'),
              subtitle: Text(clubName),
              trailing: const Icon(Icons.edit_outlined, size: 18),
              onTap: () => _editClubName(context, ref, clubName),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Appearance',
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                          value: ThemeMode.system, label: Text('System')),
                      ButtonSegment(
                          value: ThemeMode.light, label: Text('Light')),
                      ButtonSegment(
                          value: ThemeMode.dark, label: Text('Dark')),
                    ],
                    selected: {themeMode},
                    onSelectionChanged: (sel) {
                      ref.read(themeModeProvider.notifier).setMode(sel.first);
                    },
                  ),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Outdoor Daylight (High-Contrast)'),
                  subtitle: const Text(
                    'Boosts borders & contrast for bright outdoor courts',
                  ),
                  value: ref.watch(highContrastDaylightProvider),
                  onChanged: (v) => ref
                      .read(highContrastDaylightProvider.notifier)
                      .setEnabled(v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (isLocal) ...[
            Text(
              'Data & Backup',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.download_outlined),
                    title: const Text('Export Full Backup (JSON)'),
                    subtitle: const Text(
                      'Save or share players, sessions, matches & brackets',
                    ),
                    onTap: () => _exportBackup(context, ref),
                  ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.restore_outlined),
                    title: const Text('Restore from Backup'),
                    subtitle: const Text(
                      'Import a Sheeshaball JSON backup & refresh stats',
                    ),
                    onTap: () => _restoreBackup(context, ref),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text(AppConstants.appName),
              subtitle: Text(
                '${AppConstants.appTagline} • Local Time (${DateTime.now().timeZoneName})',
              ),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () =>
                ref.read(authControllerProvider.notifier).signOut(),
            icon: const Icon(Icons.logout),
            label: Text(isLocal ? 'Switch to Cloud / Sign In' : 'Sign Out'),
          ),
        ],
      ),
    );
  }
}

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.labelText,
    required this.hintText,
    required this.confirmLabel,
    this.initialValue = '',
    this.maxLines = 1,
  });

  final String title;
  final String labelText;
  final String hintText;
  final String confirmLabel;
  final String initialValue;
  final int maxLines;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        maxLines: widget.maxLines,
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ctrl.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
