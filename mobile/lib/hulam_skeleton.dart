import 'package:flutter/material.dart';

import 'resident_theme.dart';

/// Sweeps a soft highlight across its [child]'s skeleton shapes.
///
/// Wrap a whole placeholder layout in one [HulamShimmer] so every shape
/// shimmers in sync. Under reduced motion the shapes stay still.
class HulamShimmer extends StatefulWidget {
  const HulamShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<HulamShimmer> createState() => _HulamShimmerState();
}

class _HulamShimmerState extends State<HulamShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A translucent band blended over the shapes, so card frames and bones
    // keep their own colours and only the sweep moves.
    final isDark = Theme.of(context).colorScheme.brightness == Brightness.dark;
    final base = Colors.white.withValues(alpha: 0);
    final highlight = Colors.white.withValues(alpha: isDark ? 0.07 : 0.55);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [base, highlight, base],
          stops: const [0.35, 0.5, 0.65],
          transform: _SlideGradient(_controller.value),
        ).createShader(bounds),
        child: child,
      ),
    );
  }
}

class _SlideGradient extends GradientTransform {
  const _SlideGradient(this.t);

  final double t;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (t * 2 - 1), 0, 0);
}

/// One skeleton shape. Put it inside a [HulamShimmer].
class HulamSkeletonBox extends StatelessWidget {
  const HulamSkeletonBox({
    super.key,
    this.width,
    this.height = 12,
    this.radius = HulamRadius.sm,
  });

  /// A circle of [size], for avatars and icons.
  const HulamSkeletonBox.circle({super.key, required double size})
    : width = size,
      height = size,
      radius = HulamRadius.pill;

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Labels a placeholder layout for screen readers and hides its shapes.
class _SkeletonSemantics extends StatelessWidget {
  const _SkeletonSemantics({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    liveRegion: true,
    child: ExcludeSemantics(child: HulamShimmer(child: child)),
  );
}

/// The shapes skeleton lists can take, matched to the real content.
enum HulamSkeletonStyle {
  /// Tall cards with a thumbnail, title, and detail lines (requests, listings).
  card,

  /// Compact rows with a leading circle and two lines (notifications, wallet).
  row,

  /// Alternating chat bubbles.
  chat,
}

/// A shimmering placeholder list shown while data loads.
///
/// When [scrollable] is true it is a [ListView] that still supports
/// pull-to-refresh; otherwise it is a plain [Column] for embedding in an
/// existing scroll view.
class HulamSkeletonList extends StatelessWidget {
  const HulamSkeletonList({
    super.key,
    this.style = HulamSkeletonStyle.card,
    this.count = 4,
    this.label = 'Loading',
    this.padding = const EdgeInsets.all(HulamSpace.lg),
    this.scrollable = true,
  });

  final HulamSkeletonStyle style;
  final int count;
  final String label;
  final EdgeInsetsGeometry padding;
  final bool scrollable;

  Widget _item(int index) => switch (style) {
    HulamSkeletonStyle.card => const _CardSkeleton(),
    HulamSkeletonStyle.row => const _RowSkeleton(),
    HulamSkeletonStyle.chat => _ChatSkeleton(mine: index.isOdd),
  };

  double get _gap => switch (style) {
    HulamSkeletonStyle.card => HulamSpace.md,
    HulamSkeletonStyle.row => HulamSpace.sm,
    HulamSkeletonStyle.chat => HulamSpace.md,
  };

  @override
  Widget build(BuildContext context) {
    final items = [
      for (var i = 0; i < count; i++) ...[
        if (i > 0) SizedBox(height: _gap),
        _item(i),
      ],
    ];
    final body = scrollable
        ? ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: padding,
            children: items,
          )
        : Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: items,
            ),
          );
    return _SkeletonSemantics(label: label, child: body);
  }
}

/// A shimmering grid of equipment-card placeholders.
class HulamSkeletonGrid extends StatelessWidget {
  const HulamSkeletonGrid({
    super.key,
    this.count = 4,
    this.label = 'Loading equipment',
    this.padding = const EdgeInsets.all(HulamSpace.lg),
  });

  final int count;
  final String label;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final cardExtent =
        264.0 + (textScale > 1.0 ? (textScale - 1.0) * 124.0 : 0.0);
    return _SkeletonSemantics(
      label: label,
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisSpacing: HulamSpace.md,
          crossAxisSpacing: HulamSpace.md,
          mainAxisExtent: cardExtent,
        ),
        itemCount: count,
        itemBuilder: (context, index) => const _GridCardSkeleton(),
      ),
    );
  }
}

/// A shimmering block for a photo that is still downloading.
class HulamSkeletonImage extends StatelessWidget {
  const HulamSkeletonImage({super.key, this.radius = 0});

  final double radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: HulamShimmer(
      child: SizedBox.expand(child: HulamSkeletonBox(radius: radius)),
    ),
  );
}

class _SkeletonCardFrame extends StatelessWidget {
  const _SkeletonCardFrame({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: padding ?? const EdgeInsets.all(HulamSpace.lg),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: child,
    );
  }
}

class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton();

  @override
  Widget build(BuildContext context) => const _SkeletonCardFrame(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HulamSkeletonBox(width: 160, height: 12),
        SizedBox(height: HulamSpace.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HulamSkeletonBox(width: 64, height: 64, radius: HulamRadius.md),
            SizedBox(width: HulamSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HulamSkeletonBox(width: 140, height: 16),
                  SizedBox(height: HulamSpace.sm),
                  HulamSkeletonBox(width: 110, height: 12),
                  SizedBox(height: HulamSpace.sm),
                  HulamSkeletonBox(height: 12),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: HulamSpace.md),
        HulamSkeletonBox(height: 40, radius: HulamRadius.pill),
      ],
    ),
  );
}

class _RowSkeleton extends StatelessWidget {
  const _RowSkeleton();

  @override
  Widget build(BuildContext context) => const _SkeletonCardFrame(
    padding: EdgeInsets.all(HulamSpace.md),
    child: Row(
      children: [
        HulamSkeletonBox.circle(size: 40),
        SizedBox(width: HulamSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HulamSkeletonBox(width: 150, height: 14),
              SizedBox(height: HulamSpace.sm),
              HulamSkeletonBox(height: 12),
            ],
          ),
        ),
        SizedBox(width: HulamSpace.md),
        HulamSkeletonBox(width: 40, height: 12),
      ],
    ),
  );
}

class _ChatSkeleton extends StatelessWidget {
  const _ChatSkeleton({required this.mine});

  final bool mine;

  @override
  Widget build(BuildContext context) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: mine ? 0.55 : 0.7,
      child: const HulamSkeletonBox(height: 44, radius: HulamRadius.lg),
    ),
  );
}

class _GridCardSkeleton extends StatelessWidget {
  const _GridCardSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(aspectRatio: 1.6, child: HulamSkeletonBox(radius: 0)),
          Padding(
            padding: EdgeInsets.all(HulamSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                HulamSkeletonBox(height: 16),
                SizedBox(height: HulamSpace.sm),
                HulamSkeletonBox(width: 90, height: 16),
                SizedBox(height: HulamSpace.sm),
                HulamSkeletonBox(width: 120, height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
