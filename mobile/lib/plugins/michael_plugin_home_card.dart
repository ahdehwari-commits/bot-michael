import 'package:flutter/material.dart';

import 'michael_plugin_manifest.dart';

/// Renders the host's bounded, declarative plugin UI schema. Plugins may add
/// content and actions, but cannot inject Flutter code, routes, or native views.
class MichaelPluginHomeCard extends StatelessWidget {
  const MichaelPluginHomeCard({
    super.key,
    required this.pluginName,
    required this.contribution,
    required this.onAction,
    this.settings = const <String, Object?>{},
    this.enabled = true,
  });

  final String pluginName;
  final MichaelPluginHomeContribution contribution;
  final ValueChanged<String> onAction;
  final Map<String, Object?> settings;
  final bool enabled;

  String? _resolvedValue(MichaelPluginHomeComponent item) {
    final settingId = item.settingId;
    final dynamicValue = settingId == null ? null : settings[settingId];
    return dynamicValue?.toString() ?? item.value ?? item.text;
  }

  static const _accent = Color(0xFF62D7C4);

  IconData _icon(String value) => switch (value) {
        'sports_soccer' => Icons.sports_soccer_rounded,
        'fitness_center' => Icons.fitness_center_rounded,
        'insights' => Icons.insights_rounded,
        'camera_alt' => Icons.camera_alt_outlined,
        'robot' => Icons.smart_toy_outlined,
        'settings' => Icons.tune_rounded,
        'school' => Icons.school_rounded,
        'extension' => Icons.extension_rounded,
        _ => Icons.extension_rounded,
      };

  Widget _component(MichaelPluginHomeComponent item) {
    switch (item.type) {
      case 'text':
        return Text(_resolvedValue(item) ?? '', style: const TextStyle(color: Colors.white70, height: 1.45));
      case 'metric':
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF101F30),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(child: Text(item.label!, style: const TextStyle(color: Colors.white60, fontSize: 12))),
              Text(_resolvedValue(item) ?? '', style: const TextStyle(color: _accent, fontWeight: FontWeight.w700)),
            ],
          ),
        );
      case 'badge':
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _accent.withOpacity(0.12),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: _accent.withOpacity(0.25)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(_resolvedValue(item) ?? '', style: const TextStyle(color: _accent, fontSize: 11, fontWeight: FontWeight.w600)),
            ),
          ),
        );
      case 'progress':
        final resolved = _resolvedValue(item) ?? '0';
        final parsed = double.tryParse(resolved) ?? 0;
        final progress = (parsed / item.maxValue!).clamp(0.0, 1.0).toDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(item.label!, style: const TextStyle(color: Colors.white70, fontSize: 12))),
              Text(resolved, style: const TextStyle(color: _accent, fontSize: 12)),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: const Color(0xFF26364B),
              ),
            ),
          ],
        );
      case 'list':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: item.items.map((entry) => Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.check_circle_outline, size: 16, color: _accent),
                const SizedBox(width: 7),
                Expanded(child: Text(entry, style: const TextStyle(color: Colors.white70, fontSize: 12))),
              ],
            ),
          )).toList(growable: false),
        );
      case 'button':
        return SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: enabled ? () => onAction(item.actionId!) : null,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(item.label!),
          ),
        );
      case 'divider':
        return const Divider(height: 8, color: Color(0xFF26364B));
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDeclaredButtons = contribution.components.any((item) => item.type == 'button');
    return Material(
      color: const Color(0xFF0B1726),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: enabled && !hasDeclaredButtons ? () => onAction(contribution.id) : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _accent.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(_icon(contribution.icon), color: _accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(contribution.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      const SizedBox(height: 2),
                      Text(pluginName, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    ],
                  ),
                ),
                const Icon(Icons.open_in_new_rounded, color: Colors.white38, size: 17),
              ]),
              if (contribution.description != null && contribution.description!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(contribution.description!, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
              ],
              if (contribution.components.isNotEmpty) ...[
                const SizedBox(height: 12),
                ...contribution.components.map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _component(item),
                )),
              ] else ...[
                const SizedBox(height: 12),
                Row(children: [
                  Text(contribution.actionLabel, style: const TextStyle(color: _accent, fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 5),
                  const Icon(Icons.play_circle_outline, size: 16, color: _accent),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
