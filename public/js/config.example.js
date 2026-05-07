// Copy this file to `config.js` (ignored by git) and fill in your own values.
// This lets you change Supabase project/API without editing the app code.
//
// Example:
//   cp public/js/config.example.js public/js/config.js
// Then edit `public/js/config.js`.
//
// IMPORTANT: Do not commit `config.js` (it may contain keys).
window.EMERGENCY_CONFIG = {
  // Supabase project URL, e.g. "https://<project-ref>.supabase.co"
  supabaseUrl: "https://your-project.supabase.co",

  // Supabase anon/public key (Settings -> API -> Project API keys -> anon public)
  supabaseAnonKey: "your-anon-key-here",

  // Optional: OpenCage API key for reverse geocoding
  opencageApiKey: "your-opencage-api-key-here",

  // Optional: override where verify pages should send users afterwards
  // loginUrl: "login.html",
};

