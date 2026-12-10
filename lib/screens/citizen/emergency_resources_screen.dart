import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/constants.dart';
import '../../config/theme.dart';

class EmergencyResourcesScreen extends StatefulWidget {
  const EmergencyResourcesScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<EmergencyResourcesScreen> createState() => _EmergencyResourcesScreenState();
}

class _EmergencyResourcesScreenState extends State<EmergencyResourcesScreen> {
  final List<Map<String, String>> _hotlines = AppConstants.hotlines;

  final Map<String, List<String>> _safetyInstructions = {
    'Fire': [
      'Call BFP immediately at 160 or (033) 337-3011.',
      'Alert everyone in the building. Shout "Fire!" and activate the nearest fire alarm.',
      'Stay low under smoke. Crawl to the nearest exit; do not use elevators.',
      'If clothes catch fire: STOP, DROP, and ROLL. Cover your face with your hands.',
      'Once outside, do NOT re-enter. Meet at your designated assembly point.',
    ],
    'Flood': [
      'Move to higher ground immediately. Do not wait for instructions to evacuate.',
      'Avoid walking or driving through floodwater. 15 cm (6 in) can knock you down; 30 cm (1 ft) can float a car.',
      'Turn off electricity and gas at the main switch if safe to do so before leaving.',
      'Stay away from power lines and electrical equipment in wet areas.',
      'Listen to official updates via radio or official social media channels.',
    ],
    'Accident': [
      'Check for danger before approaching (traffic, fire, downed wires).',
      'Call ICER at (033) 333-1111 or 911 for ambulance. Provide exact location and number of injured.',
      'Do NOT move injured persons unless they are in immediate danger (fire, explosion risk).',
      'Apply direct pressure to bleeding wounds with a clean cloth. Keep the person warm.',
      'If no pulse and not breathing, begin CPR if trained. Continue until help arrives.',
    ],
    'Hazard': [
      'Identify the hazard: chemical spill, gas leak, downed power line, structural collapse, etc.',
      'Evacuate the immediate area. Move upwind for gas/chemical hazards.',
      'Call the appropriate agency: BFP for hazmat, ICPO for public safety, MORE Power for power lines.',
      'Do NOT touch, smell, or taste unknown substances. Warn others to stay away.',
      'Provide responders with exact location, hazard type, and any injuries observed.',
    ],
  };

  List<String> _numbersOf(String raw) => raw
      .split('/')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();

