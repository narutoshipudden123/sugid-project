import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/theme.dart';

class PortalLandingScreen extends StatelessWidget {
  const PortalLandingScreen({super.key});

  static const double _contentWidth = 1080;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Hero(),
            _section(const _Call911Strip(), top: 24),
            _section(const _HowItWorks(), top: 56),
            _section(const _ReportTypes(), top: 56),
            _section(const _StaffCard(), top: 56),
            const SizedBox(height: 48),
            const _Footer(),
          ],
        ),
      ),
    );
  }

  static Widget _section(Widget child, {required double top}) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _contentWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, top, 20, 0),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    );
  }
}

Future<void> _call911(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final uri = Uri(scheme: 'tel', path: '911');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
      return;
    }
  } catch (_) {}
  messenger.showSnackBar(
    const SnackBar(
      content: Text(
        'This device could not open a dialer. Call 911 from a phone.',
      ),
      backgroundColor: Color(0xFFDC2626),
    ),
  );
}

class _Hero extends StatelessWidget {
  const _Hero();

  static const _ctaTextStyle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 12,
    fontWeight: FontWeight.w700,
  );

  Widget _openAppButton(BuildContext context) {
    return FilledButton.icon(
      onPressed: () => Navigator.of(context).pushNamed('/citizen'),
      style: FilledButton.styleFrom(
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        textStyle: _ctaTextStyle,
      ),
      icon: const Icon(Icons.phone_android_rounded, size: 18),
      label: const Text(
        'Open the citizen app',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _hotlinesButton(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => Navigator.of(context).pushNamed('/emergency'),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFFF8FAFC),
        side: const BorderSide(color: Color(0x99FFFFFF)),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: _ctaTextStyle,
      ),
      icon: const Icon(Icons.call_rounded, size: 18),
      label: const Text(
        'Emergency hotlines',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 720;

    return Stack(
      children: [
        Positioned.fill(
          child: Image.asset(
            'assets/images/header_home.jpg',
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) =>
                const ColoredBox(color: Color(0xFF0B1220)),
          ),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xD90B1220), Color(0xF20B1220)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ),
        SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: PortalLandingScreen._contentWidth,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, isWide ? 80 : 48),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _TopBar(),
                    SizedBox(height: isWide ? 80 : 44),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Iloilo City emergency reporting',
                            style: TextStyle(
                              color: Color(0xFFBFDBFE),
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Semantics(
                            header: true,
                            child: Text(
                              'Report an emergency.\nFollow every update.',
                              style: TextStyle(
                                color: Color(0xFFF8FAFC),
                                fontSize: isWide ? 52 : 36,
                                fontWeight: FontWeight.w800,
                                height: 1.08,
                                letterSpacing: isWide ? -1.4 : -0.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'SUGID sends your report, with its location and a '
                            "photo, to the city's emergency dispatchers and "
                            'shows you each step until it is resolved.',
                            style: TextStyle(
                              color: Color(0xFFE2E8F0),
                              fontSize: 17,
                              height: 1.55,
                            ),
                          ),
                          const SizedBox(height: 28),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(child: _openAppButton(context)),
                              const SizedBox(width: 12),
                              Flexible(child: _hotlinesButton(context)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Image.asset(
            'assets/images/logo.png',
            width: 30,
            height: 30,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        ),
        const SizedBox(width: 10),
        const Text(
          'SUGID',
          style: TextStyle(
            color: Color(0xFFF8FAFC),
            fontSize: 16,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.of(context).pushNamed('/login'),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFF8FAFC),
            side: const BorderSide(color: Color(0xFFF8FAFC)),
            splashFactory: NoSplash.splashFactory,
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          child: const Text('Staff sign - in', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}

class _Call911Strip extends StatelessWidget {
  const _Call911Strip();

  @override
  Widget build(BuildContext context) {
    final message = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExcludeSemantics(
          child: Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFB91C1C),
            size: 24,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Text(
                'In immediate danger? Call 911 first.',
                style: TextStyle(
                  color: Color(0xFF7F1D1D),
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'SUGID is for reporting and follow-up. It does not replace '
                'an emergency call.',
                style: TextStyle(
                  color: Color(0xFF7F1D1D),
                  fontSize: 14.5,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final callButton = FilledButton.icon(
      onPressed: () => _call911(context),
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFFDC2626),
        foregroundColor: Color(0xFFF8FAFC),
        minimumSize: const Size(140, 52),
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
      icon: const Icon(Icons.call_rounded, size: 20),
      label: const Text('Call 911'),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [message, const SizedBox(height: 14), callButton],
            );
          }
          return Row(
            children: [
              Expanded(child: message),
              const SizedBox(width: 16),
              callButton,
            ],
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              height: 1.2,
            ),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            subtitle!,
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 16,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  static const _steps = [
    (
      Icons.edit_location_alt_outlined,
      'Tell us what happened',
      'Choose the type of emergency, pin the location on the map, and add a '
          'short description and a photo.',
    ),
    (
      Icons.support_agent_rounded,
      'Dispatch checks and assigns',
      'A dispatcher verifies your report and sends it to the right '
          'responders.',
    ),
    (
      Icons.fact_check_outlined,
      'Follow the response',
      'See each status change, from verified to resolved, in your Activity '
          'tab.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('How it works'),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final cards = [
              for (var i = 0; i < _steps.length; i++)
                _StepCard(
                  number: i + 1,
                  icon: _steps[i].$1,
                  title: _steps[i].$2,
                  body: _steps[i].$3,
                ),
            ];
            if (constraints.maxWidth < 760) {
              return Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    cards[i],
                  ],
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 16),
                    Expanded(child: cards[i]),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.number,
    required this.icon,
    required this.title,
    required this.body,
  });

  final int number;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5F0FF),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: ExcludeSemantics(
                  child: Icon(icon, color: const Color(0xFF0066FF), size: 24),
                ),
              ),
              const Spacer(),
              Text(
                'Step $number',
                style: const TextStyle(
                  color: Color(0xFF475569),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 15,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportTypes extends StatelessWidget {
  const _ReportTypes();

  static const _types = [
    (Icons.local_fire_department_outlined, 'Fire', Color(0xFFDC2626)),
    (Icons.water_damage_outlined, 'Flood', Color(0xFF0369A1)),
    (Icons.car_crash_outlined, 'Road accident', Color(0xFFD97706)),
    (Icons.warning_amber_rounded, 'Hazard', Color(0xFF7E22CE)),
  ];

  Widget _buildTypeCard((IconData, String, Color) type) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ExcludeSemantics(child: Icon(type.$1, color: type.$3, size: 22)),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              type.$2,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(
          'What you can report',
          subtitle: 'Four kinds of incident, each routed to the team that handles it.',
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 340) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _types.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _buildTypeCard(_types[i]),
                  ],
                ],
              );
            }
            if (constraints.maxWidth < 680) {
              return Column(
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _buildTypeCard(_types[0])),
                        const SizedBox(width: 12),
                        Expanded(child: _buildTypeCard(_types[1])),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _buildTypeCard(_types[2])),
                        const SizedBox(width: 12),
                        Expanded(child: _buildTypeCard(_types[3])),
                      ],
                    ),
                  ),
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _types.length; i++) ...[
                    if (i > 0) const SizedBox(width: 16),
                    Expanded(child: _buildTypeCard(_types[i])),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard();

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
        Text(
          'Dispatchers, responders and administrators',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
        SizedBox(height: 4),
        Text(
          'Sign in with the account your administrator gave you to open '
          'your workspace.',
          style: TextStyle(color: Color(0xFF475569), fontSize: 15, height: 1.5),
        ),
      ],
    );
    final button = OutlinedButton.icon(
      onPressed: () => Navigator.of(context).pushNamed('/login'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
      icon: const Icon(Icons.badge_outlined, size: 20),
      label: const Text('Staff sign-in'),
    );

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [text, const SizedBox(height: 16), button],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 20),
              button,
            ],
          );
        },
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: const Center(
        child: Text(
          'SUGID · Iloilo City emergency reporting and dispatch',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF475569), fontSize: 13.5),
        ),
      ),
    );
  }
}
