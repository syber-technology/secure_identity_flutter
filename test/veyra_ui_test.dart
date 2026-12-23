import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  final theme = VeyraTheme.fromAppearance(const SecureIdentityAppearance());
  testWidgets('rejection shows the server expiry reason in the Figma description', (tester) async {
    await tester.pumpWidget(host(VeyraResultScreen(
      theme: theme, outcome: VeyraOutcome.rejected,
      rejectionReason: veyraResultRejectionReason({
        'summary': {'rejectionReason': 'expired_document'}
      }), onDone: () {},
    )));
    expect(find.text('Your document has expired. Please use a valid, unexpired document.'), findsOneWidget);
    expect(find.text('Session expired'), findsNothing);
    final ar = VeyraTheme.fromAppearance(const SecureIdentityAppearance(), locale: SecureIdentityLocale.ar);
    await tester.pumpWidget(host(VeyraResultScreen(
      theme: ar, outcome: VeyraOutcome.rejected,
      rejectionReason: 'expired_document', onDone: () {},
    )));
    expect(find.text('انتهت صلاحية وثيقتك. يرجى استخدام وثيقة سارية المفعول.'), findsOneWidget);
  });

  testWidgets('session expiry and approved results never display document rejection', (tester) async {
    for (final outcome in [VeyraOutcome.expired, VeyraOutcome.approved, VeyraOutcome.pending]) {
      await tester.pumpWidget(host(VeyraResultScreen(
        theme: theme, outcome: outcome,
        rejectionReason: 'expired_document', onDone: () {},
      )));
      expect(find.text('Your document has expired. Please use a valid, unexpired document.'), findsNothing);
    }
    expect(veyraRejectionDescription(theme, 'internal reviewer notes'), isNull);
    expect(veyraResultRejectionReason({'rejectionReason': 'expired_document'}), isNull);
  });

  test('outside blur excludes the exact selfie oval', () {
    const size = Size(390, 780);
    final frame = faceFrameForSize(size);
    final mask = const VeyraOutsideFaceClipper().getClip(size);
    expect(frame.height, greaterThan(frame.width));
    expect(mask.contains(frame.center), isFalse);
    expect(mask.contains(const Offset(1, 1)), isTrue);
    expect(mask.contains(Offset(frame.left - 1, frame.center.dy)), isTrue);
  });
  test('pending review and rejected map to distinct outcomes', () {
    expect(
        veyraOutcomeFor(VerificationStatus.completed), VeyraOutcome.approved);
    expect(veyraOutcomeFor(VerificationStatus.pendingReview),
        VeyraOutcome.pending);
    expect(veyraOutcomeFor(VerificationStatus.rejected), VeyraOutcome.rejected);
    expect(veyraOutcomeFor(VerificationStatus.failed), VeyraOutcome.failed);
    expect(veyraOutcomeFor(VerificationStatus.canceled), VeyraOutcome.canceled);
    expect(veyraOutcomeFor(VerificationStatus.expired), VeyraOutcome.expired);
    expect(veyraOutcomeFor(VerificationStatus.processing), isNull);
  });

  testWidgets('pending screen is not presented as verified', (tester) async {
    await tester.pumpWidget(host(VeyraResultScreen(
        theme: theme,
        outcome: VeyraOutcome.pending,
        reference: 'REF-1',
        onDone: () {})));
    expect(find.text('You are verified'), findsNothing);
    expect(find.textContaining('reviewing'), findsOneWidget);
    expect(find.text('REF-1'), findsOneWidget);
    await tester.pumpWidget(host(VeyraResultScreen(
        theme: theme, outcome: VeyraOutcome.rejected, onDone: () {})));
    expect(find.text('Verification not approved'), findsOneWidget);
  });

  test('custom primary and secondary are honored; secondary falls back', () {
    final custom = VeyraTheme.fromAppearance(const SecureIdentityAppearance(
      primaryColor: ColorValue(0xff1a4fd6),
      secondaryColor: ColorValue(0xffd61a7f),
      backgroundColor: ColorValue(0xfff7f3ea),
      textColor: ColorValue(0xff1b1b1b),
    ));
    expect(custom.primary, const Color(0xff1a4fd6));
    expect(custom.secondary, const Color(0xffd61a7f));
    expect(veyraContrast(custom.onPrimary, custom.primary),
        greaterThanOrEqualTo(4.5));
    expect(veyraContrast(custom.foreground, custom.background),
        greaterThanOrEqualTo(4.5));
    expect(theme.secondary, veyraDerivedSecondary(theme.primary));
    // Default green primary gets dark button text for contrast.
    expect(veyraContrast(theme.onPrimary, theme.primary),
        greaterThanOrEqualTo(4.5));
  });

  testWidgets('consent requires agreement and awaits onAgree', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
        host(VeyraConsentScreen(theme: theme, onAgree: () async => calls++)));
    await tester.tap(find.text('Agree and continue'));
    expect(calls, 0);
    await tester.tap(find.text('I agree to this identity check'));
    await tester.pump();
    await tester.tap(find.text('Agree and continue'));
    expect(calls, 1);
    expect(find.text('Read full terms'), findsNothing);
    var opened = 0;
    await tester.pumpWidget(host(VeyraConsentScreen(
        theme: theme,
        onAgree: () async {},
        consentText: 'Client wording',
        onOpenTerms: () => opened++)));
    expect(find.text('Client wording'), findsOneWidget);
    await tester.tap(find.text('Read full terms'));
    expect(opened, 1);
  });

  testWidgets('Arabic screens render right-to-left', (tester) async {
    final ar = VeyraTheme.fromAppearance(const SecureIdentityAppearance(),
        locale: SecureIdentityLocale.ar);
    await tester.pumpWidget(host(VeyraWelcomeScreen(
        theme: ar,
        documentType: SecureIdentityDocumentType.sudaneseNationalId,
        onStart: () {})));
    expect(find.text('تحقق من هويتك'), findsOneWidget);
    final dir = tester.widget<Directionality>(find
        .ancestor(
            of: find.text('تحقق من هويتك'),
            matching: find.byType(Directionality))
        .first);
    expect(dir.textDirection, TextDirection.rtl);
  });

  test('custom fontFamily propagates through VeyraTheme and camera theme', () {
    const appearance = SecureIdentityAppearance(
      companyName: 'Bank Demo',
      fontFamily: 'DIN Next LT Arabic',
    );
    final t = VeyraTheme.fromAppearance(appearance, locale: SecureIdentityLocale.ar);
    final cam = VeyraTheme.camera(appearance, locale: SecureIdentityLocale.ar);
    expect(t.fontFamily, 'DIN Next LT Arabic');
    expect(t.title.fontFamily, 'DIN Next LT Arabic');
    expect(t.body.fontFamily, 'DIN Next LT Arabic');
    expect(t.button.fontFamily, 'DIN Next LT Arabic');
    expect(cam.fontFamily, 'DIN Next LT Arabic');
  });

  testWidgets('document status chips render In frame, No glare, Sharp/Focusing in EN and AR', (tester) async {
    await tester.pumpWidget(host(VeyraDocumentStatusChips(
      theme: theme,
      inFrame: true,
      noGlare: true,
      sharp: false,
    )));
    expect(find.text('In frame'), findsOneWidget);
    expect(find.text('No glare'), findsOneWidget);
    expect(find.text('Focusing'), findsOneWidget);

    final ar = VeyraTheme.fromAppearance(const SecureIdentityAppearance(),
        locale: SecureIdentityLocale.ar);
    await tester.pumpWidget(host(VeyraDocumentStatusChips(
      theme: ar,
      inFrame: true,
      noGlare: true,
      sharp: true,
    )));
    expect(find.text('داخل الإطار'), findsOneWidget);
    expect(find.text('بدون وهج'), findsOneWidget);
    expect(find.text('واضح'), findsOneWidget);
  });

  testWidgets('design preview renders without tokens and omits post-capture review', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    await tester
        .pumpWidget(const MaterialApp(home: SecureIdentityDesignPreview()));
    expect(find.text('Verify your identity'), findsOneWidget);
    expect(find.byType(VeyraReviewScreen), findsNothing);
    await tester.binding.setSurfaceSize(null);
  });
}
