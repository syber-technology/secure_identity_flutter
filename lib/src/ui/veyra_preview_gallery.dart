import 'package:flutter/material.dart';
import '../models.dart';
import '../widgets.dart' show documentFrameForSize, faceFrameForSize;
import 'veyra_capture_chrome.dart';
import 'veyra_screens.dart';
import 'veyra_theme.dart';

/// Visual-only gallery of every SDK screen rendered with synthetic states.
///
/// Uses the production shared widgets. It never opens the camera, contacts
/// the API, or produces a [SecureIdentityResult]; buttons only change pages.
class SecureIdentityDesignPreview extends StatefulWidget {
  final SecureIdentityAppearance appearance;
  final SecureIdentityLocale initialLocale;
  final SecureIdentityDocumentType initialDocumentType;
  const SecureIdentityDesignPreview({
    super.key,
    this.appearance = const SecureIdentityAppearance(),
    this.initialLocale = SecureIdentityLocale.en,
    this.initialDocumentType = SecureIdentityDocumentType.sudanesePassport,
  });

  @override
  State<SecureIdentityDesignPreview> createState() =>
      _SecureIdentityDesignPreviewState();
}

class _SecureIdentityDesignPreviewState
    extends State<SecureIdentityDesignPreview> {
  late SecureIdentityLocale locale = widget.initialLocale;
  late SecureIdentityDocumentType documentType = widget.initialDocumentType;
  final controller = PageController();
  int index = 0;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _next() => controller.nextPage(
      duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final theme = VeyraTheme.fromAppearance(widget.appearance, locale: locale);
    final camTheme = VeyraTheme.camera(widget.appearance, locale: locale);
    final nationalId =
        documentType == SecureIdentityDocumentType.sudaneseNationalId;
    final screens = <(String, Widget)>[
      (
        'Welcome',
        VeyraWelcomeScreen(
            theme: theme,
            documentType: documentType,
            onStart: _next,
            onCancel: () {})
      ),
      (
        'Consent',
        VeyraConsentScreen(
            theme: theme, onAgree: () async => _next(), onDecline: () {})
      ),
      (
        'Consent error',
        VeyraConsentScreen(
            theme: theme,
            onAgree: () async {},
            error: theme.t(
                'We could not record your consent. Check your connection and try again.',
                'تعذر تسجيل موافقتك. تحقق من اتصالك وحاول مرة أخرى.'))
      ),
      (
        'Camera permission',
        VeyraPermissionScreen(theme: theme, onAllow: _next, onNotNow: () {})
      ),
      (
        'Permission denied',
        VeyraPermissionScreen(
            theme: theme,
            denied: true,
            onAllow: () {},
            onOpenSettings: () {},
            onNotNow: () {})
      ),
      if (nationalId) ...[
        (
          'ID front camera',
          _SyntheticCamera(theme: camTheme, kind: CaptureKind.nationalIdFront)
        ),
        (
          'ID back camera',
          _SyntheticCamera(theme: camTheme, kind: CaptureKind.nationalIdBack)
        ),
      ] else
        (
          'Passport camera',
          _SyntheticCamera(theme: camTheme, kind: CaptureKind.passport)
        ),
      (
        'Face check',
        _SyntheticCamera(theme: camTheme, kind: CaptureKind.selfie)
      ),
      (
        'Processing',
        VeyraProcessingScreen(theme: theme, processingStage: 'face_matching')
      ),
      (
        'Approved',
        VeyraResultScreen(
          theme: theme,
          outcome: VeyraOutcome.approved,
          details: [
            VeyraDetail(theme.t('Document', 'الوثيقة'),
                veyraDocumentName(theme, documentType)),
          ],
          onDone: () {},
        )
      ),
      (
        'Pending review',
        VeyraResultScreen(
            theme: theme,
            outcome: VeyraOutcome.pending,
            reference: 'PREVIEW-REFERENCE',
            onDone: () {})
      ),
      (
        'Expired document rejected',
        VeyraResultScreen(
            theme: theme,
            outcome: VeyraOutcome.rejected,
            rejectionReason: 'expired_document',
            onDone: () {})
      ),
      (
        'Rejected',
        VeyraResultScreen(
            theme: theme, outcome: VeyraOutcome.rejected, onDone: () {})
      ),
      (
        'Failed',
        VeyraResultScreen(
            theme: theme, outcome: VeyraOutcome.failed, onDone: () {})
      ),
      (
        'Canceled',
        VeyraResultScreen(
            theme: theme, outcome: VeyraOutcome.canceled, onDone: () {})
      ),
      (
        'Expired',
        VeyraResultScreen(
            theme: theme, outcome: VeyraOutcome.expired, onDone: () {})
      ),
      (
        'Document retry',
        VeyraRetryScreen(
            theme: theme,
            kind: VeyraRetryKind.document,
            onRetry: () {},
            onSecondary: () {})
      ),
      (
        'Face check retry',
        VeyraRetryScreen(
            theme: theme,
            kind: VeyraRetryKind.liveness,
            onRetry: () {},
            onSecondary: () {})
      ),
      ('Loading', VeyraLoadingScreen(theme: theme)),
    ];
    final safeIndex = index.clamp(0, screens.length - 1);
    return Scaffold(
      backgroundColor: theme.background,
      appBar: AppBar(
        backgroundColor: theme.surface,
        foregroundColor: theme.foreground,
        title: Text(
            '${safeIndex + 1}/${screens.length}  ${screens[safeIndex].$1}',
            style: const TextStyle(fontSize: 16)),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.foreground),
            onPressed: () => setState(() => locale =
                locale == SecureIdentityLocale.en
                    ? SecureIdentityLocale.ar
                    : SecureIdentityLocale.en),
            child: Text(locale == SecureIdentityLocale.en ? 'AR' : 'EN'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.foreground),
            onPressed: () => setState(() {
              documentType = nationalId
                  ? SecureIdentityDocumentType.sudanesePassport
                  : SecureIdentityDocumentType.sudaneseNationalId;
              index = 0;
              controller.jumpToPage(0);
            }),
            child: Text(nationalId ? 'Passport' : 'National ID'),
          ),
        ],
      ),
      body: PageView(
        controller: controller,
        onPageChanged: (i) => setState(() => index = i),
        children: [for (final s in screens) s.$2],
      ),
    );
  }
}

