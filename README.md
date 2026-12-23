# Veyra Flutter SDK

## Shared / Guided design

The SDK uses the Figma Shared/Guided flow for welcome, consent, camera permission,
document capture/review, selfie guidance, processing and result screens. The
document type remains pinned to the trusted session configuration. A review-held
result is never presented as an approval.

Set client branding without changing SDK source:

```dart
const appearance = SecureIdentityAppearance(
  primaryColor: ColorValue(0xff2563eb),
  secondaryColor: ColorValue(0xff7c3aed),
  backgroundColor: ColorValue(0xff000000),
  textColor: ColorValue(0xffffffff),
  themeMode: SecureIdentityThemeMode.dark,
);
```

Pass `appearance` to `SecureIdentity.start` or `SecureIdentityConfiguration`.
Omit `secondaryColor` to derive secondary accents from the primary. Text contrast
is adjusted for readability; semantic warnings and errors stay distinguishable.
Optional `consentText` and `onOpenTerms` let the host app supply its actual consent
wording and open its own policy screen. Consent continue waits for the session
audit write to succeed.

To inspect screens without identity data or a backend, run the example and tap
**Preview SDK screens**, or mount:

```dart
const SecureIdentityDesignPreview(appearance: appearance)
```

The gallery reuses production presentation widgets, supports English/Arabic and
passport/national ID examples, and never opens a camera, uploads images, returns
verification results, or bypasses authentication. Preview camera scenes are
illustrations only. Live camera/liveness must still be checked on Android/iOS
devices; widget tests are not a substitute for device validation.

For a simpler backend integration, use the
[VEYRA Server SDK](../secure-identity-server/README.md).
`veyra.sessions.createMobile(...)` returns the temporary native launch data,
and `veyra.sessions.getDecision(savedBinding)` checks the authoritative decision
with server credentials. Flutter handles capture and submission internally;
never embed the server SDK or client secret in the mobile app.

## Two-sided Sudanese national ID

Create the native session on your trusted backend with
`documentType: "sudanese_national_id"`. The returned server session determines
the capture sequence: **front → back → selfie**. No client credentials belong
in Flutter. The existing passport sequence remains the default.

The controller uploads each ID side with its own source-bound camera frames,
uses a separate back-side upload grant, and refuses submission when the back is
missing. Both sides are processed together rather than starting extraction
after the front alone. Capture-kind configuration can describe either
`[CaptureKind.passport, CaptureKind.selfie]` or
`[CaptureKind.nationalIdFront, CaptureKind.nationalIdBack, CaptureKind.selfie]`;
the authenticated server session remains authoritative.

Rebuild your host application with this source update. No SDK package has been
published automatically. Real-device camera and OCR performance must be
validated on your supported Android/iOS devices; host-side analysis and tests
are not evidence of physical-device accuracy.

## Screen capture protection

Capture protection defaults to **Normal**. Clients can select a mode when starting
verification:

```dart
final result = await SecureIdentity.start(
  context: context,
  sessionToken: sessionToken,
  apiBaseUrl: apiBaseUrl,
  captureProtection: CaptureProtectionMode.normal,
  onCaptureProtection: (status) {
    // Inspect mode, platform, supported, active, and reason.
  },
);
```

| Mode | Behaviour |
|---|---|
| `disabled` | Do not apply SDK capture controls. |
| `normal` (default) | Apply available platform controls; continue if unsupported or unavailable. |
| `restricted` | Start only on supported native Android after a successful native protection acknowledgement; otherwise show a localized error without starting the session. |

Native Android uses `FLAG_SECURE` through the platform plugin to protect the
window from normal screenshots, recording, and screen sharing. iOS has partial
protection: native screenshot protection and app-switcher blur are requested,
and verification content is hidden when active recording is detected. Detection
is not instantaneous or a guarantee against all screenshots, so iOS does not
qualify for Restricted mode. Browser Web SDKs likewise do not qualify.

The legacy `screenshotProtectionEnabled: false` still opts out when no explicit
mode is supplied. An explicit `captureProtection` takes precedence over that
legacy boolean. Direct `SecureIdentityConfiguration` users have the same options.
Protection is awaited before verification starts and is cleaned up on exit.

These are privacy controls, not biometric evidence or an approval rule. Normal
mode does not reject a KYC case when protection is unavailable. No mode promises
protection on rooted/compromised devices or against an external camera. Validate
screenshots, device recording, meeting sharing, and host-window cleanup on actual
supported Android/iOS devices before shipping a client app.

### Document-camera screening in 1.0.15

Passport capture now collects a frontal view and two guided tilted views before
the applicant confirms the selected image. All three views accompany the
document grant; the first must exactly match the selected upload. The updated
API screens them in the existing extraction request for suspected screen/photo
replay, printed copies and inconsistent views. No visible copy signs is **not
proof of an original passport**.

Deploy the updated API and apply `0008_document_presentation.sql` before using
this source version. Two extra image inputs increase extraction-token usage,
but no separate paid screening request is made. Existing releases/ZIPs and
installed apps are not updated automatically. Native/Live approval policy is
unchanged. See the repository's `docs/document-presentation.md`.

Native Flutter KYC flow. It does **not** use a WebView or the existing Web SDK.
The host application receives a short-lived session token from its own server;
this package never accepts, stores, or embeds a server API secret.

