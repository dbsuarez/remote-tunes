/// The live picture of the phone's own camera behind the words (front: the singer sees themself, back: the room). Only on
/// the phone or tablet itself; it is never sent to a TV. The camera is let go when the app is left or the screen goes off,
/// and taken again on coming back. Without a camera, or when it is not allowed, the moving colours show instead.
library;

import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class CameraBackdrop extends StatefulWidget {
  const CameraBackdrop({super.key, required this.front, required this.fallback});

  /// The front camera (else the back one). With only one, that one is used.
  final bool front;

  /// Shown until the camera is ready, and when there is none.
  final Widget fallback;

  /// The cameras of the phone (a test gives its own, or none).
  static Future<List<CameraDescription>> Function() cameras = availableCameras;

  /// The camera showing now, if one is (the photo collage takes its pictures with it: a phone opens one camera at a time).
  static CameraController? live;

  @override
  State<CameraBackdrop> createState() => _CameraBackdropState();
}

class _CameraBackdropState extends State<CameraBackdrop> with WidgetsBindingObserver {
  CameraController? _c;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void didUpdateWidget(CameraBackdrop old) {
    super.didUpdateWidget(old);
    if (old.front != widget.front) unawaited(_restart());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_start());
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      unawaited(_stop());
    }
  }

  Future<void> _restart() async {
    await _stop();
    await _start();
  }

  Future<void> _start() async {
    if (_c != null || _starting) return;
    _starting = true;
    try {
      final all = await CameraBackdrop.cameras();
      if (all.isEmpty || !mounted) return;
      final want = widget.front ? CameraLensDirection.front : CameraLensDirection.back;
      final cam = all.where((c) => c.lensDirection == want).firstOrNull ?? all.first;
      // No sound: the camera is only a picture (the microphone is left alone).
      final c = CameraController(cam, ResolutionPreset.medium, enableAudio: false);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _c = c);
      CameraBackdrop.live = c;
    } catch (_) {
      // No camera, or not allowed: the fallback stays.
    } finally {
      _starting = false;
    }
  }

  Future<void> _stop() async {
    final c = _c;
    if (c == null) return;
    if (mounted) setState(() => _c = null);
    _c = null;
    if (identical(CameraBackdrop.live, c)) CameraBackdrop.live = null;
    try {
      await c.dispose();
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final c = _c;
    _c = null;
    if (identical(CameraBackdrop.live, c)) CameraBackdrop.live = null;
    if (c != null) unawaited(c.dispose().catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null || !c.value.isInitialized) return widget.fallback;
    return ValueListenableBuilder<CameraValue>(
      valueListenable: c,
      builder: (context, v, _) {
        final o = v.deviceOrientation;
        final sideways = o == DeviceOrientation.landscapeLeft || o == DeviceOrientation.landscapeRight;
        final ratio = sideways ? v.aspectRatio : 1 / v.aspectRatio;
        // Fills the screen; what does not fit is cut, as with a video set to fill.
        return ClipRect(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(width: 1000 * ratio, height: 1000, child: CameraPreview(c)),
          ),
        );
      },
    );
  }
}
