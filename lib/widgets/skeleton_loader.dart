import 'package:flutter/material.dart';

import '../config/theme.dart';

class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.isCircle = false,
  });

  final double? width;
  final double height;
  final BorderRadiusGeometry borderRadius;
  final bool isCircle;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: const Color(0xFFE2E8F0),
          shape: widget.isCircle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: widget.isCircle ? null : widget.borderRadius,
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final slide = (_controller.value * 3.0) - 1.5;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            shape: widget.isCircle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.isCircle ? null : widget.borderRadius,
            gradient: LinearGradient(
              begin: Alignment(slide - 1.0, -0.2),
              end: Alignment(slide + 1.0, 0.2),
              colors: const [
                Color(0xFFE2E8F0),
                Color(0xFFF1F5F9),
                Color(0xFFE2E8F0),
              ],
              stops: const [0.1, 0.5, 0.9],
            ),
          ),
        );
      },
    );
  }
}

class SkeletonFade extends StatelessWidget {
  const SkeletonFade({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
  });

  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: child,
    );
  }
}

class IncidentCardSkeletonList extends StatelessWidget {
  const IncidentCardSkeletonList({
    super.key,
    this.itemCount = 3,
    this.compact = false,
    this.shrinkWrap = true,
    this.padding = EdgeInsets.zero,
  });

  final int itemCount;
  final bool compact;
  final bool shrinkWrap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ListView.separated(
        padding: padding,
        shrinkWrap: shrinkWrap,
        physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
        itemCount: itemCount,
        separatorBuilder: (_, _) => SizedBox(height: compact ? 8 : 12),
        itemBuilder: (context, index) => _IncidentCardSkeleton(compact: compact),
      ),
    );
  }
}

class _IncidentCardSkeleton extends StatelessWidget {
  const _IncidentCardSkeleton({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 14 : 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(compact ? 12 : 16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonBox(
                width: compact ? 36 : 42,
                height: compact ? 36 : 42,
                isCircle: true,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: 140, height: 14),
                    SizedBox(height: 8),
                    SkeletonBox(width: 96, height: 11),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const SkeletonBox(
                width: 68,
                height: 22,
                borderRadius: BorderRadius.all(Radius.circular(20)),
              ),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: 14),
            const SkeletonBox(width: double.infinity, height: 12),
            const SizedBox(height: 8),
            const SkeletonBox(width: 210, height: 12),
          ],
        ],
      ),
    );
  }
}

class NotificationSkeletonList extends StatelessWidget {
  const NotificationSkeletonList({super.key, this.itemCount = 4});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) => Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: 40, height: 40, isCircle: true),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: 160, height: 14),
                    SizedBox(height: 8),
                    SkeletonBox(width: double.infinity, height: 12),
                    SizedBox(height: 6),
                    SkeletonBox(width: 110, height: 10),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PhotoSkeleton extends StatelessWidget {
  const PhotoSkeleton({
    super.key,
    this.height = 180,
    this.label,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
  });

  final double height;
  final String? label;
  final BorderRadiusGeometry borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: SkeletonBox(
                width: double.infinity,
                height: height,
                borderRadius: BorderRadius.zero,
              ),
            ),
            if (label != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  label!,
                  style: const TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class AnalyticsSkeleton extends StatelessWidget {
  const AnalyticsSkeleton({super.key});

  Widget _statCardSkeleton() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonBox(width: 24, height: 24, isCircle: true),
              Spacer(),
              SkeletonBox(width: 36, height: 26),
            ],
          ),
          SizedBox(height: 14),
          SkeletonBox(width: 100, height: 13),
        ],
      ),
    );
  }

  Widget _metricSkeleton() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonBox(width: 90, height: 12),
        SizedBox(height: 8),
        SkeletonBox(width: 56, height: 22),
        SizedBox(height: 6),
        SkeletonBox(width: 110, height: 11),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 720;
          return SingleChildScrollView(
            child: Column(
              children: [
                if (isNarrow) ...[
                  Row(
                    children: [
                      Expanded(child: _statCardSkeleton()),
                      const SizedBox(width: 12),
                      Expanded(child: _statCardSkeleton()),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _statCardSkeleton()),
                      const SizedBox(width: 12),
                      Expanded(child: _statCardSkeleton()),
                    ],
                  ),
                ] else
                  Row(
                    children: [
                      for (var i = 0; i < 4; i++) ...[
                        if (i > 0) const SizedBox(width: 14),
                        Expanded(child: _statCardSkeleton()),
                      ],
                    ],
                  ),
                const SizedBox(height: 20),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(isNarrow ? 18 : 24),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SkeletonBox(width: 180, height: 18),
                      const SizedBox(height: 20),
                      if (isNarrow) ...[
                        Row(
                          children: [
                            Expanded(child: _metricSkeleton()),
                            const SizedBox(width: 12),
                            Expanded(child: _metricSkeleton()),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: _metricSkeleton()),
                            const SizedBox(width: 12),
                            Expanded(child: _metricSkeleton()),
                          ],
                        ),
                      ] else
                        Row(
                          children: [
                            for (var i = 0; i < 4; i++) ...[
                              if (i > 0) const SizedBox(width: 16),
                              Expanded(child: _metricSkeleton()),
                            ],
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class PageRestorationSkeleton extends StatelessWidget {
  const PageRestorationSkeleton({super.key, this.message = 'Restoring session...'});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  SkeletonBox(width: 44, height: 44, isCircle: true),
                  SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(width: 160, height: 16),
                      SizedBox(height: 8),
                      SkeletonBox(width: 220, height: 12),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const IncidentCardSkeletonList(itemCount: 2),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  message,
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
