import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../michael_aura_eyes.dart';
import 'michael_plugin_capability_broker.dart';
import 'michael_plugin_hardware_host.dart';

/// Host-owned fullscreen Aura surface. Plugins can request presentation but
/// cannot inject arbitrary Flutter widgets or routes into Michael.
class MichaelAuraPresentationAdapter extends MichaelPluginHardwareAdapter {
  MichaelAuraPresentationAdapter(this.contextProvider);

  final BuildContext Function() contextProvider;
  final ValueNotifier<MichaelAuraEyeMood> _mood =
      ValueNotifier<MichaelAuraEyeMood>(MichaelAuraEyeMood.idle);
  Route<void>? _route;

  @override
  String get platform => 'android';

  @override
  Set<String> get capabilityIds => const {'ui.aura.overlay'};

  @override
  bool supportsOperation(String capabilityId, String operation) =>
      capabilityId == 'ui.aura.overlay' &&
      const {'show', 'hide', 'toggle', 'setMood'}.contains(operation);

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async =>
      capabilityId == 'ui.aura.overlay' && Platform.isAndroid
          ? MichaelCapabilityState.available
          : MichaelCapabilityState.unsupported;

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) =>
      inspectCapability(capabilityId);

  @override
  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async {
    if (capabilityId != 'ui.aura.overlay') {
      throw UnsupportedError('Unsupported presentation capability.');
    }
    switch (operation) {
      case 'show':
        _show();
        break;
      case 'hide':
        _hide();
        break;
      case 'toggle':
        if (_route?.isActive == true) {
          _hide();
        } else {
          _show();
        }
        break;
      case 'setMood':
        final mood = arguments['mood'];
        _mood.value = switch (mood) {
          'listening' => MichaelAuraEyeMood.listening,
          'thinking' => MichaelAuraEyeMood.thinking,
          'speaking' => MichaelAuraEyeMood.speaking,
          _ => MichaelAuraEyeMood.idle,
        };
        break;
    }
    return <String, dynamic>{
      'accepted': true,
      'visible': _route?.isActive == true,
      'mood': _mood.value.name,
    };
  }

  /// Open the same host-owned Aura surface from the home screen.
  void showFromHome() => _show();

  /// Keep the face in sync with the host voice state.
  void setHostMood(MichaelAuraEyeMood mood) {
    if (_mood.value != mood) _mood.value = mood;
  }

  void _show() {
    if (_route?.isActive == true) return;
    final navigator = Navigator.of(contextProvider(), rootNavigator: true);
    final route = PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, animation, secondaryAnimation) =>
          _MichaelAuraOverlayPage(mood: _mood),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    _route = route;
    unawaited(navigator.push(route).whenComplete(() {
      if (identical(_route, route)) _route = null;
    }));
  }

  void _hide() {
    final route = _route;
    if (route == null || !route.isActive) {
      _route = null;
      return;
    }
    final navigator = Navigator.of(contextProvider(), rootNavigator: true);
    navigator.removeRoute(route);
    _route = null;
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {
    _hide();
  }
}

class _MichaelAuraOverlayPage extends StatefulWidget {
  const _MichaelAuraOverlayPage({required this.mood});

  final ValueListenable<MichaelAuraEyeMood> mood;

  @override
  State<_MichaelAuraOverlayPage> createState() => _MichaelAuraOverlayPageState();
}

class _MichaelAuraOverlayPageState extends State<_MichaelAuraOverlayPage> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF030912),
        body: LayoutBuilder(
          builder: (context, constraints) => Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeInOutCubic,
                left: _expanded ? 0 : constraints.maxWidth * 0.73,
                top: _expanded ? 0 : constraints.maxHeight * 0.375,
                width: _expanded ? constraints.maxWidth : constraints.maxWidth * 0.25,
                height: _expanded ? constraints.maxHeight : constraints.maxHeight * 0.25,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFF030912),
                      borderRadius: BorderRadius.circular(_expanded ? 0 : 24),
                      border: _expanded
                          ? null
                          : Border.all(color: const Color(0xFF087DCE), width: 1.2),
                      boxShadow: _expanded
                          ? const []
                          : const [BoxShadow(color: Color(0x5500EFFF), blurRadius: 22)],
                    ),
                    child: SafeArea(
                      child: Padding(
                        padding: EdgeInsets.all(_expanded ? 28 : 8),
                        child: ValueListenableBuilder<MichaelAuraEyeMood>(
                          valueListenable: widget.mood,
                          builder: (context, mood, _) => MichaelAuraEyes(
                            enabled: true,
                            mood: mood,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}
