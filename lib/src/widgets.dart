import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'controller.dart';
import 'jpeg_encoder.dart';
import 'models.dart';
import 'native_vision.dart';
import 'passport_capture_engine.dart';
import 'capture_protection.dart';
import 'native_capture_protection.dart';
import 'ui/veyra_capture_chrome.dart';
import 'ui/veyra_components.dart';
import 'ui/veyra_screens.dart';
import 'ui/veyra_theme.dart';

export 'ui/veyra_capture_chrome.dart';
export 'ui/veyra_components.dart';
export 'ui/veyra_screens.dart';
export 'ui/veyra_theme.dart';
export 'ui/veyra_preview_gallery.dart';

/// Computes a normalized spatial luminance gradient for a camera plane.
///
/// Camera planes can have padding and multi-byte pixels. Comparing adjacent
/// bytes is therefore not a valid sharpness signal; this samples neighboring
/// pixels using both row and pixel stride.
double spatialLuminanceSharpness({
  required Uint8List bytes,
  required int width,
  required int height,
  required int rowStride,
  int pixelStride = 1,
}) {
  var samples = 0;
  var gradient = 0.0;
  for (var y = height ~/ 5; y < height * 4 ~/ 5; y += 6) {
    for (var x = width ~/ 8; x < width * 7 ~/ 8; x += 6) {
      final index = y * rowStride + x * pixelStride;
      final rightIndex = y * rowStride + (x + 1) * pixelStride;
      final downIndex = (y + 1) * rowStride + x * pixelStride;
      if (index >= bytes.length ||
          rightIndex >= bytes.length ||
          downIndex >= bytes.length) {
        continue;
      }
      final value = bytes[index];
      gradient += ((value - bytes[rightIndex]).abs() +
              (value - bytes[downIndex]).abs()) /
          2;
      samples++;
    }
  }
  return samples == 0 ? 0 : gradient / samples;
}

Rect passportFrameForSize(Size size) =>
    documentFrameForSize(size, CaptureKind.passport);

/// Guide frame for a document surface. National ID sides use the ID-1 card
/// ratio (1.586); passports keep the data-page ratio (1.42).
/// Portrait phone viewports use 86% width so captures comfortably clear the
/// server frame-coverage gate while keeping surrounding scene context;
/// landscape viewports preserve their existing sizing.
Rect documentFrameForSize(Size size, CaptureKind kind) {
  final widthFraction = size.height > size.width ? .86 : .90;
  final width = math.min(size.width * widthFraction, size.height * 1.24);
  final height = width / kind.documentAspectRatio;
  return Rect.fromCenter(
    center: Offset(size.width / 2, size.height / 2),
    width: width,
    height: height,
  );
}

String _mrzLine(String line) => line
    .replaceAll(RegExp(r'[«≪]'), '<<')
    .replaceAll(RegExp(r'[‹〈]'), '<')
    .replaceAll(RegExp(r'[^A-Z0-9<]'), '');

/// Passport TD3 MRZ hint. Phone text readers often drop or misread the `<`
/// filler, so the lines are recognized by their leading structure rather than
/// their full 44 characters. An on-device cue only, never proof of anything.
bool hasPassportTd3Mrz(String text) {
  final lines = text
      .toUpperCase()
      .split(RegExp(r'[\r\n]+'))
      .map(_mrzLine)
      .toList();
  // Line 1: document code P, issuing state, then `<`-separated names.
  final names = RegExp(r'^P[A-Z<][A-Z<]{3}[A-Z]');
  // Line 2: birth date, check digit, sex, expiry date (O is often read for 0).
  final dates = RegExp(r'[0-9O]{6}[0-9O][MFX<][0-9O]{6}');
  return lines.any((line) =>
          line.length >= 20 && line.contains('<') && names.hasMatch(line)) &&
      lines.any((line) => line.length >= 28 && dates.hasMatch(line));
}

/// Union of the text blocks centred inside the on-screen guide, or null when
/// they do not span most of it. Both rectangles use upright image pixels. This
/// estimates position from text; it does not detect document edges or corners.
Rect? documentTextInFrame(Iterable<Rect> blocks, Rect frame,
    {double minWidth = .6, double minHeight = .4}) {
  final area = frame.inflate(frame.shortestSide * .04);
  Rect? union;
  for (final block in blocks) {
    if (!area.contains(block.center)) continue;
    union = union == null ? block : union.expandToInclude(block);
  }
  if (union == null ||
      union.width < frame.width * minWidth ||
      union.height < frame.height * minHeight) {
    return null;
  }
  return union;
}

/// National ID back TD1 MRZ hint: three ~30-character lines, the first
/// starting with a document code (`I`, `A` or `C`). Not TD3. Framing cue only.
bool hasNationalIdTd1Mrz(String text) {
  final lines = text
      .toUpperCase()
      .split(RegExp(r'[\r\n]+'))
      .map(_mrzLine)
      .where((line) =>
          line.length >= 26 && line.length <= 34 && line.contains('<'))
      .toList();
  if (lines.length < 3) return false;
  return lines.any((line) => RegExp(r'^[IAC][A-Z<]').hasMatch(line)) &&
      lines.where((line) => RegExp(r'\d').hasMatch(line)).isNotEmpty;
}

Rect faceFrameForSize(Size size) {
  final width = math.min(size.width * .75, size.height * .50);
  return Rect.fromCenter(
    center: Offset(size.width / 2, size.height / 2),
    width: width,
    height: width * 1.35,
  );
}

/// Manual capture intentionally depends only on operational camera state.
///
/// Camera-frame quality varies between devices and plugins, so glare, focus,
/// framing, and MRZ analysis must never disable the applicant's shutter.
bool manualCaptureButtonEnabled({
  required bool busy,
  required bool autoCapturing,
  required bool capturingPhoto,
  required bool cameraReady,
}) =>
    !busy && !autoCapturing && !capturingPhoto && cameraReady;

/// Keep source pixels, scene boundaries and orientation metadata for document
/// screening. Only selfies use the existing guide crop.
Future<({Uint8List bytes, String contentType})> prepareCapturedImage({
  required Uint8List bytes,
  required CaptureKind kind,
  required Size viewportSize,
  required Rect frame,
}) async {
  if (kind.isDocument || viewportSize.isEmpty) {
    return (bytes: bytes, contentType: 'image/jpeg');
  }
  return (
    bytes: await cropCapturedImage(
      bytes: bytes,
      viewportSize: viewportSize,
      frame: frame,
      maxOutputWidth: 1800,
    ),
    contentType: 'image/png',
  );
}

