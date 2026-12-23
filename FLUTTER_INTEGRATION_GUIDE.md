# VEYRA Flutter SDK — Frontend Developer Integration Guide

This guide explains how to integrate the **`secure_identity_flutter`** SDK (v1.0.15+, Option C light-first UI) into a Flutter app connecting to **`https://veyra.sybertechnology.com`**.

---

## 1. Architecture & Security Rule (Read First)

Never put your VEYRA `clientKey` or `clientSecret` inside your Flutter app.

1. **Your backend server** authenticates to `https://veyra.sybertechnology.com` using your VEYRA API credentials (`X-Client-Key` / `X-Client-Secret`, or `@veyra/secure-identity-server`) and creates a **short-lived mobile verification session** (`POST /api/v1/mobile/sessions`).
2. Your backend returns only the temporary `sessionToken` (and `sessionId`) to your Flutter app.
3. **Your Flutter app** calls `SecureIdentity.start(...)` with `apiBaseUrl: 'https://veyra.sybertechnology.com/api'` and that temporary `sessionToken`.
4. **Your backend server** fetches the final authoritative KYC decision (`GET /api/v1/sessions/:sessionId/decision` or webhook) before granting the user access to your product (eSIM, wallet, banking account, etc.).

---

## 2. Requirements

- **Flutter**: `>= 3.16.0`
- **Dart SDK**: `>= 3.2.0 < 4.0.0`
- **Android**: `minSdkVersion 21+`, physical device with front & rear cameras
- **iOS**: `iOS 13.0+` (uses Apple built-in Vision.framework with zero third-party CocoaPods), physical device with front & rear cameras

---

## 3. Add the Package to `pubspec.yaml`

Add `secure_identity_flutter` from VEYRA's hosted Dart Pub registry on `veyra.sybertechnology.com` (no GitHub access or token required):

```yaml
dependencies:
  flutter:
    sdk: flutter
  secure_identity_flutter:
    hosted: https://veyra.sybertechnology.com/api/pub
    version: 1.1.0
```

Then run:

```bash
flutter pub get
```

---

## 4. Platform Camera Permissions

### Android (`android/app/src/main/AndroidManifest.xml`)
```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.CAMERA" />
<uses-feature android:name="android.hardware.camera" android:required="true" />
```

### iOS (`ios/Runner/Info.plist`)
```xml
<key>NSCameraUsageDescription</key>
<string>We use your camera to scan your identity document and complete a quick face check.</string>
```

---

## 5. Step 1 (Backend): Create a Mobile Session on `veyra.sybertechnology.com`

Your backend creates a short-lived session for each user attempt:

```http
POST https://veyra.sybertechnology.com/api/v1/mobile/sessions
Content-Type: application/json
X-Client-Key: <YOUR_VEYRA_CLIENT_KEY>
X-Client-Secret: <YOUR_VEYRA_CLIENT_SECRET>
Idempotency-Key: <unique-uuid-per-attempt>
```

Example JSON body:

```json
{
  "customerReference": "order-12345",
  "locale": "en",
  "branding": {
    "companyName": "MTN Sudan"
  },
  "flow": {
    "documentType": "sudanese_passport",
    "documentCapture": "camera",
    "selfie": "required",
    "minimumAge": 18,
    "maxAttempts": 3,
    "allowExpiredDocument": false
  }
}
```

- **`documentType`**: `"sudanese_passport"` (default) or `"sudanese_national_id"` (automatically runs front → back → selfie).
- **`locale`**: `"en"` (English LTR) or `"ar"` (Arabic RTL).
- **`allowExpiredDocument`**: Keep `false` in production; set `true` in **Sandbox** only when testing with an expired passport or ID card.

The response returns:

```json
{
  "sessionId": "...",
  "sessionToken": "eyJ...",
  "expiresAt": "2026-12-22T15:00:00.000Z"
}
```

Return `sessionToken` (and `sessionId` if your backend tracks it) to your Flutter app.

---

## 6. Step 2 (Flutter): Launch `SecureIdentity.start` with Client Branding

The SDK ships with the **Option C light-first white design** out of the box. Customize your brand color, company badge name, logo asset, and locale using `SecureIdentityAppearance`:

