import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models.dart';
import 'veyra_components.dart';
import 'veyra_theme.dart';

String veyraDocumentName(VeyraTheme theme, SecureIdentityDocumentType type) =>
    type == SecureIdentityDocumentType.sudaneseNationalId
        ? theme.t('National ID card', 'بطاقة الهوية الوطنية')
        : theme.t('Passport', 'جواز السفر');

class VeyraWelcomeScreen extends StatelessWidget {
  final VeyraTheme theme;
  final SecureIdentityDocumentType documentType;
  final VoidCallback onStart;
  final VoidCallback? onCancel;
  const VeyraWelcomeScreen({
    super.key,
    required this.theme,
    required this.documentType,
    required this.onStart,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final nationalId =
        documentType == SecureIdentityDocumentType.sudaneseNationalId;
    final items = [
      nationalId
          ? theme.t('Scan your Sudanese national ID',
              'امسح بطاقتك القومية السودانية')
          : theme.t('Scan your passport or national ID',
              'امسح جواز سفرك أو بطاقتك القومية'),
      theme.t('Follow a quick face check', 'أكمل تحققًا سريعًا من الوجه'),
      theme.t('Complete verification securely', 'أكمل التحقق بأمان'),
    ];
    return VeyraCenteredLayout(
      theme: theme,
      onClose: onCancel,
      emblem: VeyraEmblem(
        theme: theme,
        color: theme.primary,
        size: 72,
        child: Icon(Icons.photo_camera_outlined,
            size: 30, color: theme.foreground),
      ),
      title: theme.t('Verify your identity', 'تحقق من هويتك'),
      message: theme.t(
        'We use your camera to photograph your ID and take a short selfie. This proves the ID is real and belongs to you.',
        'نستخدم الكاميرا لتصوير وثيقة هويتك والتقاط صورة سيلفي قصيرة للتحقق من صحة الوثيقة وملكيتها لك.',
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VeyraSurfaceCard(
            theme: theme,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  theme.t('3 QUICK STEPS · ABOUT 2 MIN',
                      '3 خطوات سريعة · حوالي دقيقتين'),
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .6,
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.tint(theme.primary, .22),
                        ),
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: theme.foreground,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(items[i],
                            style: theme.label
                                .copyWith(fontWeight: FontWeight.w500)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_outlined,
                  size: 16, color: theme.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  theme.t(
                    'Images are encrypted and used only for this check.',
                    'الصور مشفرة وتُستخدم لهذا التحقق فقط.',
                  ),
                  style: theme.body.copyWith(fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        VeyraPrimaryButton(
            theme: theme,
            label: theme.t('Start verification', 'بدء التحقق'),
            onPressed: onStart),
        if (onCancel != null)
          VeyraQuietButton(
              theme: theme,
              label: theme.t('Cancel', 'إلغاء'),
              onPressed: onCancel),
      ],
    );
  }
}

/// Consent screen. [onAgree] must persist consent server-side; the screen
/// shows a busy state while it runs and [error] when it fails.
class VeyraConsentScreen extends StatefulWidget {
  final VeyraTheme theme;
  final Future<void> Function()? onAgree;
  final VoidCallback? onDecline;
  final bool busy;
  final String? error;
  final String? consentText;
  final VoidCallback? onOpenTerms;
  const VeyraConsentScreen({
    super.key,
    required this.theme,
    required this.onAgree,
    this.onDecline,
    this.busy = false,
    this.error,
    this.consentText,
    this.onOpenTerms,
  });

  @override
  State<VeyraConsentScreen> createState() => _VeyraConsentScreenState();
}

class _VeyraConsentScreenState extends State<VeyraConsentScreen> {
  bool agreed = false;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final text = widget.consentText?.trim();
    return VeyraGuidedLayout(
      theme: theme,
      onClose: widget.busy ? null : widget.onDecline,
      title: theme.t('How we protect your data', 'كيف نحمي بياناتك'),
      subtitle: theme.t('Please review before continuing.',
          'يرجى المراجعة قبل المتابعة.'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VeyraSurfaceCard(
            theme: theme,
            padding: const EdgeInsets.all(16),
            child: Text(
              text != null && text.isNotEmpty
                  ? text
                  : theme.t(
                      'To verify your identity, we will capture images of your identity document and your face and send them securely to the organisation that requested this check.',
                      'للتحقق من هويتك، سنلتقط صوراً لوثيقة هويتك ولوجهك ونرسلها بشكل آمن إلى الجهة التي طلبت هذا التحقق.'),
              style: theme.body,
            ),
          ),
          const SizedBox(height: 16),
          MergeSemantics(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap:
                  widget.busy ? null : () => setState(() => agreed = !agreed),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ConsentBox(theme: theme, checked: agreed),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        theme.t('I agree to this identity check',
                            'أوافق على هذا التحقق من الهوية'),
                        style:
                            theme.label.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.onOpenTerms != null) ...[
            const SizedBox(height: 6),
            Center(
              child: VeyraQuietButton(
                theme: theme,
                label: theme.t('Read full terms', 'اقرأ الشروط الكاملة'),
                onPressed: widget.onOpenTerms,
              ),
            ),
          ],
          if (widget.error != null) ...[
            const SizedBox(height: 10),
            VeyraInlineNotice(theme: theme, message: widget.error!),
          ],
        ],
      ),
      actions: [
        VeyraPrimaryButton(
          theme: theme,
          busy: widget.busy,
          label: theme.t('Agree and continue', 'موافقة ومتابعة'),
          onPressed:
              agreed && widget.onAgree != null ? () => widget.onAgree!() : null,
        ),
        if (widget.onDecline != null)
          VeyraQuietButton(
              theme: theme,
              label: theme.t('Cancel', 'إلغاء'),
              onPressed: widget.busy ? null : widget.onDecline),
      ],
    );
  }
}

class _ConsentBox extends StatelessWidget {
  final VeyraTheme theme;
  final bool checked;
  const _ConsentBox({required this.theme, required this.checked});

