/// Where the API lives. On the website this is the same address as the page, so nothing needs setting.
/// The Android app has no page address, so it is built with the full one:
///   --dart-define=IBG_API=https://your-site.vercel.app/api/rpc   (see backend/README.md)
const String kApiUrl = String.fromEnvironment('IBG_API', defaultValue: '/api/rpc');

/// The Android app file the website serves.
const String kApkPath = '/ibg-hub.apk';

/// First day covered by the books. Cash in hand is counted from here.
const String kWorkbookStart = '2026-11-01';

const String kAppName = 'IB Gaming Hub';
