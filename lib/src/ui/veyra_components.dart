import 'package:flutter/material.dart';
import 'veyra_theme.dart';

/// Option C unified top bar: [Client badge/logo + "<Company> identity check"] [Close X].
class VeyraTopBar extends StatelessWidget {
  final VeyraTheme theme;
  final VoidCallback? onClose;
  const VeyraTopBar({super.key, required this.theme, this.onClose});

  @override
  Widget build(BuildContext context) {
    final company = theme.displayCompany;
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          if (theme.logoAsset != null)
            Image.asset(theme.logoAsset!, height: 24)
          else
            Container(
              height: 24,
              constraints: const BoxConstraints(minWidth: 40),
              padding: const EdgeInsets.symmetric(horizontal: 9),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.primary,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                theme.badgeShortText,
                style: TextStyle(
                  color: theme.onPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .2,
                ),
              ),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              theme.t('$company identity check', 'التحقق من الهوية · $company'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.foreground,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onClose != null)
            InkWell(
              onTap: onClose,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: theme.surface,
                  border: Border.all(color: theme.hairline),
                ),
                child: Icon(Icons.close_rounded, size: 16, color: theme.muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// Option C unified 3-step progress bar.
class VeyraStepBar extends StatelessWidget {
  final VeyraTheme theme;
  final int current;
  final int total;
  final String? label;
  const VeyraStepBar({
    super.key,
    required this.theme,
    required this.current,
    this.total = 3,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    final normalizedTotal = total == 5 ? 3 : total.clamp(1, 5);
    final normalizedCurrent = total == 5
        ? (current <= 3 ? 1 : current <= 4 ? 2 : 3)
        : current.clamp(1, normalizedTotal);
    final defaultLabels = [
      theme.t('Document', 'المستند'),
      theme.t('Face check', 'التحقق من الوجه'),
      theme.t('Checking', 'جارٍ التحقق'),
    ];
    final stepLabel = label ??
        (normalizedCurrent - 1 < defaultLabels.length
            ? defaultLabels[normalizedCurrent - 1]
            : '');
    final fraction = (normalizedCurrent / normalizedTotal).clamp(0.0, 1.0);
    return Semantics(
      label: theme.t('Step $normalizedCurrent of $normalizedTotal',
          'الخطوة $normalizedCurrent من $normalizedTotal'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                theme.t('Step $normalizedCurrent of $normalizedTotal',
                    'الخطوة $normalizedCurrent من $normalizedTotal'),
                style: TextStyle(
                    color: theme.muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600),
              ),
              if (stepLabel.isNotEmpty)
                Text(
                  stepLabel,
                  style: TextStyle(
                      color: theme.muted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 4,
              backgroundColor: theme.hairline,
              valueColor: AlwaysStoppedAnimation<Color>(theme.primary),
            ),
          ),
        ],
      ),
    );
  }
}

class VeyraSecuredBy extends StatelessWidget {
  final VeyraTheme theme;
  const VeyraSecuredBy({super.key, required this.theme});

  @override
  Widget build(BuildContext context) {
    final company = theme.companyName?.trim();
    final text = company != null &&
            company.isNotEmpty &&
            company.toLowerCase() != 'veyra'
        ? theme.t('Secured by VEYRA for $company',
            'موثّق بواسطة VEYRA لصالح $company')
        : theme.t('Secured by VEYRA', 'موثّق بواسطة VEYRA');
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
            color: theme.muted, fontSize: 11, fontWeight: FontWeight.w500),
      ),
    );
  }
}

class VeyraPrimaryButton extends StatelessWidget {
  final VeyraTheme theme;
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  const VeyraPrimaryButton({
    super.key,
    required this.theme,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: theme.primary,
          foregroundColor: theme.onPrimary,
          disabledBackgroundColor: theme.primary.withValues(alpha: .38),
          disabledForegroundColor: theme.onPrimary.withValues(alpha: .7),
          textStyle: theme.button,
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(theme.radius.clamp(10, 18))),
        ),
        child: busy
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2.5, color: theme.onPrimary),
              )
            : Text(label, textAlign: TextAlign.center, maxLines: 2),
      ),
    );
  }
}

