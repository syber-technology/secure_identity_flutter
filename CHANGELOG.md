# Changelog

## 1.3.2

- A blink counts only when the eyes are clearly closed and the face is forward.
- More pictures are taken while waiting for the blink, at a higher resolution.

## 1.3.1

- The camera stays visible while a document is being scanned. It was covered
  after the first picture, so people moved the phone away and screening was
  inconclusive.
- Shorter guidance, and "Done" once the phone can be moved.

## 1.3.0

- Guided liveness: frames are sent upright and unmirrored, recorded across the
  whole check, and end with the face looking straight ahead, as the server
  requires.
- Head turns and blinks are no longer missed while a frame is being compressed.
- Blink detection adapts to how open the person's eyes are.
- iOS: head turns are measured from face landmarks.
- Shows a clear message when the national number is incomplete.

## 1.2.0

- Reports the SDK version correctly (earlier releases always reported 1.0.17).
- Sends device make, model, operating system version and host app version, so
  they can be shown on the verification case.

## 1.1.2

- "In frame" now turns green from the position of the text inside the on-screen
  guide, without waiting for the machine-readable lines.
- Passport code lines are recognized even when the phone drops or misreads `<`
  filler characters.
- A "Reading the code lines" hint shows while the page is framed but not yet read.

## 1.1.1

- Removed the `screen_protector` third-party dependency completely (resolving
  AGP 9.1 / `android.builtInKotlin=false` build failures in FlutterFlow and
  other host apps).
- Implemented native capture protection directly inside
  `SecureIdentityFlutterPlugin`:
  - **Android**: `WindowManager.LayoutParams.FLAG_SECURE` via `ActivityAware`
    plus `DisplayManager` active secondary/virtual display recording detection.
  - **iOS**: `UIScreen.main.isCaptured` detection, secure-layer screenshot
    shielding, and app-switcher / screen-capture blur overlay.

## 1.1.0

- Dropped `google_mlkit_face_detection` and `google_mlkit_text_recognition` from
  `pubspec.yaml` and converted `secure_identity_flutter` into a native Flutter
  plugin:
  - **iOS (iOS 13.0+)**: Uses Apple's built-in `Vision.framework`
    (`VNDetectFaceLandmarksRequest` + `VNRecognizeTextRequest`) with **zero
    third-party CocoaPods**, removing the iOS 15.5+ requirement, eliminating
    pod conflicts with QR scanners/Uqudo, and reducing iOS app size.
  - **Android (API 21+)**: Uses Google ML Kit (`face-detection:16.1.7` and
    `text-recognition:16.0.1`) directly via `android/build.gradle`.

## 1.0.19

- Moved liveness JPEG frame compression off the UI thread using `Isolate.run`
  so camera preview stays smooth on budget Android devices during guided
  head-turn and blink capture.

## 1.0.18

- Switched liveness frame encoding from PNG to a zero-dependency pure-Dart
  Baseline JPEG encoder (quality 75, ~6–10 KB/frame vs ~85–120 KB PNG),
  cutting liveness upload payloads ~10x for slower mobile networks without
  adding any new pub dependencies or native code.
- Fixed remaining `fontFamily` gaps on filled primary buttons
  (`_brandedButtonStyle`) and the `"Cancel verification?"` dialog by applying
  `appearance.fontFamily` across `textTheme`, `primaryTextTheme`, button text
  styles, and the dialog `Theme`.
- Confirmed server-side policy: a selfie uploaded without valid signed
  multi-frame liveness capture is never auto-approved and is always routed to
  manual review (or rejected if document/biometric checks fail).

## 1.0.17

- Added server-side multi-frame liveness support: requests a signed one-use
  challenge from `POST /v1/mobile/sessions/liveness/challenge`, follows the
  server-issued randomized step order (`left`, `right`, `blink`), samples
  compact PNG frames via `dart:ui` (zero new dependencies), and uploads them
  with the selfie grant for server-side PAD and identity-continuity checks.
- Fixed `fontFamily` inheritance on secondary/quiet buttons and camera status
  pills/chips so custom fonts (such as `DIN Next LT Arabic`) apply uniformly.
- Corrected `apiBaseUrl` in `FLUTTER_INTEGRATION_GUIDE.md` to include `/api`
  (`https://veyra.sybertechnology.com/api`) and documented `iOS 15.5+` for ML Kit.

## 1.0.16

- Adopted Option C light-first white design across all SDK screens, dynamic
  per-client branding (`companyName`), 3-step progress bar, green aligned
  document frame corners, 3 live document readiness chips (`In frame`,
  `No glare`, `Sharp / Focusing`), directional oval turn arrow, move chips,
  5-stage processing checklist, and copyable Reference ID result cards.
- Added optional `fontFamily` parameter to `SecureIdentityAppearance`.

## 1.0.15

- Added guided three-view passport capture with English/Arabic tilt instructions.
- Bound all views to the selected document upload for server-side screen/photo/
  printed-copy screening inside the existing extraction request.
- Added upload validation and tests; no server credentials are embedded.
- Requires the updated API and document-presentation migration. This does not
  enable native/Live automatic approval or certify document originality.

## 1.0.14

- Added a sandbox-only expired-document scenario control to the demo setup
  screen while keeping Live verification policy server-controlled.

## 1.0.13