  Future<void> _call(String phoneNumber, String label) async {
    final dialable = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');
    final uri = Uri(scheme: 'tel', path: dialable);

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        return;
      }
    } catch (_) {
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'This device could not open a dialer. Call $phoneNumber ($label) from a phone.',
        ),
        backgroundColor: const Color(0xFFDC2626),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  void _copy(String number, String agencyName) {
    Clipboard.setData(ClipboardData(text: number));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $number ($agencyName)'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildContent(context);
    if (widget.embedded) return content;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(title: const Text('Emergency help')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Emergency help', style: textTheme.headlineSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Hotlines and safety steps for Iloilo City. They are saved in the '
            'app, so they work without internet.',
            style: textTheme.bodyMedium?.copyWith(color: const Color(0xFF475569)),
          ),
          const SizedBox(height: AppSpacing.lg),

          _buildCall911Card(textTheme),
          const SizedBox(height: AppSpacing.xl),

          _SectionHeading(
            icon: Icons.phone_in_talk_rounded,
            title: 'Emergency hotlines',
            trailing: '${_hotlines.length} agencies',
          ),
          const SizedBox(height: AppSpacing.md),
          for (final hotline in _hotlines) ...[
            _buildHotlineCard(hotline, textTheme),
            const SizedBox(height: AppSpacing.md),
          ],
          const SizedBox(height: AppSpacing.md),

          const _SectionHeading(
            icon: Icons.health_and_safety_outlined,
            title: 'What to do',
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Tap a situation to see the steps.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final category in AppConstants.categories) ...[
            _buildSafetyCard(category, textTheme),
            const SizedBox(height: AppSpacing.md),
          ],
          const SizedBox(height: AppSpacing.sm),

          _buildAboutNote(textTheme),
        ],
      ),
    );
  }

  Widget _buildCall911Card(TextTheme textTheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'In immediate danger?',
            style: textTheme.titleMedium?.copyWith(color: const Color(0xFF7F1D1D)),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Call the national emergency hotline first.',
            style: textTheme.bodyMedium?.copyWith(color: const Color(0xFF7F1D1D)),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton.icon(
              onPressed: () => _call('911', 'national emergency hotline'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: const Color(0xFFFFFFFF),
                textStyle: const TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: const Icon(Icons.call_rounded, size: 22),
              label: const Text('Call 911'),
            ),
          ),
        ],
      ),
    );
  }

  IconData _hotlineIcon(String iconName) => switch (iconName) {
    'local_fire_department' => Icons.local_fire_department_outlined,
    'medical_services' => Icons.medical_services_outlined,
    'local_police' => Icons.local_police_outlined,
    'favorite' => Icons.favorite_outline_rounded,
    _ => Icons.shield_outlined,
  };

  Color _hotlineColor(String category) => switch (category) {
    'Fire Emergency' => const Color(0xFFDC2626),
    'Medical & Ambulance' => const Color(0xFF0369A1),
    'Police Assistance' => const Color(0xFF4338CA),
    'Disaster & Rescue' => const Color(0xFFD97706),
    'Blood & Disaster Relief' => const Color(0xFFBE185D),
    _ => const Color(0xFF0066FF),
  };

  Widget _buildHotlineCard(Map<String, String> hotline, TextTheme textTheme) {
    final agency = hotline['agency'] ?? '';
    final category = hotline['category'] ?? '';
    final color = _hotlineColor(category);
    final numbers = _numbersOf(hotline['number'] ?? '');

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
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
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: ExcludeSemantics(
                  child: Icon(_hotlineIcon(hotline['icon'] ?? ''), color: color, size: 24),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(agency, style: textTheme.titleSmall?.copyWith(fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(category, style: textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < numbers.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _call(numbers[i], agency),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0F172A),
                      alignment: Alignment.centerLeft,
                      minimumSize: const Size(48, 52),
                      textStyle: const TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                    icon: const Icon(Icons.call_rounded, color: Color(0xFFDC2626), size: 20),
                    label: Text(
                      numbers[i],
                      semanticsLabel: 'Call $agency at ${numbers[i]}',
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                IconButton(
                  onPressed: () => _copy(numbers[i], agency),
                  tooltip: 'Copy ${numbers[i]}',
                  icon: const Icon(Icons.content_copy_rounded, size: 20),
                  color: const Color(0xFF475569),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  IconData _categoryIcon(String category) => switch (category) {
    'Fire' => Icons.local_fire_department_outlined,
    'Flood' => Icons.water_damage_outlined,
    'Accident' => Icons.car_crash_outlined,
    'Hazard' => Icons.warning_amber_rounded,
    _ => Icons.info_outline_rounded,
  };

  Color _categoryColor(String category) => switch (category) {
    'Fire' => const Color(0xFFDC2626),
    'Flood' => const Color(0xFF0369A1),
    'Accident' => const Color(0xFFD97706),
    'Hazard' => const Color(0xFF7E22CE),
    _ => const Color(0xFF0066FF),
  };

  Widget _buildSafetyCard(String category, TextTheme textTheme) {
    final instructions = _safetyInstructions[category] ?? const <String>[];
    final color = _categoryColor(category);

    return Material(
      color: const Color(0xFFFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: ExcludeSemantics(
            child: Icon(_categoryIcon(category), color: color, size: 22),
          ),
        ),
        title: Text('$category safety', style: textTheme.titleMedium),
        subtitle: Text('${instructions.length} steps', style: textTheme.bodySmall),
        children: [
          for (var i = 0; i < instructions.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        instructions[i],
                        style: textTheme.bodyMedium?.copyWith(fontSize: 15),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAboutNote(TextTheme textTheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('About this information', style: textTheme.titleSmall),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Hotline numbers can change. Confirm them with official Iloilo City '
            'channels, and if a call does not connect, dial 911.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'The safety steps are general guidance. Always follow instructions '
            'from local authorities.',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.icon, required this.title, this.trailing});

  final IconData icon;
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        ExcludeSemantics(child: Icon(icon, color: const Color(0xFF475569), size: 20)),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(title, style: textTheme.titleLarge?.copyWith(fontSize: 18))),
        if (trailing != null) Text(trailing!, style: textTheme.bodySmall),
      ],
    );
  }
}