  @override
  Widget build(BuildContext context) => Semantics(
        checked: checked,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: checked ? theme.primary : theme.background,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
                color: checked
                    ? theme.primary
                    : theme.muted.withValues(alpha: .6),
                width: 1.8),
          ),
          child: checked
              ? Icon(Icons.check_rounded, size: 16, color: theme.onPrimary)
              : null,
        ),
      );
}

/// Option C Screen 1: Camera permission explanation before OS prompt.
class VeyraPermissionScreen extends StatelessWidget {
  final VeyraTheme theme;
  final bool denied;
  final VoidCallback onAllow;
  final VoidCallback? onNotNow;
  final VoidCallback? onOpenSettings;
  const VeyraPermissionScreen({
    super.key,
    required this.theme,
    required this.onAllow,
    this.denied = false,
    this.onNotNow,
    this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    return VeyraCenteredLayout(
      theme: theme,
      onClose: onNotNow,
      emblem: VeyraEmblem(
        theme: theme,
        color: denied ? theme.warning : theme.primary,
        size: 72,
        child: Icon(
          denied ? Icons.no_photography_outlined : Icons.photo_camera_outlined,
          size: 30,
          color: denied ? theme.warning : theme.foreground,
        ),
      ),
      title: denied
          ? theme.t('Camera access is off', 'الوصول إلى الكاميرا متوقف')
          : theme.t('Allow camera access', 'اسمح بالوصول إلى الكاميرا'),
      message: denied
          ? theme.t(
              'Verification needs the camera. Allow it when asked, or turn it on in your device settings.',
              'يتطلب التحقق استخدام الكاميرا. اسمح بذلك عند الطلب، أو فعّلها من إعدادات جهازك.')
          : theme.t(
              'We use your camera to photograph your ID and take a short selfie. This proves the ID is real and belongs to you.',
              'نستخدم الكاميرا لتصوير وثيقتك والتقاط صورة سيلفي قصيرة للتحقق من أنها حقيقية وتخصك.'),
      content: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.verified_user_outlined, size: 16, color: theme.success),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              theme.t(
                'Images are encrypted and used only for this check.',
                'الصور مشفرة وتُستخدم لهذا التحقق فقط.',
              ),
              style: theme.body.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
      actions: [
        VeyraPrimaryButton(
          theme: theme,
          label: denied
              ? theme.t('Try again', 'حاول مرة أخرى')
              : theme.t('Allow camera', 'السماح بالكاميرا'),
          onPressed: onAllow,
        ),
        if (denied && onOpenSettings != null)
          VeyraQuietButton(
              theme: theme,
              label: theme.t('Open settings', 'فتح الإعدادات'),
              onPressed: onOpenSettings),
        if (onNotNow != null)
          VeyraQuietButton(
              theme: theme,
              label: theme.t('Not now', 'ليس الآن'),
              onPressed: onNotNow),
      ],
    );
  }
}