class VeyraQuietButton extends StatelessWidget {
  final VeyraTheme theme;
  final String label;
  final VoidCallback? onPressed;
  const VeyraQuietButton(
      {super.key,
      required this.theme,
      required this.label,
      required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: theme.muted,
        minimumSize: const Size(48, 44),
        textStyle: TextStyle(
            fontFamily: theme.fontFamily,
            fontSize: 13.5,
            fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(theme.radius.clamp(10, 18))),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

/// Option C rounded card on the light theme surface with a subtle hairline border.
class VeyraSurfaceCard extends StatelessWidget {
  final VeyraTheme theme;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final Color? fillColor;
  const VeyraSurfaceCard({
    super.key,
    required this.theme,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    this.borderColor,
    this.fillColor,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: fillColor ?? theme.surface,
          borderRadius: BorderRadius.circular(theme.radius),
          border: Border.all(color: borderColor ?? theme.hairline),
        ),
        child: child,
      );
}

/// Circular emblem used on permission, processing, and result screens.
class VeyraEmblem extends StatelessWidget {
  final VeyraTheme theme;
  final Color color;
  final Widget child;
  final double size;
  const VeyraEmblem({
    super.key,
    required this.theme,
    required this.color,
    required this.child,
    this.size = 76,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: theme.tint(color, .16),
        ),
        alignment: Alignment.center,
        child: child,
      );
}

/// Option C checklist row (green check for done, accent spinner/ring for active, muted dot for pending).
class VeyraChecklistRow extends StatelessWidget {
  final VeyraTheme theme;
  final String text;
  final String? detail;
  final Color color;
  final VeyraMarker marker;
  const VeyraChecklistRow({
    super.key,
    required this.theme,
    required this.text,
    required this.color,
    this.detail,
    this.marker = VeyraMarker.outlined,
  });

  @override
  Widget build(BuildContext context) {
    final done = marker == VeyraMarker.filled;
    final active = marker == VeyraMarker.outlined;
    final dim = marker == VeyraMarker.pending;
    final dotBg = done
        ? theme.tint(theme.success, .16)
        : active
            ? theme.tint(color, .22)
            : theme.hairline;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: active ? theme.background : theme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: active ? color : theme.hairline,
          width: active ? 1.5 : 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsetsDirectional.only(top: 1, end: 12),
            decoration: BoxDecoration(shape: BoxShape.circle, color: dotBg),
            alignment: Alignment.center,
            child: done
                ? Icon(Icons.check_rounded, size: 14, color: theme.success)
                : active
                    ? SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: theme.foreground),
                      )
                    : null,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: theme.label.copyWith(
                    fontWeight: FontWeight.w600,
                    color: dim ? theme.muted : theme.foreground,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(detail!, style: theme.body.copyWith(fontSize: 12)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum VeyraMarker { filled, outlined, pending }

/// Option C guided screen: crisp white canvas, top bar, optional 3-step bar,
/// title/subtitle, scrollable body, and pinned bottom actions + Secured by VEYRA.
class VeyraGuidedLayout extends StatelessWidget {
  final VeyraTheme theme;
  final int? step;
  final String? stepLabel;
  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final VoidCallback? onClose;
  const VeyraGuidedLayout({
    super.key,
    required this.theme,
    required this.title,
    required this.body,
    this.step,
    this.stepLabel,
    this.subtitle,
    this.actions = const [],
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final content = Directionality(
      textDirection: theme.direction,
      child: ColoredBox(
        color: theme.background,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      VeyraTopBar(theme: theme, onClose: onClose),
                      if (step != null) ...[
                        const SizedBox(height: 10),
                        VeyraStepBar(
                            theme: theme, current: step!, label: stepLabel),
                      ],
                      const SizedBox(height: 16),
                      Text(title, style: theme.title),
                      if (subtitle != null) ...[
                        const SizedBox(height: 6),
                        Text(subtitle!, style: theme.body),
                      ],
                      const SizedBox(height: 18),
                      body,
                    ],
                  ),
                ),
              ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ..._spaced(actions),
                      VeyraSecuredBy(theme: theme),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return theme.fontFamily == null
        ? content
        : DefaultTextStyle.merge(
            style: TextStyle(fontFamily: theme.fontFamily),
            child: content,
          );
  }
}

/// Option C centered status screen: top bar, optional step bar, emblem, heading, message, content, actions.
class VeyraCenteredLayout extends StatelessWidget {
  final VeyraTheme theme;
  final Widget emblem;
  final String title;
  final String? message;
  final Widget? content;
  final List<Widget> actions;
  final int? step;
  final String? stepLabel;
  final VoidCallback? onClose;
  const VeyraCenteredLayout({
    super.key,
    required this.theme,
    required this.emblem,
    required this.title,
    this.message,
    this.content,
    this.actions = const [],
    this.step,
    this.stepLabel,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final screen = Directionality(
      textDirection: theme.direction,
      child: ColoredBox(
        color: theme.background,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Column(
                  children: [
                    VeyraTopBar(theme: theme, onClose: onClose),
                    if (step != null) ...[
                      const SizedBox(height: 10),
                      VeyraStepBar(
                          theme: theme, current: step!, label: stepLabel),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: emblem),
                      const SizedBox(height: 18),
                      Text(title,
                          style: theme.title, textAlign: TextAlign.center),
                      if (message != null) ...[
                        const SizedBox(height: 8),
                        Text(message!,
                            style: theme.body, textAlign: TextAlign.center),
                      ],
                      if (content != null) ...[
                        const SizedBox(height: 18),
                        content!,
                      ],
                    ],
                  ),
                ),
              ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ..._spaced(actions),
                      VeyraSecuredBy(theme: theme),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return theme.fontFamily == null
        ? screen
        : DefaultTextStyle.merge(
            style: TextStyle(fontFamily: theme.fontFamily),
            child: screen,
          );
  }
}

List<Widget> _spaced(List<Widget> items) => [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(height: 8),
        items[i],
      ],
    ];

/// Inline error notice with a semantic danger tone.
class VeyraInlineNotice extends StatelessWidget {
  final VeyraTheme theme;
  final String message;
  const VeyraInlineNotice(
      {super.key, required this.theme, required this.message});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: theme.tint(theme.danger, .10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.danger.withValues(alpha: .35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: theme.danger, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(message,
                  style: theme.body
                      .copyWith(color: theme.danger, fontSize: 13)),
            ),
          ],
        ),
      );
}
