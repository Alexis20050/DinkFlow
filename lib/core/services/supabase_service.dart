import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sheeshaball/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  if (!AppConfig.isConfigured) return null;
  return Supabase.instance.client;
});