/// Synthetic stand-in for the camera feed; preview only.
class _SyntheticCamera extends StatelessWidget {
  final VeyraTheme theme;
  final CaptureKind kind;
  const _SyntheticCamera({required this.theme, required this.kind});

  @override
  Widget build(BuildContext context) {
    const mask = Color(0x99050709);
    final title = switch (kind) {
      CaptureKind.nationalIdFront =>
        theme.t('ID Scanning \u00b7 Front', 'مسح الهوية \u00b7 الوجه الأمامي'),
      CaptureKind.nationalIdBack =>
        theme.t('ID Scanning \u00b7 Back', 'مسح الهوية \u00b7 الوجه الخلفي'),
      CaptureKind.passport => theme.t('Passport Scanning', 'مسح جواز السفر'),
      _ => theme.t('Face check', 'فحص الوجه'),
    };
    return Directionality(
      textDirection: theme.direction,
      child: LayoutBuilder(builder: (context, c) {
        final size = c.biggest;
        final doc = kind.isDocument;
        final frame =
            doc ? documentFrameForSize(size, kind) : faceFrameForSize(size);
        return Stack(children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xff4a3220), Color(0xff1e150d)],
                ),
              ),
            ),
          ),
          if (doc)
            Positioned.fromRect(
                rect: frame.deflate(8),
                child: _SyntheticDocument(theme: theme)),
          if (!doc)
            const Positioned.fill(child: VeyraSelfieBackdropBlur()),
          Positioned.fill(
            child: CustomPaint(
              painter: doc
                  ? VeyraDocumentGuidePainter(
                      kind: kind,
                      accepted: false,
                      progress: 0,
                      primaryColor: theme.primary,
                      maskColor: mask,
                      guideColor: theme.foreground,
                      borderRadius: theme.radius)
                  : VeyraFaceGuidePainter(
                      accepted: false,
                      progress: .2,
                      primaryColor: theme.primary,
                      maskColor: mask,
                      guideColor: theme.foreground),
            ),
          ),
          Positioned(
              top: 24,
              left: 20,
              right: 20,
              child: VeyraCameraTitle(text: title, color: theme.foreground)),
          Positioned(
            top: frame.bottom + (doc ? 52 : 28),
            left: 20,
            right: 20,
            child: Center(
              child: doc
                  ? VeyraHintPill(
                      theme: theme,
                      text: kind == CaptureKind.nationalIdBack
                          ? theme.t(
                              'Now scan the back', 'امسح الآن الوجه الخلفي')
                          : theme.t('Place the document inside the frame',
                              'ضع الوثيقة داخل الإطار'))
                  : VeyraLivenessPrompt(
                      theme: theme,
                      instruction: theme.t('Blink once', 'ارمش مرة واحدة'),
                      step: 4),
            ),
          ),
          if (doc)
            Positioned(
              bottom: 32,
              left: 0,
              right: 0,
              child: Center(
                child: VeyraShutterButton(
                    theme: theme,
                    onPressed: () {},
                    semanticLabel: theme.t('Capture', 'التقاط')),
              ),
            ),
        ]);
      }),
    );
  }
}

class _SyntheticDocument extends StatelessWidget {
  final VeyraTheme theme;
  const _SyntheticDocument({required this.theme});

  @override
  Widget build(BuildContext context) {
    const card = Color(0xffe8e4d8);
    const ink = Color(0xffbdb7a6);
    return ColoredBox(
      color: const Color(0xff3a2818),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: .7,
          heightFactor: .66,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: card, borderRadius: BorderRadius.circular(8)),
            child: Column(children: [
              Expanded(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: Container(color: ink)),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 5,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(height: 8, color: ink),
                              const SizedBox(height: 10),
                              FractionallySizedBox(
                                  widthFactor: .7,
                                  child: Container(height: 8, color: ink)),
                            ]),
                      ),
                    ]),
              ),
              const SizedBox(height: 10),
              Container(height: 16, color: ink),
            ]),
          ),
        ),
      ),
    );
  }
}