/// Review of a captured document image.
class VeyraReviewScreen extends StatelessWidget {
  final VeyraTheme theme;
  final int step;
  final String title;
  final Widget image;
  final double aspectRatio;
  final List<String> tips;
  final VoidCallback? onRetake;
  final VoidCallback? onUse;
  final bool busy;
  const VeyraReviewScreen({
    super.key,
    required this.theme,
    required this.title,
    required this.image,
    required this.aspectRatio,
    required this.tips,
    this.step = 1,
    this.onRetake,
    this.onUse,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return VeyraGuidedLayout(
      theme: theme,
      step: step,
      title: title,
      subtitle: theme.t('Make sure every detail is readable.',
          'تأكد من أن كل التفاصيل مقروءة.'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(theme.radius),
            child: AspectRatio(
              aspectRatio: aspectRatio,
              child: ColoredBox(color: theme.surface, child: image),
            ),
          ),
          const SizedBox(height: 14),
          for (final tip in tips)
            VeyraChecklistRow(
              theme: theme,
              text: tip,
              color: theme.primary,
              marker: VeyraMarker.filled,
            ),
        ],
      ),
      actions: [
        VeyraPrimaryButton(
          theme: theme,
          busy: busy,
          label: theme.t('Use this photo', 'استخدم هذه الصورة'),
          onPressed: onUse,
        ),
        if (onRetake != null)
          VeyraQuietButton(
              theme: theme,
              label: theme.t('Retake', 'إعادة الالتقاط'),
              onPressed: busy ? null : onRetake),
      ],
    );
  }
}

/// Index 0..4 of the server processing stage for Option C's 5-stage checklist.
int veyraProcessingStep(String? stage) => switch (stage) {
      'preparing_biometrics' || 'face_matching' => 3,
      'finalizing' => 4,
      _ => 1,
    };

/// Option C Screen 4: 5-stage processing checklist with percentage progress bar.
class VeyraProcessingScreen extends StatelessWidget {
  final VeyraTheme theme;
  final String? processingStage;
  const VeyraProcessingScreen(
      {super.key, required this.theme, this.processingStage});

  @override
  Widget build(BuildContext context) {
    final active = veyraProcessingStep(processingStage);
    final stages = [
      (theme.t('Document details read', 'تمت قراءة بيانات الوثيقة'), null),
      (theme.t('Document is genuine', 'المستند أصلي'), null),
      (theme.t('Live person confirmed', 'تم التأكد من وجود شخص حقيقي'), null),
      (
        theme.t('Matching your face', 'مطابقة وجهك'),
        active == 3
            ? theme.t('Comparing your selfie with your document photo',
                'مقارنة صورتك مع صورة الوثيقة')
            : null,
      ),
      (theme.t('Saving securely', 'الحفظ بأمان'), null),
    ];
    final pct = (((active + 0.5) / stages.length) * 100).round().clamp(15, 95);
    return VeyraGuidedLayout(
      theme: theme,
      step: 3,
      stepLabel: theme.t('Checking', 'جارٍ التحقق'),
      title: theme.t('Checking your details', 'جارٍ التحقق من بياناتك'),
      subtitle: theme.t(
        'This usually takes under 30 seconds. Please keep this screen open.',
        'يستغرق ذلك عادةً أقل من 30 ثانية. يرجى إبقاء هذه الشاشة مفتوحة.',
      ),
      body: Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  theme.t('$active of ${stages.length} checks done',
                      'اكتمل $active من ${stages.length} فحوصات'),
                  style: TextStyle(
                      color: theme.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
                Text(
                  '$pct%',
                  style: TextStyle(
                      color: theme.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: pct / 100,
                minHeight: 6,
                backgroundColor: theme.hairline,
                valueColor: AlwaysStoppedAnimation<Color>(theme.primary),
              ),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < stages.length; i++)
              VeyraChecklistRow(
                theme: theme,
                text: stages[i].$1,
                detail: stages[i].$2,
                color: theme.primary,
                marker: i < active
                    ? VeyraMarker.filled
                    : i == active
                        ? VeyraMarker.outlined
                        : VeyraMarker.pending,
              ),
          ],
        ),
      ),
    );
  }
}