- Expanded the demo setup screen into an interactive SDK scenario tester for
  liveness, cancellation, result presentation, capture engine, polling,
  appearance, language, guidance, and screenshot protection.

## 1.0.12

- Moved verification controls to the demo session setup screen instead of
  repeating them inside the applicant verification flow.

## 1.0.11

- Fixed rejected verifications remaining indefinitely on the processing screen.
- Added live top-to-bottom processing checkpoints driven by backend stages.
- Made face tracking tolerant of brief detector loss during normal blinks and
  widened alignment tolerance after the initial centered-face step.
- Return the specific failed policy check as the applicant-visible rejection
  reason.

## 1.0.10

- Corrected normal-room-light false positives in selfie backlight detection.
- Rebuilt guided-liveness restart to clear stale camera streams, detectors, and
  lighting state before opening a new session.
- Added bilingual verification-cancel confirmation for system back navigation.
- Added screenshot and screen-recording protection, enabled by default with an
  explicit SDK opt-out.
- Added a bilingual first-screen summary of effective verification settings.
- Added server-authoritative expired-document and minimum-age policies and clear
  Successful, Rejected, Pending review, and Expired outcomes.

## 1.0.9

- Added a three-frame exposure gate that blocks guided liveness under strong
  backlight, deep face shadow, or clipped facial highlights.
- Evaluated lighting and liveness alignment concurrently to reduce capture time.
- Reduced selfie stream resolution while preserving very-high-resolution
  passport capture.
- Kept normal passport color, saturation, print texture, and age separate from
  face-match quality scoring.

## 1.0.8

- Reused in-flight passport extraction during final mobile processing instead
  of risking a duplicate AI extraction after submission.
- Reduced the default status polling interval from three seconds to one second.
- Added live passport-analysis, biometric-comparison, and finalization messages
  so applicants can see meaningful progress after selfie capture.
- Added backend stage-duration and failure logging for mobile verification.

## 1.0.7

- Restored frame-accurate passport cropping so review and upload contain the
  passport region rather than the complete camera photograph.
- Made the passport review fill its frame without black side bars.
- Added subtle portrait, document-field, and MRZ guides to distinguish the
  passport capture area from a generic camera rectangle.
- Kept the manual shutter independent of document-analysis results.

## 1.0.6

- Made manual passport capture available immediately when the camera opens.
- Removed glare, sharpness, framing, and MRZ analysis from the manual shutter's
  enabled state; those signals now provide guidance and automatic capture only.
- Kept the shutter synchronously disabled after the first press to prevent
  duplicate photographs.
- Centered both verification steps in equal-width columns so wrapped labels
  remain visually aligned in English and Arabic.

## 1.0.5

- Fixed dark-mode text by resolving all verification-flow foreground colors
  from the SDK appearance instead of the host app theme.
- Redesigned the opening screen with a stronger shield treatment, concise copy,
  a passport-to-selfie step card, and an accessible outlined cancel action.
- Allowed manual passport capture as soon as glare and sharpness checks pass;
  MRZ recognition remains an automatic-capture signal rather than incorrectly
  disabling the manual shutter.
- Prevented duplicate shutter presses while capture is in progress.
- Removed client-side passport PNG cropping from the shutter path so the camera
  JPEG reaches review faster and retains its original detail.

## 1.0.4

- Disabled passport capture while the current frame has glare, blur, missing
  framing, or an unreadable MRZ.
- Removed the exposure-point adjustment and delay that could darken the camera
  preview immediately before capture.
- Added a clear progress state while producing and cropping the high-resolution
  image.
- Applied accessible foreground colors consistently across dark verification
  screens, controls, icons, and illustrated guidance cards.

## 1.0.3

- Added `showHelpScreens` configuration to conditionally show built-in passport and selfie guidance instructions.
- Modernized all flow copy into concise commercial SDK language.
- Added adaptive contrast to help screen texts and buttons for dark theme legibility.
- Improved automatic passport capture to rely on MRZ framing rather than strict edge detection.
- Simplified the passport camera frame to a single smooth rounded rectangle.
- Maintained strict backward compatibility with 1.0.2 defaults.

## 1.0.2

- Added configurable light and dark capture themes.
- Made passport and selfie masks use the selected SDK appearance.
- Added an explicit guided-liveness restart after manual fallback.
- Continued every captured selfie directly to processing without a review step.
- Improved autofocus/exposure before capture and increased bounded passport detail.
- Accepted positional `PCSDN` MRZ detection during automatic passport capture.
- Constrained passport review content to the middle 70% of the screen.
- Documented Android R8 handling for optional ML Kit language modules.

## 1.0.1

- Added a solid dark camera mask and aligned passport review controls.
- Increased bounded passport and selfie capture detail.
- Continued directly to processing after successful guided selfie liveness.
- Corrected Sudanese `PC` passport MRZ issuer and unused optional-data checks.
- Removed an avoidable JPEG generation from document portrait extraction.

## 1.0.0

- Added the orientation-aware passport capture engine with deterministic
  framing, focus, glare, contrast, MRZ, and stability checks.
- Added `PassportCaptureEngine.legacy` for compatibility with the 0.3.2
  capture behavior.
- Kept guided selfie liveness, secure session uploads, Arabic localization,
  complete contained review previews, and conservative manual-review decisions.

## 0.3.2

- Corrected passport and selfie review presentation so the complete framed
  image remains visible.
- Reduced face-comparison model variation while preserving manual review.