Future<Uint8List> cropCapturedImage({
  required Uint8List bytes,
  required Size viewportSize,
  required Rect frame,
  int maxOutputWidth = 2048,
}) async {
  final image = await ui
      .instantiateImageCodec(bytes)
      .then((codec) => codec.getNextFrame())
      .then((frame) => frame.image);
  try {
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final scale = math.max(
      viewportSize.width / imageSize.width,
      viewportSize.height / imageSize.height,
    );
    final overflowX = (imageSize.width * scale - viewportSize.width) / 2;
    final overflowY = (imageSize.height * scale - viewportSize.height) / 2;
    final source = Rect.fromLTRB(
      ((frame.left + overflowX) / scale).clamp(0, imageSize.width - 1),
      ((frame.top + overflowY) / scale).clamp(0, imageSize.height - 1),
      ((frame.right + overflowX) / scale).clamp(1, imageSize.width),
      ((frame.bottom + overflowY) / scale).clamp(1, imageSize.height),
    );
    final outputWidth = math.min(maxOutputWidth, source.width.round());
    final outputHeight =
        math.max(1, (outputWidth * source.height / source.width).round());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      image,
      source,
      Rect.fromLTWH(0, 0, outputWidth.toDouble(), outputHeight.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    final cropped =
        await recorder.endRecording().toImage(outputWidth, outputHeight);
    try {
      final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
      if (data == null)
        throw const SecureIdentityException(
            'Unable to crop the captured image.');
      return data.buffer.asUint8List();
    } finally {
      cropped.dispose();
    }
  } finally {
    image.dispose();
  }
}

Uint8List? yuv420ToNv21({
  required int width,
  required int height,
  required List<({Uint8List bytes, int bytesPerRow, int bytesPerPixel})> planes,
}) {
  if (planes.length < 3 || width.isOdd || height.isOdd) return null;
  final output = Uint8List(width * height * 3 ~/ 2);
  var offset = 0;
  final yPlane = planes[0];
  for (var row = 0; row < height; row++) {
    for (var column = 0; column < width; column++) {
      final index = row * yPlane.bytesPerRow + column * yPlane.bytesPerPixel;
      if (index >= yPlane.bytes.length) return null;
      output[offset++] = yPlane.bytes[index];
    }
  }
  final uPlane = planes[1];
  final vPlane = planes[2];
  for (var row = 0; row < height ~/ 2; row++) {
    for (var column = 0; column < width ~/ 2; column++) {
      final uIndex = row * uPlane.bytesPerRow + column * uPlane.bytesPerPixel;
      final vIndex = row * vPlane.bytesPerRow + column * vPlane.bytesPerPixel;
      if (uIndex >= uPlane.bytes.length || vIndex >= vPlane.bytes.length) {
        return null;
      }
      output[offset++] = vPlane.bytes[vIndex];
      output[offset++] = uPlane.bytes[uIndex];
    }
  }
  return output;
}

class SecureIdentity {
  const SecureIdentity._();

  static Future<SecureIdentityResult?> start({
    required BuildContext context,
    required String sessionToken,
    required String apiBaseUrl,
    SecureIdentityLocale locale = SecureIdentityLocale.en,
    SecureIdentityAppearance appearance = const SecureIdentityAppearance(),
    Duration pollInterval = const Duration(seconds: 1),
    bool allowCancel = true,
    bool screenshotProtectionEnabled = true,
    CaptureProtectionMode? captureProtection,
    void Function(CaptureProtectionStatus status)? onCaptureProtection,
    bool disableLiveness = false,
    bool showResultSummary = false,
    bool showHelpScreens = false,
    PassportCaptureEngine passportCaptureEngine = PassportCaptureEngine.v1,
    String? consentText,
    void Function()? onOpenTerms,
  }) async {
    final controller = SecureIdentityController(SecureIdentityConfiguration(
      sessionToken: sessionToken,
      apiBaseUrl: apiBaseUrl,
      locale: locale,
      appearance: appearance,
      pollInterval: pollInterval,
      allowCancel: allowCancel,
      screenshotProtectionEnabled: screenshotProtectionEnabled,
      captureProtection: captureProtection,
      onCaptureProtection: onCaptureProtection,
      disableLiveness: disableLiveness,
      showResultSummary: showResultSummary,
      showHelpScreens: showHelpScreens,
      passportCaptureEngine: passportCaptureEngine,
      consentText: consentText,
      onOpenTerms: onOpenTerms,
    ));
    try {
      final navigationResult =
          await Navigator.of(context).push<SecureIdentityResult>(
        MaterialPageRoute(
            builder: (_) => SecureIdentityFlow(controller: controller)),
      );
      return navigationResult ?? controller.result;
    } finally {
      controller.dispose();
    }
  }
}

enum _ErrorStage { start, camera, capture, upload, submit, cancel }

class SecureIdentityFlow extends StatefulWidget {
  final SecureIdentityController controller;
  const SecureIdentityFlow({super.key, required this.controller});
  @override
  State<SecureIdentityFlow> createState() => _SecureIdentityFlowState();
}

class _SecureIdentityFlowState extends State<SecureIdentityFlow>
    with WidgetsBindingObserver {
  int page = 0;
  CameraController? camera;
  CaptureKind? kind;
  Uint8List? preview;
  bool busy = true;
  late final CaptureProtectionController captureProtection;
  bool captureProtectionBlocked = false;
  Timer? captureRecordingTimer;
  bool recordingCheckBusy = false;
  bool recordingDetected = false;
  String? error;
  bool reopenCameraOnResume = false;
  StreamSubscription<VerificationStatus>? statusSubscription;
  NativeFaceDetector? faceDetector;
  NativeTextRecognizer? passportRecognizer;
  Timer? livenessTimer;
  Timer? passportFallbackTimer;
  bool processingFrame = false;
  int cameraGeneration = 0;

  bool autoCapturing = false;
  bool captureAccepted = false;
  bool manualCaptureAvailable = false;
  final documentQualityHold = DocumentQualityHold();

  bool passportFormatUnsupported = false;
  bool passportFrameQualityGood = false;
  bool passportContentReady = false;
  DocumentQualityIssue? lastDocumentQualityIssue;
  bool capturingPhoto = false;
  bool livenessFallbackActive = false;
  String passportMessage = '';
  Rect? previousPassportBounds;
  int stablePassportFrames = 0;
  Size captureViewportSize = Size.zero;
  String previewContentType = 'image/jpeg';
  List<Uint8List> documentFrames = [];
  LivenessChallenge? activeLivenessChallenge;
  List<Uint8List> livenessFrames = [];
  int lastLivenessFrameSampleMs = 0;
  String? documentCaptureInstruction;

  LivenessTracker liveness = const LivenessTracker();
  String _livenessManualMessage = '';
  int stableSelfieLightingFrames = 0;
  int missingFaceFrames = 0;
  bool selfieLightingReady = false;
  bool permissionDenied = false;
  bool consentBusy = false;
  String? consentError;

  SecureIdentityLocale get locale => widget.controller.configuration.locale;
  bool get rtl => locale == SecureIdentityLocale.ar;
  bool get darkMode =>
      widget.controller.configuration.appearance.themeMode ==
      SecureIdentityThemeMode.dark;
  Color get captureMaskColor =>
      Color(widget.controller.configuration.appearance.backgroundColor.value);
  Color get captureGuideColor => veyraReadableOn(
      captureMaskColor, darkMode ? Colors.white : const Color(0xff172033));
  Color get flowForeground => _effectiveTextColor(
        captureMaskColor,
        Color(widget.controller.configuration.appearance.textColor.value),
      );
  Color get flowMutedForeground => flowForeground.withValues(alpha: .72);
  TextTheme get flowTextTheme => Theme.of(context)
      .textTheme
      .apply(bodyColor: flowForeground, displayColor: flowForeground);
  bool get manualCaptureEnabled => manualCaptureButtonEnabled(
        busy: busy,
        autoCapturing: autoCapturing,
        capturingPhoto: capturingPhoto,
        cameraReady: camera != null,
      );
  String t(String en, String ar) => rtl ? ar : en;

  bool get documentCapture => kind?.isDocument ?? false;
  List<CaptureKind> get documentSequence => widget.controller.documentSequence;
  bool get nationalIdFlow =>
      widget.controller.documentType ==
      SecureIdentityDocumentType.sudaneseNationalId;

  /// Short noun for the active document surface.
  String _docNoun([CaptureKind? captureKind]) => switch (captureKind ?? kind) {
        CaptureKind.nationalIdFront =>
          t('the front of your ID card', 'الوجه الأمامي لبطاقة الهوية'),
        CaptureKind.nationalIdBack =>
          t('the back of your ID card', 'الوجه الخلفي لبطاقة الهوية'),
        _ => t('the passport', 'جواز السفر'),
      };

  String _documentPlacementMessage() => switch (kind) {
        CaptureKind.nationalIdFront => t(
            'Place the FRONT of your ID card (photo side) inside the frame',
            'ضع الوجه الأمامي لبطاقة الهوية (جهة الصورة) داخل الإطار'),
        CaptureKind.nationalIdBack => t(
            'Turn the card over. Place the BACK inside the frame',
            'اقلب البطاقة. ضع الوجه الخلفي داخل الإطار'),
        _ =>
          t('Place your passport inside the frame', 'ضع جواز سفرك داخل الإطار'),
      };

  String _documentContentMessage() => switch (kind) {
        CaptureKind.nationalIdFront => t(
            'Show the whole front of the card with the photo and name',
            'أظهر الوجه الأمامي كاملاً مع الصورة والاسم'),
        CaptureKind.nationalIdBack => t(
            'Show the whole back, including the three machine-readable lines',
            'أظهر الوجه الخلفي كاملاً بما في ذلك الأسطر الثلاثة المقروءة آلياً'),
        _ => t('Show the passport photo page and its MRZ',
            'أظهر صفحة صورة جواز السفر ومنطقة القراءة الآلية'),
      };

  String _documentReadingMessage() => kind == CaptureKind.nationalIdFront
      ? t('Reading the card… hold still', 'جارٍ قراءة البطاقة… ابقَ ثابتاً')
      : t('Reading the code lines… hold still',
          'جارٍ قراءة أسطر الرمز… ابقَ ثابتاً');

  /// On-device content cue only. ID fronts have no MRZ requirement.
  bool _documentContentReady(RecognizedTextResult recognized) => switch (kind) {
        CaptureKind.nationalIdFront => recognized.blocks.length >= 2,
        CaptureKind.nationalIdBack => hasNationalIdTd1Mrz(recognized.text),
        _ => hasPassportTd3Mrz(recognized.text),
      };

  Future<void> _openFirstDocument() => _openCamera(documentSequence.first);

  String _livenessMessage() {
    if (_livenessManualMessage.isNotEmpty) return _livenessManualMessage;
    if (manualCaptureAvailable && kind == CaptureKind.selfie) {
      return _livenessManualMessage.isNotEmpty
          ? _livenessManualMessage
          : (widget.controller.configuration.disableLiveness
              ? t('Align your face and take a photo.', 'حاذِ وجهك والتقط صورة.')
              : t('Guided liveness is unavailable. Capture your selfie manually.',
                  'التحقق الحيوي الموجّه غير متاح. التقط صورتك الشخصية يدوياً.'));
    }
    switch (liveness.messageKey) {
      case 'complete':
        return t('Perfect. Hold still…', 'ممتاز. ابقَ ثابتاً…');
      case 'align':
        return t('Align your face in the frame', 'حاذِ وجهك داخل الإطار');
      case 'left':
        return t('Turn your head left', 'أدر رأسك إلى اليسار');
      case 'right':
        return t('Turn your head right', 'أدر رأسك إلى اليمين');
      case 'blink':
        return t('Blink once', 'ارمش مرة واحدة');
      case 'open':
        return t('Open your eyes', 'افتح عينيك');
      default:
        return '';
    }
  }

  void _finish() => Navigator.of(context).pop(widget.controller.result);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    captureProtection = CaptureProtectionController(
      mode: widget.controller.configuration.effectiveCaptureProtection,
      platform: Platform.isAndroid
          ? CaptureProtectionPlatform.android
          : Platform.isIOS
              ? CaptureProtectionPlatform.ios
              : CaptureProtectionPlatform.unsupported,
      enable: () => NativeCaptureProtection.enable(captureProtection.platform),
      disable: () =>
          NativeCaptureProtection.disable(captureProtection.platform),
    );
    unawaited(_startProtectedFlow());
  }

  Future<void> _startProtectedFlow() async {
    try {
      final status = await captureProtection.activate();
      if (!mounted) return;
      widget.controller.configuration.onCaptureProtection?.call(status);
      debugPrint(
          'VEYRA capture protection: ${status.mode.name}, ${status.reason}');
      if (Platform.isIOS && status.mode != CaptureProtectionMode.disabled) {
        await _checkScreenRecording();
        if (!mounted) return;
        captureRecordingTimer = Timer.periodic(
            const Duration(milliseconds: 500),
            (_) => unawaited(_checkScreenRecording()));
      }
    } on CaptureProtectionException catch (e) {
      if (!mounted) return;
      debugPrint(
          'VEYRA capture protection: ${e.code}; verification not started');
      setState(() {
        captureProtectionBlocked = true;
        busy = false;
        error = e.code == 'CAPTURE_PROTECTION_UNSUPPORTED'
            ? t('Restricted capture protection is not supported on this platform. Verification has not started.',
                'وضع حماية الشاشة المقيّد غير مدعوم على هذا النظام. لم تبدأ عملية التحقق.')
            : t('Screen protection could not be enabled. Verification has not started.',
                'تعذر تفعيل حماية الشاشة. لم تبدأ عملية التحقق.');
      });
      return;
    }
    if (mounted) await _init();
  }

  Future<void> _checkScreenRecording() async {
    if (recordingCheckBusy) return;
    recordingCheckBusy = true;
    try {
      final captured = await NativeCaptureProtection.isRecording();
      if (mounted && captured != recordingDetected) {
        setState(() => recordingDetected = captured);
      }
    } catch (_) {
      // Normal mode permits unsupported controls; never claim full iOS support.
      captureRecordingTimer?.cancel();
      debugPrint('VEYRA capture protection: recording detection unavailable');
    } finally {
      recordingCheckBusy = false;
    }
  }

  Future<bool> _confirmCancel() async {
    if (!widget.controller.configuration.allowCancel || busy || page == 5) {
      return page == 5;
    }
    final flowTheme = _flowTheme(context);
    return await showDialog<bool>(
          context: context,
          builder: (context) => Theme(
            data: flowTheme,
            child: AlertDialog(
              title: Text(t('Cancel verification?', 'هل تريد إلغاء التحقق؟')),
              content: Text(t(
                'Are you sure you want to cancel the verification flow?',
                'هل أنت متأكد من رغبتك في إلغاء عملية التحقق؟',
              )),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(t('No', 'لا')),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(t('Yes', 'نعم')),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }

  Future<void> _handleBack() async {
    if (captureProtectionBlocked) {
      Navigator.of(context).pop();
      return;
    }
    if (await _confirmCancel()) await _cancel();
  }

  Future<void> _closeCamera() async {
    cameraGeneration++;
    documentQualityHold.reset();
    livenessTimer?.cancel();
    passportFallbackTimer?.cancel();
    final activeCamera = camera;
    camera = null;
    if (activeCamera?.value.isStreamingImages == true) {
      await activeCamera!.stopImageStream().catchError((_) {});
    }
    await faceDetector?.close().catchError((_) {});
    faceDetector = null;
    await passportRecognizer?.close().catchError((_) {});
    passportRecognizer = null;
    await activeCamera?.dispose().catchError((_) {});
    processingFrame = false;
  }

  Future<void> _init() async {
    statusSubscription = widget.controller.states.listen((status) {
      if (!mounted) return;
      final isFinal = {
        VerificationStatus.completed,
        VerificationStatus.pendingReview,
        VerificationStatus.rejected,
        VerificationStatus.failed,
        VerificationStatus.canceled,
        VerificationStatus.expired,
      }.contains(status);

      if (page == 4) {
        setState(() {
          if (isFinal) page = 5;
        });
      } else if (page == 5) {
        setState(() {});
      }
    });
    try {
      await widget.controller.start();
    } catch (e) {
      error = _safeError(e, _ErrorStage.start);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && camera != null) {
      cameraGeneration++;
      documentQualityHold.reset();
      reopenCameraOnResume = camera!.value.isInitialized;
      livenessTimer?.cancel();
      unawaited(camera?.stopImageStream());
      camera?.dispose();
      camera = null;
      faceDetector?.close();
      faceDetector = null;
      passportRecognizer?.close();
      passportRecognizer = null;
    } else if (state == AppLifecycleState.resumed &&
        reopenCameraOnResume &&
        kind != null) {
      reopenCameraOnResume = false;
      unawaited(_openCamera(kind!));
    }
  }

  Future<void> _openCamera(CaptureKind captureKind) async {
    try {
      kind = captureKind;
      final permission = await Permission.camera.request();
      if (!permission.isGranted) {
        if (mounted)
          setState(() {
            permissionDenied = true;
            page = 7;
          });
        return;
      }
      final cameras = await availableCameras();
      if (cameras.isEmpty)
        throw const SecureIdentityException(
            'No camera is available on this device.');
      final selected = cameras.firstWhere(
          (c) => captureKind == CaptureKind.selfie
              ? c.lensDirection == CameraLensDirection.front
              : c.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first);
      camera = CameraController(
        selected,
        captureKind == CaptureKind.selfie
            ? ResolutionPreset.high
            : ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await camera!.initialize();
      await camera!.setFocusMode(FocusMode.auto).catchError((_) {});
      await camera!.setExposureMode(ExposureMode.auto).catchError((_) {});

      if (captureKind.isDocument) {
        await _startPassportDetection();
      } else if (captureKind == CaptureKind.selfie) {
        if (!widget.controller.configuration.disableLiveness) {
          await _startGuidedLiveness();
        } else {
          manualCaptureAvailable = true;
          livenessFallbackActive = false;
          liveness = const LivenessTracker(complete: true);
        }
      }

      if (mounted) setState(() => page = 2);
    } catch (e) {
      await camera?.dispose();
      camera = null;
      if (mounted) setState(() => error = _safeError(e, _ErrorStage.camera));
    }
  }

  Future<void> _startPassportDetection() async {
    passportRecognizer = NativeTextRecognizer();
    passportMessage = _documentPlacementMessage();
    stablePassportFrames = 0;
    lastDocumentQualityIssue = null;
    documentQualityHold.reset();
    previousPassportBounds = null;
    autoCapturing = false;
    captureAccepted = false;
    // Keep the shutter available from the moment the passport camera opens.
    // Device-side quality and MRZ analysis can provide guidance and trigger
    // automatic capture, but must never trap an applicant behind a disabled
    // manual action on devices whose camera frames are reported differently.
    manualCaptureAvailable = true;
    passportFormatUnsupported = false;
    passportFrameQualityGood = false;
    passportContentReady = false;
    capturingPhoto = false;
    passportFallbackTimer?.cancel();
    passportFallbackTimer = Timer(const Duration(seconds: 8), () {
      if (!mounted || !documentCapture || camera == null) return;
      setState(() {
        manualCaptureAvailable = true;
        passportMessage = t(
          'Automatic capture is taking longer. You can capture manually.',
          'استغرق الالتقاط التلقائي وقتاً أطول. يمكنك الالتقاط يدوياً.',
        );
      });
    });
    await camera!.startImageStream(_processPassportFrame);
  }

  VisionFrameInput? _cameraInputImage(CameraImage image) {
    var format = '';
    var bytes = image.planes.first.bytes;
    var bytesPerRow = image.planes.first.bytesPerRow;
    if (Platform.isAndroid && image.planes.length == 3) {
      bytes = yuv420ToNv21(
            width: image.width,
            height: image.height,
            planes: image.planes
                .map((plane) => (
                      bytes: plane.bytes,
                      bytesPerRow: plane.bytesPerRow,
                      bytesPerPixel: plane.bytesPerPixel ?? 1,
                    ))
                .toList(),
          ) ??
          Uint8List(0);
      if (bytes.isEmpty) return null;
      format = 'nv21';
      bytesPerRow = image.width;
    } else if (Platform.isIOS && image.planes.length == 1) {
      format = 'bgra8888';
    } else if (image.planes.length == 1) {
      format = 'nv21';
    } else {
      return null;
    }
    return VisionFrameInput(
      bytes: bytes,
      width: image.width,
      height: image.height,
      bytesPerRow: bytesPerRow,
      format: format,
      rotationDegrees: _inputImageRotationDegrees(),
    );
  }

  List<double> _documentGuide(int width, int height) {
    final viewport = captureViewportSize;
    if (viewport.isEmpty) return const [.07, .30, .86, .40];
    final frame = documentFrameForSize(viewport, kind!);
    final scale = math.max(viewport.width / width, viewport.height / height);
    final offsetX = (width * scale - viewport.width) / 2;
    final offsetY = (height * scale - viewport.height) / 2;
    return [
      (frame.left + offsetX) / scale / width,
      (frame.top + offsetY) / scale / height,
      frame.width / scale / width,
      frame.height / scale / height,
    ];
  }

  String _documentQualityMessage(DocumentQualityIssue? issue) => switch (issue) {
    DocumentQualityIssue.reflection => t(
      'Reflection detected. Tilt the document or change the lighting.',
      'تم اكتشاف انعكاس. أمل الوثيقة أو غيّر الإضاءة.'),
    DocumentQualityIssue.dark => t(
      'Improve the lighting without shining a light at the document.',
      'حسّن الإضاءة دون تسليط الضوء مباشرة على الوثيقة.'),
    DocumentQualityIssue.resolution => t(
      'Move closer so the document details are readable.',
      'اقترب حتى تصبح تفاصيل الوثيقة مقروءة.'),
    DocumentQualityIssue.portrait => t(
      'The portrait is unclear. Hold steady and wait for focus.',
      'صورة الوجه غير واضحة. ثبّت الوثيقة وانتظر ضبط التركيز.'),
    DocumentQualityIssue.focus => t(
      'Text is unclear. Hold steady and wait for focus.',
      'النص غير واضح. ثبّت الوثيقة وانتظر ضبط التركيز.'),
    DocumentQualityIssue.unavailable => _documentPlacementMessage(),
    _ => t('Hold the document and camera steady.', 'ثبّت الوثيقة والكاميرا.'),
  };

  DocumentQualityReading _documentQuality(CameraImage image) {
    final plane = image.planes.first;
    final turns = switch (_inputImageRotationDegrees()) {
      90 => 1,
      180 => 2,
      270 => 3,
      _ => 0,
    };
    return analyzeDocumentFrameQuality(
      bytes: plane.bytes, width: image.width, height: image.height,
      rowStride: plane.bytesPerRow, pixelStride: plane.bytesPerPixel,
      quarterTurns: turns, bgra: image.format.group == ImageFormatGroup.bgra8888,
      guide: _documentGuide(turns.isOdd ? image.height : image.width,
          turns.isOdd ? image.width : image.height),
      card: kind != CaptureKind.passport, hasPortrait: kind != CaptureKind.nationalIdBack,
    );
  }

  Future<void> _checkDocumentPhoto(Uint8List original) async {
    // Decode only an analysis copy. Uploads retain the unmodified full scene.
    final codec = await ui.instantiateImageCodec(original, targetWidth: 720, allowUpscaling: false);
    ui.Image? decoded;
    try {
      decoded = (await codec.getNextFrame()).image;
      final pixels = await decoded.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (pixels == null) throw StateError('document_pixels_unavailable');
      final reading = analyzeDocumentFrameQuality(
        bytes: pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes),
        width: decoded.width, height: decoded.height, rowStride: decoded.width * 4,
        pixelStride: 4, rgba: true, guide: _documentGuide(decoded.width, decoded.height),
        card: kind != CaptureKind.passport, hasPortrait: kind != CaptureKind.nationalIdBack,
      );
      if (reading.issue != null) {
        throw SecureIdentityException(_documentQualityMessage(reading.issue), code: _localizedErrorCode);
      }
    } finally {
      decoded?.dispose();
      codec.dispose();
    }
  }

  Future<void> _processPassportFrame(CameraImage image) async {
    if (processingFrame ||
        autoCapturing ||
        capturingPhoto ||
        passportRecognizer == null ||
        camera == null) return;
    processingFrame = true;
    final generation = cameraGeneration;
    try {
      final quality = documentQualityHold.update(
          _documentQuality(image), DateTime.now().millisecondsSinceEpoch);
      lastDocumentQualityIssue = quality.issue;
      if (quality.issue != null || !quality.ready) {
        stablePassportFrames = 0;
        passportFrameQualityGood = false;
        passportContentReady = false;
        passportMessage = _documentQualityMessage(quality.issue);
        if (mounted) setState(() {});
        return;
      }
      passportFrameQualityGood = true;

      final input = _cameraInputImage(image);
      if (input == null) {
        passportFormatUnsupported = true;
        manualCaptureAvailable = true;
        passportMessage = t(
          'Automatic reading is unavailable on this camera. Capture manually.',
          'القراءة التلقائية غير متاحة على هذه الكاميرا. التقط الصورة يدوياً.',
        );
        if (mounted) setState(() {});
        return;
      }
      final recognized = await passportRecognizer!.processImage(input);
      if (!mounted || generation != cameraGeneration || capturingPhoto) return;
      final rotation = _inputImageRotationDegrees();
      final rotated = rotation == 90 || rotation == 270;
      final width = rotated ? image.height.toDouble() : image.width.toDouble();
      final height = rotated ? image.width.toDouble() : image.height.toDouble();
      final guide = _documentGuide(width.round(), height.round());
      final bounds = documentTextInFrame(
        recognized.blocks.map((block) => block.boundingBox),
        Rect.fromLTWH(guide[0] * width, guide[1] * height, guide[2] * width,
            guide[3] * height),
      );
      // "In frame" reports position only; reading the code lines is separate.
      passportContentReady = bounds != null;
      if (bounds == null || !_documentContentReady(recognized)) {
        stablePassportFrames = 0;
        previousPassportBounds = bounds;
        passportMessage = bounds == null
            ? _documentContentMessage()
            : _documentReadingMessage();
        if (mounted) setState(() {});
        return;
      }
      final documentBounds = bounds;
      final previous = previousPassportBounds;
      final steady = previous != null &&
          (previous.center.dx - documentBounds.center.dx).abs() / width < .03 &&
          (previous.center.dy - documentBounds.center.dy).abs() / height <
              .03 &&
          (previous.width - documentBounds.width).abs() / width < .04;
      previousPassportBounds = documentBounds;

      stablePassportFrames = previous == null
          ? 1
          : steady
              ? stablePassportFrames + 1
              : 1;
      passportMessage = stablePassportFrames >= 2
          ? t('Perfect. Hold still…', 'ممتاز. ابقَ ثابتاً…')
          : switch (kind) {
              CaptureKind.nationalIdFront =>
                t('Card front in view', 'الوجه الأمامي ظاهر'),
              CaptureKind.nationalIdBack =>
                t('Card back in view', 'الوجه الخلفي ظاهر'),
              _ => t('Passport detected', 'تم اكتشاف جواز السفر'),
            };
      if (mounted) setState(() {});

      if (stablePassportFrames >= 2) {
        autoCapturing = true;
        await _capture();
      }
    } catch (e) {
      stablePassportFrames = 0;
      passportFrameQualityGood = false;
      passportContentReady = false;
      passportMessage = kind == CaptureKind.passport
          ? t('Unable to read the passport. Reposition it.',
              'تعذرت قراءة جواز السفر. أعد وضعه.')
          : t('Unable to read the card. Reposition it.',
              'تعذرت قراءة البطاقة. أعد وضعها.');
      if (mounted) setState(() {});
    } finally {
      if (generation == cameraGeneration) processingFrame = false;
    }
  }

  Future<void> _startGuidedLiveness() async {
    faceDetector = NativeFaceDetector();
    activeLivenessChallenge = null;
    livenessFrames = [];
    lastLivenessFrameSampleMs = 0;
    try {
      activeLivenessChallenge =
          await widget.controller.requestLivenessChallenge();
    } catch (_) {
      activeLivenessChallenge = null;
    }
    liveness = LivenessTracker(
      steps: activeLivenessChallenge?.steps ?? const ['left', 'right', 'blink'],
    );
    manualCaptureAvailable = false;
    livenessFallbackActive = false;
    autoCapturing = false;
    captureAccepted = false;
    _livenessManualMessage = '';
    stableSelfieLightingFrames = 0;
    missingFaceFrames = 0;
    selfieLightingReady = false;

    livenessTimer?.cancel();
    livenessTimer = Timer(
      const Duration(seconds: 30),
      () => unawaited(_enableManualSelfieCapture(t(
        'Guided liveness is unavailable. Capture your selfie manually.',
        'التحقق الحيوي الموجّه غير متاح. التقط صورتك الشخصية يدوياً.',
      ))),
    );
    await camera!.startImageStream(_processLivenessFrame);
  }

  Future<Uint8List?> _encodeLivenessFrame(CameraImage image) async {
    try {
      final srcW = image.width;
      final srcH = image.height;
      if (srcW < 32 || srcH < 32 || image.planes.isEmpty) return null;
      const targetMaxW = 240;
      final step = math.max(1, srcW ~/ targetMaxW);
      final outW = srcW ~/ step;
      final outH = srcH ~/ step;
      if (outW < 16 || outH < 16) return null;
      final rgb = Uint8List(outW * outH * 3);

      if (image.planes.length == 1) {
        // iOS BGRA8888
        final plane = image.planes[0];
        final bytes = plane.bytes;
        final rowStride = plane.bytesPerRow;
        var out = 0;
        for (var y = 0; y < outH; y++) {
          final sy = y * step;
          final rowOffset = sy * rowStride;
          for (var x = 0; x < outW; x++) {
            final idx = rowOffset + (x * step) * 4;
            if (idx + 3 >= bytes.length) return null;
            rgb[out++] = bytes[idx + 2]; // R
            rgb[out++] = bytes[idx + 1]; // G
            rgb[out++] = bytes[idx]; // B
          }
        }
      } else if (image.planes.length >= 3) {
        // Android YUV420
        final yPlane = image.planes[0];
        final uPlane = image.planes[1];
        final vPlane = image.planes[2];
        final yBytes = yPlane.bytes;
        final uBytes = uPlane.bytes;
        final vBytes = vPlane.bytes;
        final uPixelStride = uPlane.bytesPerPixel ?? 1;
        final vPixelStride = vPlane.bytesPerPixel ?? 1;
        var out = 0;
        for (var y = 0; y < outH; y++) {
          final sy = y * step;
          final uvRow = (sy >> 1);
          for (var x = 0; x < outW; x++) {
            final sx = x * step;
            final yIdx = sy * yPlane.bytesPerRow + sx;
            final uvCol = (sx >> 1);
            final uIdx = uvRow * uPlane.bytesPerRow + uvCol * uPixelStride;
            final vIdx = uvRow * vPlane.bytesPerRow + uvCol * vPixelStride;
            if (yIdx >= yBytes.length ||
                uIdx >= uBytes.length ||
                vIdx >= vBytes.length) return null;
            final yp = yBytes[yIdx];
            final up = uBytes[uIdx] - 128;
            final vp = vBytes[vIdx] - 128;
            rgb[out++] = (yp + (1.402 * vp)).round().clamp(0, 255);
            rgb[out++] =
                (yp - (0.344136 * up) - (0.714136 * vp)).round().clamp(0, 255);
            rgb[out++] = (yp + (1.772 * up)).round().clamp(0, 255);
          }
        }
      } else {
        return null;
      }

      return await Isolate.run(
        () => BaselineJpegEncoder.encodeRgb(
          rgb,
          width: outW,
          height: outH,
          quality: 75,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  int _inputImageRotationDegrees() {
    final activeCamera = camera!;
    if (Platform.isIOS) {
      final sensor = activeCamera.description.sensorOrientation;
      return (sensor == 90 || sensor == 180 || sensor == 270) ? sensor : 0;
    }
    const orientationDegrees = {
      DeviceOrientation.portraitUp: 0,
      DeviceOrientation.landscapeLeft: 90,
      DeviceOrientation.portraitDown: 180,
      DeviceOrientation.landscapeRight: 270,
    };
    final deviceRotation =
        orientationDegrees[activeCamera.value.deviceOrientation] ?? 0;
    final sensor = activeCamera.description.sensorOrientation;
    final degrees =
        activeCamera.description.lensDirection == CameraLensDirection.front
            ? (sensor + deviceRotation) % 360
            : (sensor - deviceRotation + 360) % 360;
    return (degrees == 90 || degrees == 180 || degrees == 270) ? degrees : 0;
  }

  Future<void> _enableManualSelfieCapture(String message) async {
    livenessTimer?.cancel();
    final activeCamera = camera;
    if (activeCamera == null) return;
    if (activeCamera.value.isStreamingImages) {
      await activeCamera.stopImageStream().catchError((_) {});
    }
    await faceDetector?.close().catchError((_) {});
    faceDetector = null;
    liveness = const LivenessTracker(complete: true);
    if (mounted) {
      setState(() {
        manualCaptureAvailable = true;
        livenessFallbackActive =
            !widget.controller.configuration.disableLiveness;
        _livenessManualMessage = message;
      });
    }
  }

  Future<void> _processLivenessFrame(CameraImage image) async {
    if (processingFrame ||
        liveness.complete ||
        faceDetector == null ||
        camera == null) return;
    processingFrame = true;
    final generation = cameraGeneration;
    try {
      final input = _cameraInputImage(image);
      if (input == null) {
        await _enableManualSelfieCapture(t(
          'Guided liveness is unavailable on this camera. Capture your selfie manually.',
          'التحقق الحيوي الموجّه غير متاح على هذه الكاميرا. التقط صورتك الشخصية يدوياً.',
        ));
        return;
      }
      final faces = await faceDetector!.processImage(input);
      if (!mounted) return;
      if (faces.length != 1) {
        if (faces.isEmpty) {
          missingFaceFrames++;
          if (missingFaceFrames >= 6) {
            setState(() => _livenessManualMessage = t(
                'Face temporarily lost. Look toward the camera and keep your face inside the frame.',
                'فُقد تتبع الوجه مؤقتاً. انظر نحو الكاميرا وأبقِ وجهك داخل الإطار.'));
          }
        } else {
          missingFaceFrames = 0;
          setState(() => _livenessManualMessage =
              t('Only one face may be visible.', 'يجب أن يظهر وجه واحد فقط.'));
        }
        return;
      }

      missingFaceFrames = 0;
      _livenessManualMessage = '';

      final face = faces.single;
      final rotation = _inputImageRotationDegrees();
      final rotated = rotation == 90 || rotation == 270;
      final frameWidth =
          rotated ? image.height.toDouble() : image.width.toDouble();
      final frameHeight =
          rotated ? image.width.toDouble() : image.height.toDouble();
      final faceCenterX = face.boundingBox.center.dx / frameWidth;
      final faceCenterY = face.boundingBox.center.dy / frameHeight;
      final faceWidth = face.boundingBox.width / frameWidth;
      final alignmentToleranceX = liveness.step == 0 ? .22 : .34;
      final alignmentToleranceY = liveness.step == 0 ? .25 : .34;
      final aligned = (faceCenterX - .5).abs() < alignmentToleranceX &&
          (faceCenterY - .5).abs() < alignmentToleranceY &&
          faceWidth > (liveness.step == 0 ? .18 : .13) &&
          faceWidth < .82;
      if (!aligned) {
        stableSelfieLightingFrames = 0;
        setState(() => _livenessManualMessage = t(
              'Move your face into the center of the frame.',
              'حرّك وجهك إلى منتصف الإطار.',
            ));
        return;
      }
      final plane = image.planes.first;
      final quarterTurns = switch (rotation) {
        90 => 1,
        180 => 2,
        270 => 3,
        _ => 0,
      };
      final exposure = analyzeSelfieExposure(
        bytes: plane.bytes,
        width: image.width,
        height: image.height,
        rowStride: plane.bytesPerRow,
        pixelStride: plane.bytesPerPixel ?? 1,
        quarterTurns: quarterTurns,
        bgra: Platform.isIOS,
        faceLeft: face.boundingBox.left / frameWidth,
        faceTop: face.boundingBox.top / frameHeight,
        faceRight: face.boundingBox.right / frameWidth,
        faceBottom: face.boundingBox.bottom / frameHeight,
      );
      if (exposure.strongBacklight) {
        stableSelfieLightingFrames = 0;
        setState(() => _livenessManualMessage = t(
              'Strong backlight detected. Face the light and move away from bright windows.',
              'تم اكتشاف إضاءة خلفية قوية. واجه مصدر الضوء وابتعد عن النوافذ الساطعة.',
            ));
        return;
      }
      if (!selfieLightingReady) {
        stableSelfieLightingFrames++;
        if (stableSelfieLightingFrames < 3) {
          _livenessManualMessage = t('Checking lighting… Hold still.',
              'جارٍ فحص الإضاءة… ابقَ ثابتاً.');
        } else {
          selfieLightingReady = true;
          _livenessManualMessage = '';
        }
      }
      final yaw = face.headEulerAngleY ?? 0;
      final double? eyesOpen = face.leftEyeOpenProbability != null &&
              face.rightEyeOpenProbability != null
          ? (face.leftEyeOpenProbability! + face.rightEyeOpenProbability!) / 2
          : null;

      final nextLiveness = liveness.advanceFrame(yaw: yaw, eyesOpen: eyesOpen);

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final shouldSample = activeLivenessChallenge != null &&
          livenessFrames.length < 24 &&
          (nowMs - lastLivenessFrameSampleMs >= 200 ||
              nextLiveness.step != liveness.step ||
              nextLiveness.complete);
      if (shouldSample) {
        lastLivenessFrameSampleMs = nowMs;
        final encoded = await _encodeLivenessFrame(image);
        if (encoded != null && mounted && generation == cameraGeneration) {
          livenessFrames.add(encoded);
        }
      }

      if (nextLiveness.complete && !liveness.complete) {
        livenessTimer?.cancel();
        await camera?.stopImageStream();
        autoCapturing = true;
        liveness = nextLiveness;
        if (mounted) setState(() {});
        await _capture();
        return;
      }

      if (liveness.step != nextLiveness.step ||
          liveness.stableFrames != nextLiveness.stableFrames) {
        liveness = nextLiveness;
        if (mounted) setState(() {});
      }
    } catch (_) {
      if (generation == cameraGeneration) {
        await _enableManualSelfieCapture(t(
          'Guided liveness stopped. Capture your selfie manually.',
          'توقف التحقق الحيوي الموجّه. التقط صورتك الشخصية يدوياً.',
        ));
      }
    } finally {
      if (generation == cameraGeneration) processingFrame = false;
    }
  }

  Future<void> _capture() async {
    if (camera == null || capturingPhoto) return;
    final generation = cameraGeneration;
    passportFallbackTimer?.cancel();
    if (kind == CaptureKind.selfie &&
        !widget.controller.configuration.disableLiveness &&
        !liveness.complete) return;
    try {
      final continueAfterSelfie = kind == CaptureKind.selfie;
      final wasAutoCaptured = autoCapturing;
      final activeCamera = camera!;
      if (mounted) {
        setState(() => capturingPhoto = true);
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!mounted || generation != cameraGeneration || camera != activeCamera) return;
      if (activeCamera.value.isStreamingImages) {
        await activeCamera.stopImageStream();
      }
      if (!mounted || generation != cameraGeneration || camera != activeCamera) return;
      final file = await activeCamera.takePicture();
      final original = await file.readAsBytes();
      if (kind!.isDocument) await _checkDocumentPhoto(original);
      if (!mounted || generation != cameraGeneration || camera != activeCamera) return;
      final viewport = captureViewportSize;
      final captureKind = kind!;
      final frame = captureKind.isDocument
          ? documentFrameForSize(viewport, captureKind)
          : faceFrameForSize(viewport);
      // Preserve the full original camera scene for document screening. Guide
      // crops can remove the surrounding phone bezel or printed-sheet edges.
      // Selfie framing and all biometric processing remain unchanged.
      final prepared = await prepareCapturedImage(
        bytes: original,
        kind: captureKind,
        viewportSize: viewport,
        frame: frame,
      );
      final bytes = prepared.bytes;
      documentFrames = [];
      if (captureKind.isDocument) {
        // Three source-bound views per document surface (each ID side too).
        final views = <Uint8List>[bytes];
        final instructions = captureKind == CaptureKind.passport
            ? [
                t('Keep all edges and some surroundings visible. Tilt the original passport upward slightly.',
                    'أبقِ جميع الحواف وبعض المحيط ظاهرًا. أمل جواز السفر الأصلي إلى أعلى قليلًا.'),
                t('Now tilt the passport downward slightly, keeping all edges visible.',
                    'الآن أمل جواز السفر إلى أسفل قليلًا مع إظهار جميع الحواف.'),
              ]
            : [
                t('Keep all edges and some surroundings visible. Tilt the original ${_docNoun(captureKind)} upward slightly.',
                    'أبقِ جميع الحواف وبعض المحيط ظاهرًا. أمل ${_docNoun(captureKind)} الأصلية إلى أعلى قليلًا.'),
                t('Now tilt ${_docNoun(captureKind)} downward slightly, keeping all edges visible.',
                    'الآن أمل ${_docNoun(captureKind)} إلى أسفل قليلًا مع إظهار جميع الحواف.'),
              ];
        for (final instruction in instructions) {
          if (!mounted) return;
          setState(() => documentCaptureInstruction = instruction);
          await Future<void>.delayed(const Duration(milliseconds: 2000));
          if (!mounted || generation != cameraGeneration || camera != activeCamera) return;
          final view = await activeCamera.takePicture();
          final raw = await view.readAsBytes();
          views.add((await prepareCapturedImage(
            bytes: raw,
            kind: captureKind,
            viewportSize: viewport,
            frame: frame,
          ))
              .bytes);
        }
        if (views.any((frame) => frame.length > 2 * 1024 * 1024)) {
          throw SecureIdentityException(
              code: _localizedErrorCode,
              t('Document views are too large. Retake in even lighting with all edges and some surroundings visible.',
                  'صور الوثيقة كبيرة جدًا. أعد الالتقاط بإضاءة متوازنة مع إظهار جميع الحواف وبعض المحيط.'));
        }
        documentFrames = views;
      }
      documentCaptureInstruction = null;
      await activeCamera.dispose();
      camera = null;
      await faceDetector?.close();
      faceDetector = null;
      await passportRecognizer?.close();
      passportRecognizer = null;
      if (mounted) {
        setState(() {
          preview = bytes;
          previewContentType = prepared.contentType;
          autoCapturing = false;
          capturingPhoto = false;
          if (continueAfterSelfie) page = 4;
        });
        await _accept(autoCaptured: wasAutoCaptured);
      }
    } catch (e) {
      // Stop all tracks on failure. The existing retry action reopens guidance;
      // never keep a hidden camera/analysis stream running behind the error.
      if (!mounted || generation != cameraGeneration) return;
      final failedKind = kind;
      if (failedKind?.isDocument == true) {
        await _closeCamera();
      }
      if (mounted) {
        setState(() {
          autoCapturing = false;
          capturingPhoto = false;
          documentCaptureInstruction = null;
          documentFrames = [];
          error = _safeError(e, _ErrorStage.capture);
        });
      }
    }
  }

  Future<void> _accept({bool autoCaptured = false}) async {
    if (preview == null || kind == null) return;
    setState(() => busy = true);
    try {
      await widget.controller.upload(CaptureAsset(
        kind: kind!,
        jpeg: preview!,
        contentType: previewContentType,
        documentFrames: kind!.isDocument ? documentFrames : const [],
        livenessChallengeToken: kind == CaptureKind.selfie
            ? activeLivenessChallenge?.challengeToken
            : null,
        livenessFrames: kind == CaptureKind.selfie && livenessFrames.length >= 12
            ? List<Uint8List>.from(livenessFrames)
            : const [],
      ));
      preview = null;
      documentFrames = [];
      livenessFrames = [];
      activeLivenessChallenge = null;
      if (autoCaptured) {
        captureAccepted = true;
        await SystemSound.play(SystemSoundType.click);
        await HapticFeedback.mediumImpact();
        if (mounted) setState(() {});
        await Future<void>.delayed(const Duration(milliseconds: 900));
        captureAccepted = false;
      }
      final sequence = documentSequence;
      final index = sequence.indexOf(kind!);
      if (index >= 0 && index < sequence.length - 1) {
        // Front accepted: the back side is required before the selfie.
        await _openCamera(sequence[index + 1]);
      } else if (kind!.isDocument) {
        if (widget.controller.configuration.showHelpScreens) {
          page = 3;
        } else {
          await _openCamera(CaptureKind.selfie);
        }
      } else {
        page = 4;
        unawaited(widget.controller.submit().catchError((e) {
          if (mounted)
            setState(() => error = _safeError(e, _ErrorStage.submit));
        }));
      }
    } catch (e) {
      error = _safeError(e, _ErrorStage.upload);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _restartGuidedLiveness() async {
    if (widget.controller.configuration.disableLiveness) return;
    setState(() => busy = true);
    await _closeCamera();
    manualCaptureAvailable = false;
    livenessFallbackActive = false;
    liveness = const LivenessTracker();
    stableSelfieLightingFrames = 0;
    missingFaceFrames = 0;
    selfieLightingReady = false;
    _livenessManualMessage = '';
    autoCapturing = false;
    capturingPhoto = false;
    error = null;
    await _openCamera(CaptureKind.selfie);
    if (mounted) setState(() => busy = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    captureRecordingTimer?.cancel();
    statusSubscription?.cancel();
    livenessTimer?.cancel();
    passportFallbackTimer?.cancel();
    faceDetector?.close();
    passportRecognizer?.close();
    camera?.dispose();
    unawaited(captureProtection.dispose().catchError((_) {
      debugPrint('VEYRA capture protection: cleanup failed');
    }));
    super.dispose();
  }

  Future<void> _cancel() async {
    setState(() => busy = true);
    try {
      await _closeCamera();
      await widget.controller.cancel();
      if (mounted)
        setState(() {
          page = 5;
          busy = false;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          error = _safeError(e, _ErrorStage.cancel);
          busy = false;
        });
    }
  }

  Color _effectiveTextColor(Color background, Color configuredText) {
    final l1 = background.computeLuminance();
    final l2 = configuredText.computeLuminance();
    final contrast = (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
    if (contrast >= 4.5) return configuredText;
    return l1 > 0.5 ? Colors.black : Colors.white;
  }

  ButtonStyle _brandedButtonStyle() {
    final appearance = widget.controller.configuration.appearance;
    final bgColor = Color(appearance.primaryColor.value);
    final configuredFg = Color(appearance.textColor.value);
    final effectiveFg = _effectiveTextColor(bgColor, configuredFg);
    return FilledButton.styleFrom(
      backgroundColor: bgColor,
      foregroundColor: effectiveFg,
      textStyle: TextStyle(
        fontFamily: appearance.fontFamily,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(appearance.borderRadius),
      ),
    );
  }

  ThemeData _flowTheme(BuildContext context) {
    final appearance = widget.controller.configuration.appearance;
    final background = Color(appearance.backgroundColor.value);
    final foreground = _effectiveTextColor(
      background,
      Color(appearance.textColor.value),
    );
    final scheme = ColorScheme.fromSeed(
      seedColor: Color(appearance.primaryColor.value),
      brightness: darkMode ? Brightness.dark : Brightness.light,
      surface: background,
    );
    final textTheme = Theme.of(context).textTheme.apply(
          bodyColor: foreground,
          displayColor: foreground,
          fontFamily: appearance.fontFamily,
        );
    final primaryTextTheme = Theme.of(context).primaryTextTheme.apply(
          bodyColor: foreground,
          displayColor: foreground,
          fontFamily: appearance.fontFamily,
        );
    return Theme.of(context).copyWith(
      brightness: darkMode ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: background,
      colorScheme: scheme,
      canvasColor: background,
      cardColor: background,
      textTheme: textTheme,
      primaryTextTheme: primaryTextTheme,
      iconTheme: IconThemeData(color: foreground),
      primaryIconTheme: IconThemeData(color: foreground),
      listTileTheme: ListTileThemeData(
        textColor: foreground,
        iconColor: foreground,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: foreground,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Theme(
        data: _flowTheme(context),
        child: PopScope(
          canPop: page == 5,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_handleBack());
          },
          child: Scaffold(
            body: SafeArea(
              child: Stack(
                children: [
                  _body(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Dim scrim over the live camera context outside the guide (dark in both
  /// themes so overlay text keeps contrast against arbitrary scenes).
  static const cameraScrimColor = Color(0x99050709);

  /// Camera chrome uses dark-scrim tokens with the client brand colors.
  VeyraTheme get cameraTheme =>
      VeyraTheme.camera(widget.controller.configuration.appearance,
          locale: locale);

  static const _localizedErrorCode = 'sdk_localized_message';

  /// Applicant-safe, translated message. Raw exception text (which can include
  /// URLs, paths or tokens) is never shown; only its type is logged.
  String _safeError(Object e, _ErrorStage stage) {
    if (e is SecureIdentityException && e.code == _localizedErrorCode) {
      return e.message;
    }
    debugPrint('VEYRA ${stage.name} error: ${e.runtimeType}');
    return switch (stage) {
      _ErrorStage.start => t(
          'We could not start verification. Check your connection and try again.',
          'تعذر بدء التحقق. تحقق من اتصالك وحاول مرة أخرى.'),
      _ErrorStage.camera => t(
          'The camera could not start. Close other apps using the camera and try again.',
          'تعذر تشغيل الكاميرا. أغلق التطبيقات الأخرى التي تستخدم الكاميرا وحاول مرة أخرى.'),
      _ErrorStage.capture => t(
          'The photo could not be taken. Hold steady in good light and try again.',
          'تعذر التقاط الصورة. ثبّت الهاتف في إضاءة جيدة وحاول مرة أخرى.'),
      _ErrorStage.upload => t(
          'Your photo did not upload. Check your connection and try again.',
          'لم يتم رفع صورتك. تحقق من اتصالك وحاول مرة أخرى.'),
      _ErrorStage.submit => t(
          'We could not submit your verification. Check your connection and try again.',
          'تعذر إرسال طلب التحقق. تحقق من اتصالك وحاول مرة أخرى.'),
      _ErrorStage.cancel => t(
          'We could not cancel right now. Check your connection and try again.',
          'تعذر الإلغاء الآن. تحقق من اتصالك وحاول مرة أخرى.'),
    };
  }

  VeyraTheme get veyra =>
      VeyraTheme.fromAppearance(widget.controller.configuration.appearance,
          locale: locale);

  Future<void> _agreeConsent() async {
    setState(() {
      consentBusy = true;
      consentError = null;
    });
    try {
      // Server-recorded consent event; never accepted locally only.
      await widget.controller.consent();
      if (!mounted) return;
      final status = await Permission.camera.status;
      if (!mounted) return;
      setState(() {
        consentBusy = false;
        page = 7;
        permissionDenied = false;
      });
      if (status.isGranted) await _continueAfterPermission();
    } catch (e) {
      if (mounted) {
        setState(() {
          consentBusy = false;
          consentError = t(
              'We could not record your consent. Check your connection and try again.',
              'تعذر تسجيل موافقتك. تحقق من اتصالك وحاول مرة أخرى.');
        });
      }
    }
  }

  Future<void> _continueAfterPermission() async {
    if (widget.controller.configuration.showHelpScreens) {
      setState(() => page = 1);
    } else {
      await _openFirstDocument();
    }
  }

  Future<void> _requestCameraPermission() async {
    // The native OS dialog is shown by permission_handler.
    final status = await Permission.camera.request();
    if (!mounted) return;
    if (status.isGranted) {
      setState(() => permissionDenied = false);
      if (kind != null) {
        await _openCamera(kind!);
      } else {
        await _continueAfterPermission();
      }
    } else {
      setState(() => permissionDenied = true);
    }
  }

  String _cameraTitle() => switch (kind) {
        CaptureKind.nationalIdFront =>
          t('ID Scanning \u00b7 Front', 'مسح الهوية \u00b7 الوجه الأمامي'),
        CaptureKind.nationalIdBack =>
          t('ID Scanning \u00b7 Back', 'مسح الهوية \u00b7 الوجه الخلفي'),
        CaptureKind.passport => t('Passport Scanning', 'مسح جواز السفر'),
        _ => t('Face check', 'فحص الوجه'),
      };

  List<VeyraDetail> _resultDetails(VeyraOutcome outcome) {
    final details = <VeyraDetail>[];
    if (outcome != VeyraOutcome.approved && outcome != VeyraOutcome.pending) {
      return details;
    }
    details.add(VeyraDetail(t('Document', 'الوثيقة'),
        veyraDocumentName(veyra, widget.controller.documentType)));
    final raw = widget.controller.result?.result;
    if (raw is! Map) return details;
    final summary = raw['summary'] is Map ? raw['summary'] as Map : null;
    final biometric =
        summary?['biometric'] is Map ? summary!['biometric'] as Map : null;
    final liveness = summary?['liveness'];
    final livenessValue = liveness is Map ? liveness['status'] : liveness;
    if (livenessValue != null && livenessValue.toString().trim().isNotEmpty) {
      details
          .add(VeyraDetail(t('Liveness', 'الحيوية'), livenessValue.toString()));
    }
    final match = biometric?['matchLevel'];
    if (match != null && match.toString().trim().isNotEmpty) {
      details
          .add(VeyraDetail(t('Face match', 'مطابقة الوجه'), match.toString()));
    }
    if (widget.controller.configuration.showResultSummary) {
      final document =
          summary?['document'] is Map ? summary!['document'] as Map : null;
      void add(String en, String ar, Object? value) {
        if (value != null && value.toString().trim().isNotEmpty) {
          details.add(VeyraDetail(t(en, ar), value.toString()));
        }
      }

      add('Decision', 'القرار', raw['decision']);
      add('Reason', 'السبب', raw['reason']);
      if (document != null) {
        add('Name', 'الاسم', document['fullNameEnglish']);
        add('Name (Arabic)', 'الاسم بالعربية', document['fullNameArabic']);
        add('Document No.', 'رقم الوثيقة',
            document['documentNumber'] ?? document['passportNumber']);
        add('Nationality', 'الجنسية', document['nationality']);
        add('Date of birth', 'تاريخ الميلاد', document['dateOfBirth']);
        add('Expiry', 'تاريخ الانتهاء', document['dateOfExpiry']);
      }
      add('Match score', 'درجة المطابقة', biometric?['matchScore']);
    }
    return details;
  }

  Widget _body() {
    final theme = veyra;
    if (recordingDetected) {
      return VeyraRetryScreen(
        theme: theme,
        kind: VeyraRetryKind.general,
        title: t('Screen recording detected', 'تم رصد تسجيل الشاشة'),
        detail: t('Stop screen recording or sharing to display verification.',
            'أوقف تسجيل الشاشة أو مشاركتها لعرض عملية التحقق.'),
      );
    }
    if (captureProtectionBlocked) {
      return VeyraRetryScreen(
        theme: theme,
        kind: VeyraRetryKind.general,
        title: t('Screen protection unavailable', 'حماية الشاشة غير متاحة'),
        detail: error,
        onRetry: () => Navigator.of(context).pop(),
        retryLabel: t('Close', 'إغلاق'),
      );
    }
    if (busy && page == 0) {
      return VeyraLoadingScreen(theme: theme);
    }
    if (error != null) {
      final cameraStage = page == 2 && kind != null && page != 4;
      return VeyraRetryScreen(
        theme: theme,
        kind: !cameraStage
            ? VeyraRetryKind.general
            : kind == CaptureKind.selfie
                ? VeyraRetryKind.liveness
                : VeyraRetryKind.document,
        detail: error,
        onRetry: () {
          setState(() => error = null);
          if (page == 4) {
            unawaited(widget.controller.submit().catchError((e) {
              if (mounted)
                setState(() => error = _safeError(e, _ErrorStage.submit));
            }));
          } else if (cameraStage && preview != null) {
            unawaited(_accept());
          } else if (cameraStage && camera == null) {
            unawaited(_openCamera(kind!));
          }
        },
        onSecondary: widget.controller.configuration.allowCancel && page != 5
            ? () => unawaited(_handleBack())
            : null,
      );
    }
    if (captureAccepted) {
      return ColoredBox(
        color: theme.background,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              VeyraEmblem(
                theme: theme,
                color: theme.primaryInk,
                child: Icon(Icons.check_rounded,
                    size: 60, color: theme.primaryInk),
              ),
              const SizedBox(height: 24),
              Text(
                switch (kind) {
                  CaptureKind.passport =>
                    t('Passport captured', 'تم التقاط جواز السفر'),
                  CaptureKind.nationalIdFront =>
                    t('Card front captured', 'تم التقاط الوجه الأمامي'),
                  CaptureKind.nationalIdBack =>
                    t('Card back captured', 'تم التقاط الوجه الخلفي'),
                  _ => t('Selfie captured', 'تم التقاط الصورة الشخصية'),
                },
                style: theme.heading,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    if (camera != null && camera!.value.isInitialized) {
      return _cameraView(cameraTheme);
    }
    if (busy && preview != null) {
      return VeyraLoadingScreen(theme: theme);
    }
    switch (page) {
      case 0:
        return VeyraWelcomeScreen(
          theme: theme,
          documentType: widget.controller.documentType,
          onStart: () => setState(() {
            consentError = null;
            page = 6;
          }),
          onCancel: widget.controller.configuration.allowCancel
              ? () => unawaited(_cancel())
              : null,
        );
      case 6:
        return VeyraConsentScreen(
          theme: theme,
          busy: consentBusy,
          error: consentError,
          onAgree: _agreeConsent,
          consentText: widget.controller.configuration.consentText,
          onOpenTerms: widget.controller.configuration.onOpenTerms,
          onDecline: widget.controller.configuration.allowCancel
              ? () => unawaited(_handleBack())
              : null,
        );
      case 7:
        return VeyraPermissionScreen(
          theme: theme,
          denied: permissionDenied,
          onAllow: () => unawaited(_requestCameraPermission()),
          onOpenSettings: () => unawaited(openAppSettings()),
          onNotNow: widget.controller.configuration.allowCancel
              ? () => unawaited(_handleBack())
              : null,
        );
      case 1:
        return _passportHelp();
      case 3:
        return _selfieHelp();
      case 4:
        return VeyraProcessingScreen(
          theme: theme,
          processingStage: widget.controller.session?.processingStage,
        );
      case 5:
        final outcome = veyraOutcomeFor(widget.controller.result?.status);
        if (outcome == null) {
          return VeyraProcessingScreen(
            theme: theme,
            processingStage: widget.controller.session?.processingStage,
          );
        }
        return VeyraResultScreen(
          theme: theme,
          outcome: outcome,
          rejectionReason: veyraResultRejectionReason(widget.controller.result?.result),
          reference: outcome == VeyraOutcome.pending ||
                  outcome == VeyraOutcome.approved ||
                  outcome == VeyraOutcome.rejected
              ? widget.controller.result?.caseId
              : null,
          details: _resultDetails(outcome),
          onDone: _finish,
        );
    }
    return ColoredBox(color: theme.background);
  }

  Widget _cameraView(VeyraTheme theme) {
    final passportCapture = documentCapture;
    final guidedLiveness = kind == CaptureKind.selfie &&
        !widget.controller.configuration.disableLiveness &&
        !manualCaptureAvailable;
    final view = Directionality(
      textDirection: theme.direction,
      child: LayoutBuilder(builder: (context, constraints) {
        captureViewportSize = constraints.biggest;
        final frame = passportCapture
            ? documentFrameForSize(constraints.biggest, kind!)
            : faceFrameForSize(constraints.biggest);
        final previewSize = camera!.value.previewSize;
        final message = passportCapture ? passportMessage : _livenessMessage();
        return Stack(
          children: [
            Positioned.fill(
              child: previewSize == null
                  ? CameraPreview(camera!)
                  : ClipRect(
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: previewSize.height,
                          height: previewSize.width,
                          child: CameraPreview(camera!),
                        ),
                      ),
                    ),
            ),
            if (!passportCapture)
              const Positioned.fill(child: VeyraSelfieBackdropBlur()),
            Positioned.fill(
              child: CustomPaint(
                painter: passportCapture
                    ? VeyraDocumentGuidePainter(
                        kind: kind!,
                        accepted: captureAccepted,
                        progress: (stablePassportFrames / 2.0).clamp(0.0, 1.0),
                        primaryColor: theme.primary,
                        maskColor: cameraScrimColor,
                        guideColor: theme.foreground,
                        borderRadius: theme.radius,
                      )
                    : VeyraFaceGuidePainter(
                        accepted: captureAccepted,
                        progress: liveness.progress,
                        primaryColor: theme.primary,
                        onPrimaryColor: theme.onPrimary,
                        maskColor: cameraScrimColor,
                        guideColor: theme.foreground,
                        direction: liveness.messageKey == 'left'
                            ? 'left'
                            : liveness.messageKey == 'right'
                                ? 'right'
                                : null,
                      ),
              ),
            ),
            Positioned(
              top: 24,
              left: 20,
              right: 20,
              child: VeyraCameraTitle(
                  text: _cameraTitle(), color: theme.foreground),
            ),
            Positioned(
              top: frame.bottom + (passportCapture ? 36 : 28),
              left: 20,
              right: 20,
              child: Center(
                child: passportCapture
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          VeyraDocumentStatusChips(
                            theme: theme,
                            inFrame: captureAccepted || passportContentReady,
                            noGlare: captureAccepted ||
                                passportFrameQualityGood ||
                                (lastDocumentQualityIssue != null &&
                                    lastDocumentQualityIssue !=
                                        DocumentQualityIssue.reflection &&
                                    lastDocumentQualityIssue !=
                                        DocumentQualityIssue.dark &&
                                    lastDocumentQualityIssue !=
                                        DocumentQualityIssue.unavailable),
                            sharp: captureAccepted ||
                                (passportFrameQualityGood &&
                                    lastDocumentQualityIssue !=
                                        DocumentQualityIssue.focus &&
                                    lastDocumentQualityIssue !=
                                        DocumentQualityIssue.portrait &&
                                    lastDocumentQualityIssue !=
                                        DocumentQualityIssue.resolution),
                          ),
                          if (message.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            VeyraHintPill(
                                theme: theme,
                                text: message,
                                success: captureAccepted),
                          ],
                        ],
                      )
                    : VeyraLivenessPrompt(
                        theme: theme,
                        instruction: message,
                        step: guidedLiveness && !liveness.complete
                            ? liveness.step + 1
                            : null,
                      ),
              ),
            ),
            if (manualCaptureAvailable)
              Positioned(
                bottom: 32,
                left: 24,
                right: 24,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (livenessFallbackActive)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: VeyraQuietButton(
                          theme: theme,
                          label: t('Restart face check', 'إعادة فحص الوجه'),
                          onPressed:
                              busy ? null : () => _restartGuidedLiveness(),
                        ),
                      ),
                    VeyraShutterButton(
                      theme: theme,
                      semanticLabel: t('Capture', 'التقاط'),
                      onPressed: manualCaptureEnabled ? () => _capture() : null,
                    ),
                  ],
                ),
              ),
            if (capturingPhoto)
              Positioned.fill(
                child: ColoredBox(
                  color: theme.background,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          VeyraProgressRing(theme: theme, size: 88),
                          const SizedBox(height: 24),
                          Text(
                            documentCaptureInstruction ??
                                t('Capturing a clear photo\u2026',
                                    'جارٍ التقاط صورة واضحة\u2026'),
                            style: theme.label.copyWith(
                                color: theme.foreground,
                                fontWeight: FontWeight.w700),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      }),
    );
    return theme.fontFamily == null
        ? view
        : DefaultTextStyle.merge(
            style: TextStyle(fontFamily: theme.fontFamily),
            child: view,
          );
  }

  Widget _exampleCard(
      {required bool correct,
      required IconData icon,
      required String labelEn,
      required String labelAr}) {
    final color = correct
        ? (darkMode ? Colors.greenAccent.shade400 : Colors.green.shade700)
        : (darkMode ? Colors.redAccent.shade100 : Colors.red.shade700);
    final bgColor = correct
        ? Colors.green.withValues(alpha: 0.1)
        : Colors.red.withValues(alpha: 0.1);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 40),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(correct ? Icons.check_circle : Icons.cancel,
                    color: color, size: 16),
                const SizedBox(width: 4),
                Flexible(
                    child: Text(t(labelEn, labelAr),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.bold,
                            fontSize: 12))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _passportHelp() {
    final titleColor = _effectiveTextColor(
        captureMaskColor, flowTextTheme.headlineSmall?.color ?? flowForeground);
    final bodyColor = _effectiveTextColor(
        captureMaskColor, flowTextTheme.bodyLarge?.color ?? flowForeground);
    final iconColor = _effectiveTextColor(captureMaskColor,
        Color(widget.controller.configuration.appearance.primaryColor.value));

    return Scaffold(
      backgroundColor: captureMaskColor,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.contact_page_outlined, size: 64, color: iconColor),
                const SizedBox(height: 24),
                Text(
                  nationalIdFlow
                      ? t('National ID Capture', 'التقاط بطاقة الهوية الوطنية')
                      : t('Passport Capture', 'التقاط جواز السفر'),
                  style: flowTextTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold, color: titleColor),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  nationalIdFlow
                      ? t('Prepare your physical ID card. You will capture the front first, then turn it over for the back.',
                          'جهّز بطاقة هويتك الفعلية. ستلتقط الوجه الأمامي أولاً ثم تقلبها لالتقاط الوجه الخلفي.')
                      : t('Please prepare the physical photo page of your passport.',
                          'يرجى تجهيز صفحة الصورة الفعلية لجواز سفرك.'),
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(color: bodyColor),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                Row(
                  children: [
                    _exampleCard(
                        correct: true,
                        icon: Icons.crop_free,
                        labelEn: 'All edges visible',
                        labelAr: 'جميع الحواف ظاهرة'),
                    const SizedBox(width: 16),
                    _exampleCard(
                        correct: false,
                        icon: Icons.blur_on,
                        labelEn: 'Avoid glare',
                        labelAr: 'تجنب الانعكاس'),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _exampleCard(
                        correct: true,
                        icon: Icons.text_snippet,
                        labelEn: nationalIdFlow ? 'Text readable' : 'MRZ clear',
                        labelAr:
                            nationalIdFlow ? 'النص مقروء' : 'النص السفلي واضح'),
                    const SizedBox(width: 16),
                    _exampleCard(
                        correct: false,
                        icon: Icons.motion_photos_off,
                        labelEn: 'Hold steady',
                        labelAr: 'ثبّت الصورة'),
                  ],
                ),
                const SizedBox(height: 48),
                FilledButton(
                  style: _brandedButtonStyle().copyWith(
                      padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(vertical: 16))),
                  onPressed: _openFirstDocument,
                  child: Text(t('Continue', 'متابعة')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _selfieHelp() {
    final titleColor = _effectiveTextColor(
        captureMaskColor, flowTextTheme.headlineSmall?.color ?? flowForeground);
    final bodyColor = _effectiveTextColor(
        captureMaskColor, flowTextTheme.bodyLarge?.color ?? flowForeground);
    final iconColor = _effectiveTextColor(captureMaskColor,
        Color(widget.controller.configuration.appearance.primaryColor.value));

    return Scaffold(
      backgroundColor: captureMaskColor,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.face, size: 64, color: iconColor),
                const SizedBox(height: 24),
                Text(
                  t('Selfie Capture', 'التقاط الصورة الشخصية'),
                  style: flowTextTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold, color: titleColor),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  t('Please prepare to take a quick selfie to confirm your identity.',
                      'يرجى الاستعداد لالتقاط صورة شخصية سريعة لتأكيد هويتك.'),
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(color: bodyColor),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                Row(
                  children: [
                    _exampleCard(
                        correct: true,
                        icon: Icons.light_mode,
                        labelEn: 'Even light',
                        labelAr: 'إضاءة جيدة'),
                    const SizedBox(width: 16),
                    _exampleCard(
                        correct: false,
                        icon: Icons.face_retouching_off,
                        labelEn: 'No sunglasses',
                        labelAr: 'بدون نظارات'),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _exampleCard(
                        correct: true,
                        icon: Icons.person_pin,
                        labelEn: 'Center face',
                        labelAr: 'في المنتصف'),
                    if (!widget.controller.configuration.disableLiveness) ...[
                      const SizedBox(width: 16),
                      _exampleCard(
                          correct: true,
                          icon: Icons.screen_rotation,
                          labelEn: 'Follow guide',
                          labelAr: 'اتبع التوجيهات'),
                    ] else ...[
                      const SizedBox(width: 16),
                      _exampleCard(
                          correct: false,
                          icon: Icons.group,
                          labelEn: 'One face only',
                          labelAr: 'وجه واحد فقط'),
                    ]
                  ],
                ),
                const SizedBox(height: 48),
                FilledButton(
                  style: _brandedButtonStyle().copyWith(
                      padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(vertical: 16))),
                  onPressed: () => _openCamera(CaptureKind.selfie),
                  child: Text(t('Continue', 'متابعة')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
