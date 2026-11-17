/// Supabase connection settings supplied at build/run time.
///
/// Example: flutter run --dart-define=SUPABASE_ANON_KEY=your-anon-key
abstract final class SupabaseConfig {
  static const url = 'https://pouffxheivnbzbguqdkv.supabase.co';
  static const publishableKey = String.fromEnvironment('SUPABASE_ANON_KEY');
}
