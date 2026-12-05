# Softcreation Partner — Flutter/Dart source + Supabase mobile API

## What is included

- Flutter Material 3 mint/ivory catalog UI inspired by the supplied reference: onboarding-style login, product cards, bottom navigation, cart, order history, quotation requests, account.
- Remember Me: enabled stores session token in secure storage (30-day server expiry); disabled keeps session only in app memory (12-hour server expiry). Username is remembered only when checked.
- Independent Supabase Edge Function backend, with server-side authentication, branch_portal permission checks and server-derived approved PI prices.
- Additive SQL for separate mobile sessions and login-attempt tracking. Does **not** alter or remove any existing SPGS table or web code.

## Start Flutter on Windows

1. Install Flutter stable, Android Studio and Android SDK, then run `flutter doctor`.
2. Extract this folder. In PowerShell, run `./CREATE_FLUTTER_PROJECT.ps1` from inside the extracted folder.
3. Open the generated `softcreation_partner_flutter` folder in VS Code or Android Studio.
4. In Supabase SQL Editor run `sql/001_mobile_only.sql`.
5. With Supabase CLI configured for the **same SPGS project**, deploy the Edge Function: `supabase functions deploy spgs-mobile --no-verify-jwt`.
6. Set secret on Supabase project: `SUPABASE_SERVICE_ROLE_KEY` (Edge Functions normally receive SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY automatically, but verify under function configuration; never put this key in Flutter).
7. Run Flutter using the publishable / anon client key and your deployed function URL:

```powershell
flutter run --dart-define=SPGS_MOBILE_API=https://YOUR_PROJECT.supabase.co/functions/v1/spgs-mobile --dart-define=SPGS_PUBLISHABLE_KEY=YOUR_PUBLIC_ANON_OR_PUBLISHABLE_KEY
```

For APK:
```powershell
flutter build apk --release --dart-define=SPGS_MOBILE_API=https://YOUR_PROJECT.supabase.co/functions/v1/spgs-mobile --dart-define=SPGS_PUBLISHABLE_KEY=YOUR_PUBLIC_ANON_OR_PUBLISHABLE_KEY
```

**No service-role credentials in Flutter.** Only published client key goes into `--dart-define`.

## Login and pricing behavior

- Uses existing `spgs_users`: `username`, `password`, `active`, `permissions` (must include `branch_portal`), `company_link_type`, `company_link_id`. Password is verified on the server, never downloaded to device. Uses same current legacy password format **temporarily**; plan a proper password-hash migration before wide deployment.
- PI eligibility: PI must have `sourceQuoteId` referencing a saved Q. Access is from linked/owned/introducer customers, branch requests, or doc ownership. Latest eligible PI's unit price wins by fingerprint matching the source JS `20-approved-prices-desk.js`.
- Mobile-only sessions and login-attempt tables are separate; existing SPGS logins unaffected.
- Orders are written to `spgs_sales_orders` with `payload` compatible with the core Approved Prices sales-order shape, and listed under the owner username.

## IMPORTANT integration limitations (read before production use)

1. **Order creation is an integration candidate, not proven full workflow parity.** The desktop SPGS code additionally generates a `dealerFulfilments` plan, writes audits, and may maintain state snapshots/ERP sync. This mobile function currently writes the `spgs_sales_orders` row only. Verify that desktop SPGS recognizes it, displays it, and creates the required fulfilment and dispatch records before using it for live customer orders. Do not assume production-control, dispatch, or ERP workflows will trigger automatically.
2. **Quotation request payload** is intentionally lightweight. Desktop request UI may require additional schema fields or state updates. Validate on a staging project before allowing customer requests in production.
3. This source package does not contain Flutter SDK-generated platform directories (`android/`, `ios/`, `windows/`, etc.). Run `CREATE_FLUTTER_PROJECT.ps1` to generate them with your installed Flutter SDK. This is a Flutter **source project**, not a precompiled APK.
4. Existing Supabase `anon` table privileges and disabled RLS remain a **critical exposure**. A secure mobile endpoint does not protect existing open REST endpoints. Do not publish this app externally until database access is remediated without breaking your SPGS web application.
5. No attachments/multiple delivery allocations implemented yet. Direct delivery only. Offline editing, notifications, and Windows receipt printing are separate features.
6. To enforce Android storage safety, do not log authentication tokens or enable untrusted device backups for secrets.

## Files

- `lib/main.dart`: UI and flow
- `lib/api.dart`: mobile HTTP client and secure Remember Me token storage
- `supabase/functions/spgs-mobile/index.ts`: server-side auth, catalog, orders, requests
- `sql/001_mobile_only.sql`: two mobile-only tables
- `CREATE_FLUTTER_PROJECT.ps1`: generates Flutter Android project using installed Flutter
