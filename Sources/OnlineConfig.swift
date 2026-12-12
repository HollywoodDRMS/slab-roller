// Filled in by the GitHub build once the online server is set up (tools/setup_online.py).
// Empty means online features are switched off. The key here is Supabase's public
// "anon" key: it is meant to ship inside apps, and the database rules decide what it can do.
enum OnlineConfig {
    static let url = ""
    static let key = ""
}