/// Indeterminate brand-colored ring. Rotation only (transform-based).
class VeyraProgressRing extends StatefulWidget {
  final VeyraTheme theme;
  final double size;
  const VeyraProgressRing({super.key, required this.theme, this.size = 76});

  @override
  State<VeyraProgressRing> createState() => _VeyraProgressRingState();
}

class _VeyraProgressRingState extends State<VeyraProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController spin = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: RotationTransition(
          turns: spin,
          child: CustomPaint(
            painter: _RingPainter(
              track: widget.theme.hairline,
              arc: widget.theme.primary,
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  final Color track;
  final Color arc;
  _RingPainter({required this.track, required this.arc});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(6);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawOval(r, paint..color = track);
    canvas.drawArc(
        r,
        -math.pi / 2,
        math.pi * 1.4,
        false,
        paint
          ..color = arc
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.track != track || old.arc != arc;
}

enum VeyraOutcome { approved, pending, rejected, failed, canceled, expired }

/// Maps final statuses to distinct outcomes; null for non-final statuses.
VeyraOutcome? veyraOutcomeFor(VerificationStatus? status) => switch (status) {
      VerificationStatus.completed => VeyraOutcome.approved,
      VerificationStatus.pendingReview => VeyraOutcome.pending,
      VerificationStatus.rejected => VeyraOutcome.rejected,
      VerificationStatus.failed => VeyraOutcome.failed,
      VerificationStatus.canceled => VeyraOutcome.canceled,
      VerificationStatus.expired => VeyraOutcome.expired,
      _ => null,
    };

class VeyraDetail {
  final String label;
  final String value;
  const VeyraDetail(this.label, this.value);
}

/// Accept only stable applicant-safe policy codes, never raw reviewer notes.
String? veyraRejectionDescription(VeyraTheme theme, String? reason) =>
    switch (reason) {
      'expired_document' => theme.t(
          'Your document has expired. Please use a valid, unexpired document.',
          'انتهت صلاحية وثيقتك. يرجى استخدام وثيقة سارية المفعول.'),
      'unsupported_document' => theme.t(
          'This document is not supported. Please use a Sudan-issued passport or Sudanese national ID card.',
          'هذه الوثيقة غير مدعومة. يرجى استخدام جواز سفر صادر من السودان أو بطاقة هوية وطنية سودانية.'),
      'camera_document_copy' => theme.t(
          'The camera check detected signs of a screen image or printed copy. Please capture the original physical document.',
          'رصد فحص الكاميرا مؤشرات لصورة معروضة على شاشة أو نسخة مطبوعة. يرجى تصوير الوثيقة الأصلية الفعلية.'),
      'incomplete_national_number' => theme.t(
          'The national number is incomplete. Make sure nothing covers your document and capture the whole page again.',
          'الرقم الوطني غير مكتمل. تأكد من عدم تغطية أي جزء من الوثيقة وأعد تصوير الصفحة كاملة.'),
      _ => null,
    };

String? veyraResultRejectionReason(Object? result) {
  if (result is! Map) return null;
  final summary = result['summary'];
  final reason = summary is Map ? summary['rejectionReason'] : null;
  return reason is String ? reason : null;
}

/// Option C Screen 5: Clean Verified / Pending Review / Rejected card with copyable reference.
class VeyraResultScreen extends StatelessWidget {
  final VeyraTheme theme;
  final VeyraOutcome outcome;
  final String? reference;
  final String? rejectionReason;
  final List<VeyraDetail> details;
  final VoidCallback onDone;
  const VeyraResultScreen({
    super.key,
    required this.theme,
    required this.outcome,
    required this.onDone,
    this.reference,
    this.rejectionReason,
    this.details = const [],
  });

  @override
  Widget build(BuildContext context) {
    final (color, icon, title, message) = switch (outcome) {
      VeyraOutcome.approved => (
          theme.success,
          Icons.check_rounded,
          theme.t('You are verified', 'تم التحقق من هويتك'),
          theme.t('Thanks. Your identity has been confirmed.',
              'شكراً لك. تم تأكيد هويتك.'),
        ),
      VeyraOutcome.pending => (
          theme.info,
          Icons.schedule_rounded,
          theme.t('We\u2019re reviewing your details', 'نراجع بياناتك'),
          theme.t('We will notify you when the check is complete.',
              'سنبلغك عند اكتمال التحقق.'),
        ),
      VeyraOutcome.rejected => (
          theme.danger,
          Icons.close_rounded,
          theme.t('Verification not approved', 'لم تتم الموافقة على التحقق'),
          theme.t(
              'The submitted evidence did not meet the verification requirements.',
              'لم تستوفِ الأدلة المقدمة متطلبات التحقق.'),
        ),
      VeyraOutcome.failed => (
          theme.warning,
          Icons.priority_high_rounded,
          theme.t('We couldn\u2019t complete the check', 'تعذر إكمال التحقق'),
          theme.t(
              'Something went wrong while processing. Please start a new verification.',
              'حدث خطأ أثناء المعالجة. يرجى بدء عملية تحقق جديدة.'),
        ),
      VeyraOutcome.canceled => (
          theme.muted,
          Icons.block_rounded,
          theme.t('Verification canceled', 'تم إلغاء التحقق'),
          theme.t(
              'You canceled the verification. Nothing was submitted for a decision.',
              'لقد ألغيت عملية التحقق. لم يُرسل أي شيء لاتخاذ قرار.'),
        ),
      VeyraOutcome.expired => (
          theme.warning,
          Icons.timer_off_outlined,
          theme.t('Session expired', 'انتهت صلاحية الجلسة'),
          theme.t(
              'This verification link is no longer valid. Request a new one to continue.',
              'لم يعد رابط التحقق هذا صالحاً. اطلب رابطاً جديداً للمتابعة.'),
        ),
    };

    final hasRows = (reference != null && reference!.isNotEmpty) || details.isNotEmpty;
    return VeyraCenteredLayout(
      theme: theme,
      emblem: Semantics(
        label: title,
        child: VeyraEmblem(
            theme: theme,
            color: color,
            child: Icon(icon, size: 36, color: color)),
      ),
      title: title,
      message: outcome == VeyraOutcome.rejected
          ? veyraRejectionDescription(theme, rejectionReason) ?? message
          : message,
      content: !hasRows
          ? null
          : VeyraSurfaceCard(
              theme: theme,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < details.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: theme.hairline),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(details[i].label,
                              style: theme.body.copyWith(fontSize: 13)),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              details[i].value,
                              textAlign: TextAlign.end,
                              style: theme.label.copyWith(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (reference != null && reference!.isNotEmpty) ...[
                    if (details.isNotEmpty)
                      Divider(height: 1, color: theme.hairline),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(theme.t('Reference ID', 'الرقم المرجعي'),
                              style: theme.body.copyWith(fontSize: 13)),
                          const SizedBox(width: 12),
                          Flexible(
                            child: InkWell(
                              onTap: () => Clipboard.setData(
                                  ClipboardData(text: reference!)),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: SelectableText(
                                      reference!,
                                      style: theme.label.copyWith(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(Icons.copy_rounded,
                                      size: 14, color: theme.muted),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
      actions: [
        VeyraPrimaryButton(
            theme: theme, label: theme.t('Done', 'تم'), onPressed: onDone),
      ],
    );
  }
}

enum VeyraRetryKind { document, liveness, general }

/// Recoverable problem screen with readable advice.
class VeyraRetryScreen extends StatelessWidget {
  final VeyraTheme theme;
  final VeyraRetryKind kind;
  final String? detail;
  final VoidCallback? onRetry;
  final String? retryLabel;
  final VoidCallback? onSecondary;
  final String? secondaryLabel;
  final String? title;
  const VeyraRetryScreen({
    super.key,
    required this.theme,
    required this.kind,
    this.detail,
    this.onRetry,
    this.retryLabel,
    this.onSecondary,
    this.secondaryLabel,
    this.title,
  });

  @override
  Widget build(BuildContext context) {
    final tone = kind == VeyraRetryKind.general ? theme.danger : theme.warning;
    final (defaultTitle, tips) = switch (kind) {
      VeyraRetryKind.document => (
          theme.t('We couldn\u2019t read your document', 'تعذرت قراءة وثيقتك'),
          [
            theme.t('Avoid glare and reflections', 'تجنب الوهج والانعكاسات'),
            theme.t('Keep all four corners in frame',
                'أبقِ الزوايا الأربع داخل الإطار'),
            theme.t('Hold your phone steady', 'ثبّت هاتفك'),
          ],
        ),
      VeyraRetryKind.liveness => (
          theme.t('We couldn\u2019t complete the face check',
              'تعذر إكمال فحص الوجه'),
          [
            theme.t('Face a light source, avoid backlight',
                'واجه مصدر الضوء وتجنب الإضاءة الخلفية'),
            theme.t('Keep your whole face inside the oval',
                'أبقِ وجهك كاملاً داخل الإطار البيضاوي'),
            theme.t('Remove sunglasses or face coverings',
                'أزل النظارات الشمسية أو أغطية الوجه'),
          ],
        ),
      VeyraRetryKind.general => (
          theme.t('Unable to continue', 'تعذر المتابعة'),
          const <String>[],
        ),
    };
    return VeyraCenteredLayout(
      theme: theme,
      emblem: VeyraEmblem(
        theme: theme,
        color: tone,
        child: Icon(
            kind == VeyraRetryKind.general
                ? Icons.error_outline_rounded
                : Icons.warning_amber_rounded,
            size: 36,
            color: tone),
      ),
      title: title ?? defaultTitle,
      message: detail,
      content: tips.isEmpty
          ? null
          : VeyraSurfaceCard(
              theme: theme,
              child: Column(
                children: [
                  for (var i = 0; i < tips.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: theme.tint(tone, .2),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                                color: tone,
                                fontSize: 12,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(tips[i],
                                style: theme.label
                                    .copyWith(fontWeight: FontWeight.w500))),
                      ],
                    ),
                  ],
                ],
              ),
            ),
      actions: [
        if (onRetry != null)
          VeyraPrimaryButton(
              theme: theme,
              label: retryLabel ?? theme.t('Try again', 'حاول مرة أخرى'),
              onPressed: onRetry),
        if (onSecondary != null)
          VeyraQuietButton(
              theme: theme,
              label: secondaryLabel ?? theme.t('Cancel', 'إلغاء'),
              onPressed: onSecondary),
      ],
    );
  }
}

/// Skeletal loading screen used while the signed session loads.
class VeyraLoadingScreen extends StatelessWidget {
  final VeyraTheme theme;
  const VeyraLoadingScreen({super.key, required this.theme});

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: theme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.hairline),
          ),
        );
    return VeyraGuidedLayout(
      theme: theme,
      title: theme.t('Preparing secure session', 'جارٍ تجهيز جلسة آمنة'),
      body: Semantics(
        label: theme.t('Loading', 'جارٍ التحميل'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar(double.infinity, 64),
            bar(double.infinity, 64),
            bar(double.infinity, 64)
          ],
        ),
      ),
    );
  }
}