Passport capture uses a landscape information-page guide. Camera frames stay
on-device until all document edges are visible, the page is sharp and free of
excessive glare, the MRZ is detected, and the image is steady across several
frames. The user reviews the cropped framed region before upload. Selfies submit
directly after capture; successful guided liveness and manual fallback do not add
an additional confirmation screen.

## Usage

```dart
final result = await SecureIdentity.start(
  context: context,
  sessionToken: temporaryTokenFromYourBackend,
  apiBaseUrl: 'https://identity.example.com/api',
  locale: SecureIdentityLocale.en, // or .ar (RTL)
  // Guided native liveness is enabled by default. Set true only to skip it.
  disableLiveness: false,
  // Defaults to false. Set true to show the applicant-safe result summary.
  showResultSummary: false,
  // Defaults to false. Set true to show visual guidance screens before camera capture.
  showHelpScreens: false,
  appearance: const SecureIdentityAppearance(
    themeMode: SecureIdentityThemeMode.dark,
    backgroundColor: ColorValue(0xff0b1424),
    textColor: ColorValue(0xfff8fafc),
  ),
);
```

The transport follows the mobile API contract under `/api/v1/mobile/sessions`:
`configuration`, `uploads` (upload grant), direct JPEG `PUT` to the grant URL,
automatic `submit` after the accepted selfie with `documentGrantId` and
`selfieGrantId`, `status` polling, and
`cancel`. Consent is not sent by this SDK: the backend requires consent
attestation when the trusted server creates the mobile session. Upload
responses are read from their nested `data` object. Upload URLs and grants are
never logged.

Session creation must happen on your trusted server using its client
credential, idempotency key, platform/app binding, nonce, and consent. The
server returns the nested `data.sessionToken`; pass that short-lived token to
Flutter. Never create sessions with a client secret in the app.

Example trusted-server request to the platform:

```http
POST /api/v1/mobile/sessions
X-Client-Key: <server-side key>
X-Client-Secret: <server-side secret>
Idempotency-Key: <new unique value>
Content-Type: application/json

{
  "platform": "android",
  "appId": "com.example.myapp",
  "nonce": "a-unique-random-value-at-least-16-characters",
  "customerReference": "your-user-or-order-reference",
  "consent": {
    "accepted": true,
    "policyVersion": "v1"
  }
}
```

Return only `data.sessionToken` from your server to the authenticated mobile
app. If your server retries with the same idempotency key, it must retain the
original token because the platform never returns that token twice.

The package and bundle identifiers are validated session metadata in this MVP;
they are not cryptographic device attestation. Add Play Integrity and Apple App
Attest before treating them as proof that a request came from an untampered
official application.

## Native setup

### Install from a local checkout

Put the SDK beside your Flutter application:

```text
projects/
  secure-identity-flutter/
  my-test-app/
```

Add it to `my-test-app/pubspec.yaml`:

```yaml
dependencies:
  secure_identity_flutter:
    path: ../secure-identity-flutter
```

For FlutterFlow or another computer, push the SDK directory to a Git repository:

```yaml
dependencies:
  secure_identity_flutter:
    git:
      url: https://github.com/your-company/secure-identity-flutter.git
      ref: v0.1.0
```

### Android

Add the camera permission to
`android/app/src/main/AndroidManifest.xml`, directly inside `<manifest>`:

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-feature android:name="android.hardware.camera" android:required="true" />
```

The native face detector requires Android `minSdkVersion` 21 or newer.

The SDK uses Latin-only ML Kit text recognition. The upstream Flutter plugin also
references optional Chinese, Devanagari, Japanese, and Korean option classes.
If R8 reports those classes as missing, either keep release minification disabled
or add the generated `missing_rules.txt` entries to the host application's
ProGuard rules. Do not add unused language recognizer dependencies merely to
satisfy R8.

### iOS

Add this to `ios/Runner/Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>We use the camera to capture your passport and selfie for identity verification.</string>
```

The native face detector requires an iOS deployment target of 15.5 or newer.

The flow requests permission only when capture starts, pauses and recreates the
camera around application lifecycle changes, disables audio, and uploads JPEG
bytes only. Selfies use a native on-device guided challenge (align, turn left,
turn right, blink) before capture. `disableLiveness` defaults to `false`; when
set to `true`, the challenge is skipped and an ordinary selfie can be captured.

## FlutterFlow custom action

Create a custom action accepting `BuildContext context` and `String sessionToken`.
Add this package as a path/git dependency in the FlutterFlow project's
`pubspec.yaml`, then use:

```dart
import 'dart:convert';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

Future<String> secureIdentity(BuildContext context, String sessionToken) async {
  final result = await SecureIdentity.start(
    context: context,
    sessionToken: sessionToken,
    apiBaseUrl: 'https://identity.example.com/api',
  );
  return jsonEncode(result?.toJson() ?? {'status': 'dismissed'});
}
```

Pass only the temporary token returned by a trusted backend action. Never
place an API key, client secret, or database credential in FlutterFlow.

## Test from a laptop app

After adding the path or Git dependency, run:

```bash
flutter pub get
flutter test
flutter run \
  --dart-define=SESSION_TOKEN='<temporary mobile session token>' \
  --dart-define=API_BASE_URL='https://your-domain.example/api'
```

Use an Android or iOS physical device for the real camera flow. The simulator
is useful for layout and API error states but is not sufficient for passport
or selfie capture validation.