```dart
import 'package:flutter/material.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

Future<void> startIdentityVerification(
  BuildContext context, {
  required String sessionToken,
  required bool isArabic,
}) async {
  // Example: MTN Sudan branding (swap colors & companyName for any client)
  const appearance = SecureIdentityAppearance(
    companyName: 'MTN Sudan',
    primaryColor: ColorValue(0xffffcb05), // Client accent color
    backgroundColor: ColorValue(0xffffffff), // Option C crisp white
    textColor: ColorValue(0xff141210), // Primary ink
    borderRadius: 16,
    themeMode: SecureIdentityThemeMode.light,
    // Optional: logoAsset: 'assets/mtn_logo.png',
  );

  final result = await SecureIdentity.start(
    context: context,
    sessionToken: sessionToken,
    apiBaseUrl: 'https://veyra.sybertechnology.com/api',
    locale: isArabic ? SecureIdentityLocale.ar : SecureIdentityLocale.en,
    appearance: appearance,
    allowCancel: true,
    captureProtection: CaptureProtectionMode.normal,
    // Optional custom consent wording & terms link:
    // consentText: 'Custom privacy & biometric consent wording...',
    // onOpenTerms: () => openPrivacyPolicy(context),
  );

  if (!context.mounted) return;
  handleVerificationResult(context, result);
}
```

### Example for another brand (e.g. Zain Sudan)
```dart
const zainAppearance = SecureIdentityAppearance(
  companyName: 'Zain Sudan',
  primaryColor: ColorValue(0xffed088d),
  secondaryColor: ColorValue(0xff600e69),
  backgroundColor: ColorValue(0xffffffff),
  textColor: ColorValue(0xff141210),
  borderRadius: 16,
  themeMode: SecureIdentityThemeMode.light,
);
```

Button text contrast (`onPrimary`) is automatically computed to meet WCAG AA (≥ 4.5:1) against your `primaryColor`.

---

## 7. Step 3 (Flutter): Handle the Returned Result

`SecureIdentity.start(...)` returns a `SecureIdentityResult?` (or `null` if dismissed before completion):

```dart
void handleVerificationResult(
  BuildContext context,
  SecureIdentityResult? result,
) {
  if (result == null) {
    // User closed the flow before finishing
    return;
  }

  switch (result.status) {
    case VerificationStatus.completed:
      // Verified! Ask YOUR backend to confirm the authoritative decision
      // before unlocking the service.
      break;
    case VerificationStatus.pendingReview:
      // Submitted for manual review — never treat as approved.
      // Poll your backend or wait for a webhook/push notification.
      break;
    case VerificationStatus.rejected:
      // Rejected (e.g. expired_document, unsupported_document, camera_document_copy)
      break;
    case VerificationStatus.canceled:
      // User explicitly canceled
      break;
    case VerificationStatus.expired:
      // Session token expired — request a fresh sessionToken from your backend
      break;
    case VerificationStatus.failed:
    default:
      // Technical error — allow the user to retry with a new session
      break;
  }
}
```

> **Important**: Never trust a client-side `VerificationStatus.completed` alone to activate a SIM, disburse funds, or unlock an account. Always verify the session decision on your backend server using `sessionId`.

---

## 8. Sandbox Testing Tips

- **Preview all SDK screens without a backend or camera**:
  ```dart
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => const SecureIdentityDesignPreview(appearance: appearance),
    ),
  );
  ```
- **Testing with an expired passport/ID in Sandbox**:
  - Set `"allowExpiredDocument": true` in `flow` when your backend creates the Sandbox session (or override on a Sandbox `created` session via `PATCH /api/v1/mobile/sessions/configuration` with `{ "flow": { "allowExpiredDocument": true } }`).
  - All other checks (MRZ checksums, nationality, authenticity, liveness, face match) remain enforced.
- **Switching language (English / Arabic RTL)**:
  - Pass `locale: SecureIdentityLocale.ar` to `SecureIdentity.start(...)` and `"locale": "ar"` when creating the backend session. All screens flip to RTL automatically.
- **Real device required for camera & liveness**:
  - Emulators/simulators cannot properly validate camera focus, glare detection, or head-turn/blink liveness. Always run final QA on a physical Android and iOS phone in normal indoor lighting.

---

## 9. Quick Troubleshooting

| Issue | Cause & Fix |
|---|---|
| `A temporary session token is required.` | `sessionToken` is empty or shorter than 20 chars — ensure your backend returned the `sessionToken` from `POST /api/v1/mobile/sessions`. |
| `401 / 403` from `veyra.sybertechnology.com` | Session token expired or wrong environment (Sandbox vs Live credentials). Request a fresh session from your backend. |
| Rejected with `expired_document` | The document's expiry date has passed and `flow.allowExpiredDocument` was `false`. Use a valid document, or set `allowExpiredDocument: true` for Sandbox testing only. |
| Camera permission denied screen | Verify `NSCameraUsageDescription` (iOS) and `android.permission.CAMERA` (Android) are present and rebuild the app. |
