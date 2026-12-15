import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'l10n.dart';

const _api = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://api.damumu.com/api/v1',
);

class HomeBanner extends StatefulWidget {
  const HomeBanner({required this.fallback, super.key});

  final Widget fallback;

  @override
  HomeBannerState createState() => HomeBannerState();
}

class HomeBannerState extends State<HomeBanner> {
  List<Map<String, dynamic>> _banners = [];
  int _index = 0;
  int _request = 0;
  int _direction = 1;
  double _dragDistance = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  Future<void> refresh() async {
    final request = ++_request;
    var banners = <Map<String, dynamic>>[];
    try {
      final response = await http
          .get(Uri.parse('$_api/home-banners?surface=app'))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        banners = (json['data'] as List)
            .whereType<Map<String, dynamic>>()
            .where((row) => row['copy'] is Map && row['image_url'] is String)
            .toList();
      }
    } catch (_) {
      // The existing welcome card also covers outages and staged rollouts.
    }
    if (!mounted ||
        request != _request ||
        (_banners.isEmpty && banners.isEmpty)) {
      return;
    }
    final currentId = _banners.isEmpty ? null : _banners[_index]['id'];
    final position = banners.indexWhere((row) => row['id'] == currentId);
    setState(() {
      _banners = banners;
      _index = position < 0 ? 0 : position;
    });
  }

  void _step(int delta) {
    if (_banners.length < 2) return;
    setState(() {
      _direction = delta;
      _index = (_index + delta) % _banners.length;
    });
  }

  void _finishDrag(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final travel = _dragDistance.abs() >= 38 ? _dragDistance : velocity;
    if (_dragDistance.abs() >= 38 || velocity.abs() >= 350) {
      _step(travel < 0 ? 1 : -1);
    }
  }

  Widget _transition(BuildContext context, Key cardKey, Widget child) {
    return ClipRect(
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (child, animation) {
          final fade = FadeTransition(opacity: animation, child: child);
          if (child.key != cardKey) return fade;
          return SlideTransition(
            position: Tween(
              begin: Offset(_direction * .22, 0),
              end: Offset.zero,
            ).animate(animation),
            child: fade,
          );
        },
        layoutBuilder: (current, previous) => Stack(
          children: [
            for (final child in previous)
              Positioned.fill(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: child,
                    ),
                  ),
                ),
              ),
            ?current,
          ],
        ),
        child: KeyedSubtree(key: cardKey, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_banners.isEmpty) return widget.fallback;
    final banner = _banners[_index];
    final copy = banner['copy'] as Map;
    final language = Localizations.localeOf(context).languageCode;
    final words = (copy[language] ?? copy['zh']) as Map?;
    if (words == null) return widget.fallback;
    final title = words['title'] as String? ?? '';
    final description = words['description'] as String? ?? '';
    final action = words['action'] as String? ?? '';
    final path = banner['target_path'] as String?;
    final destination = path?.startsWith('/') == true && !path!.startsWith('//')
        ? Uri.https('www.damumu.com', path)
        : null;
    final tone = switch (banner['theme']) {
      'violet' => const Color(0xff291b45),
      'forest' => const Color(0xff14362d),
      _ => const Color(0xff152238),
    };
    final canSwipe = _banners.length > 1;
    final cardKey = ValueKey(banner['id'] ?? banner['image_url']);
    return Column(
      children: [
        GestureDetector(
          onHorizontalDragStart: canSwipe ? (_) => _dragDistance = 0 : null,
          onHorizontalDragUpdate: canSwipe
              ? (details) => _dragDistance += details.primaryDelta ?? 0
              : null,
          onHorizontalDragEnd: canSwipe ? _finishDrag : null,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: _transition(
              context,
              cardKey,
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final wide = width >= 600;
                  final largeText =
                      MediaQuery.textScalerOf(context).scale(16) >= 24;
                  final padding = wide ? 32.0 : 20.0;
                  return SizedBox(
                    width: width,
                    child: Stack(
                      fit: StackFit.passthrough,
                      children: [
                        Positioned.fill(child: ColoredBox(color: tone)),
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          width: width * (wide ? .76 : .88),
                          child: Image.network(
                            banner['image_url'] as String,
                            key: ValueKey(banner['image_url']),
                            excludeFromSemantics: true,
                            alignment: Alignment.centerRight,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  tone,
                                  tone.withValues(alpha: .95),
                                  tone.withValues(alpha: .47),
                                ],
                                stops: const [0, .44, 1],
                              ),
                            ),
                          ),
                        ),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: wide ? 236 : 172,
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(padding),
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: SizedBox(
                                width: largeText
                                    ? width - padding * 2
                                    : width * (wide ? .63 : .79),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Semantics(
                                      header: true,
                                      child: Text(
                                        title,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: wide
                                              ? 33
                                              : (largeText ? 20 : 23),
                                          fontWeight: FontWeight.w800,
                                          height: 1.25,
                                        ),
                                      ),
                                    ),
                                    if (description.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        description,
                                        style: const TextStyle(
                                          color: Color(0xffeef5ff),
                                          height: 1.45,
                                        ),
                                      ),
                                    ],
                                    if (destination != null &&
                                        action.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      FilledButton.icon(
                                        onPressed: () async {
                                          try {
                                            if (await launchUrl(
                                              destination,
                                              mode: LaunchMode
                                                  .externalApplication,
                                            )) {
                                              return;
                                            }
                                          } catch (_) {
                                            // Some host devices have no handler installed.
                                          }
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  context.tr(
                                                    'homeBannerLinkFailed',
                                                  ),
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                        style: FilledButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xffeff7ff,
                                          ),
                                          foregroundColor: const Color(
                                            0xff1c3049,
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.arrow_forward,
                                          size: 16,
                                        ),
                                        label: Text(action),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        if (canSwipe)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                tooltip: context.tr('homeBannerPrevious'),
                onPressed: () => _step(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${_index + 1} / ${_banners.length}'),
              IconButton(
                tooltip: context.tr('homeBannerNext'),
                onPressed: () => _step(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }
}
