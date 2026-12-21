import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/features/echo/application/echo_controller.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// Core diagnostics screen: verifies the Rust handshake and the streaming echo
/// channel end to end, reachable from Settings → Core diagnostics.
class EchoPage extends ConsumerStatefulWidget {
  const EchoPage({super.key});

  @override
  ConsumerState<EchoPage> createState() => _EchoPageState();
}

class _EchoPageState extends ConsumerState<EchoPage> {
  final TextEditingController _inputController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _inputController.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  void _send() {
    final text = _inputController.text;
    if (text.trim().isEmpty) return;
    HapticFeedback.lightImpact();
    ref.read(echoControllerProvider.notifier).start(text);
    _inputController.clear();
  }

  void _stop() {
    HapticFeedback.selectionClick();
    ref.read(echoControllerProvider.notifier).stop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final handshake = ref.watch(handshakeProvider);
    final echoState = ref.watch(echoControllerProvider);
    final canSend =
        !echoState.isStreaming && _inputController.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.spacing.s16,
            vertical: tokens.spacing.s16,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (Navigator.of(context).canPop()) ...[
                        IconButton(
                          tooltip: MaterialLocalizations.of(context)
                              .backButtonTooltip,
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(LucideIcons.arrowLeft, size: 24),
                        ),
                        SizedBox(width: tokens.spacing.s4),
                      ],
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: colors.surface2,
                          borderRadius: BorderRadius.circular(
                            tokens.radii.control,
                          ),
                          border: Border.all(color: colors.hairline),
                        ),
                        child: Icon(
                          LucideIcons.terminal,
                          size: 20,
                          color: colors.primaryText,
                        ),
                      ),
                      SizedBox(width: tokens.spacing.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.m1SkeletonTitle,
                              style: theme.textTheme.headlineSmall,
                            ),
                            SizedBox(height: tokens.spacing.s4),
                            Text(
                              l10n.m1SkeletonSubtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.inkSubtle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spacing.s16),
                  _SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.handshakeSectionTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                        SizedBox(height: tokens.spacing.s12),
                        _KeyValueRow(
                          label: l10n.handshakeContractLabel,
                          value: handshake.contractVersion,
                        ),
                        SizedBox(height: tokens.spacing.s8),
                        _KeyValueRow(
                          label: l10n.handshakeCoreLabel,
                          value: handshake.coreVersion,
                        ),
                        SizedBox(height: tokens.spacing.s8),
                        _KeyValueRow(
                          label: l10n.handshakeSchemaLabel,
                          value: handshake.schemaVersion.toString(),
                        ),
                        SizedBox(height: tokens.spacing.s8),
                        _KeyValueRow(
                          label: l10n.handshakeCapabilitiesLabel,
                          value: handshake.capabilities.join(' · '),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: tokens.spacing.s12),
                  _SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: tokens.spacing.s8,
                          runSpacing: tokens.spacing.s8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              l10n.echoSectionTitle,
                              style: theme.textTheme.titleMedium,
                            ),
                            _StatusBadge(status: echoState.status),
                          ],
                        ),
                        SizedBox(height: tokens.spacing.s12),
                        Container(
                          constraints: const BoxConstraints(minHeight: 96),
                          padding: EdgeInsets.all(tokens.spacing.s12),
                          decoration: BoxDecoration(
                            color: colors.canvas,
                            borderRadius: BorderRadius.circular(
                              tokens.radii.control,
                            ),
                            border: Border.all(color: colors.hairline),
                          ),
                          child: echoState.output.isEmpty
                              ? Text(
                                  l10n.echoEmptyState,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.inkSubtle,
                                  ),
                                )
                              : Text.rich(
                                  TextSpan(
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.ink,
                                    ),
                                    children: [
                                      TextSpan(text: echoState.output),
                                      if (echoState.isStreaming)
                                        WidgetSpan(
                                          alignment:
                                              PlaceholderAlignment.middle,
                                          child: _StreamingCursor(),
                                        ),
                                    ],
                                  ),
                                ),
                        ),
                        if (echoState.status != EchoStatus.idle) ...[
                          SizedBox(height: tokens.spacing.s8),
                          Text(
                            l10n.echoChunkCount(echoState.chunkCount),
                            style: context.monoText(color: colors.inkSubtle),
                          ),
                        ],
                        SizedBox(height: tokens.spacing.s12),
                        TextField(
                          controller: _inputController,
                          minLines: 2,
                          maxLines: 5,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          decoration: InputDecoration(
                            labelText: l10n.echoInputLabel,
                            hintText: l10n.echoInputHint,
                          ),
                        ),
                        SizedBox(height: tokens.spacing.s12),
                        Wrap(
                          spacing: tokens.spacing.s8,
                          runSpacing: tokens.spacing.s8,
                          children: [
                            FilledButton(
                              onPressed: canSend ? _send : null,
                              child: Wrap(
                                spacing: tokens.spacing.s8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Icon(LucideIcons.send, size: 20),
                                  Text(l10n.echoSendButton),
                                ],
                              ),
                            ),
                            if (echoState.isStreaming)
                              OutlinedButton(
                                onPressed: _stop,
                                child: Wrap(
                                  spacing: tokens.spacing.s8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const Icon(LucideIcons.square, size: 16),
                                    Text(l10n.echoStopButton),
                                  ],
                                ),
                              ),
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
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    return Container(
      padding: EdgeInsets.all(tokens.spacing.s16),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(color: colors.hairline),
      ),
      child: child,
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
        ),
        SizedBox(height: tokens.spacing.s4),
        Text(value, style: context.monoText(color: colors.ink)),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final EchoStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;

    final (label, dotColor) = switch (status) {
      EchoStatus.idle => (l10n.echoStatusIdle, colors.inkSubtle),
      EchoStatus.streaming => (l10n.echoStatusStreaming, colors.info),
      EchoStatus.done => (l10n.echoStatusDone, colors.success),
      EchoStatus.stopped => (l10n.echoStatusStopped, colors.warning),
      EchoStatus.failed => (l10n.echoStatusError, colors.error),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.s8,
        vertical: tokens.spacing.s4 / 2,
      ),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(tokens.radii.pill),
        border: Border.all(color: colors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          SizedBox(width: tokens.spacing.s4 + 2),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(color: colors.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _StreamingCursor extends StatefulWidget {
  @override
  State<_StreamingCursor> createState() => _StreamingCursorState();
}

class _StreamingCursorState extends State<_StreamingCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    _opacity = Tween<double>(begin: 1, end: 0.35).animate(_controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.motion;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    _controller.duration = motion.cursorPulse;

    if (reduceMotion) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    return FadeTransition(
      opacity: _opacity,
      child: Container(
        width: 2,
        height: 14,
        margin: const EdgeInsets.only(left: 2),
        color: colors.primary,
      ),
    );
  }
}
