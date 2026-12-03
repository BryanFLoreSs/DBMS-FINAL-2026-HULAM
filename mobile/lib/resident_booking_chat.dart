import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

/// Participant-only in-app chat for a single HULAM booking request.
/// Backed by `list_booking_messages` and `send_booking_message` RPCs.
class BookingChatScreen extends StatefulWidget {
  const BookingChatScreen({
    super.key,
    required this.client,
    required this.requestId,
    required this.itemTitle,
    this.counterpartName,
    this.pickupLocation,
  });

  final SupabaseClient client;
  final int requestId;
  final String itemTitle;
  final String? counterpartName;
  final String? pickupLocation;

  @override
  State<BookingChatScreen> createState() => _BookingChatScreenState();
}

class _BookingChatScreenState extends State<BookingChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timer? _pollTimer;
  List<Map<String, dynamic>> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(initial: true);
    _pollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted && !_sending) _load(initial: false);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({required bool initial}) async {
    if (initial) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final rows = await widget.client.rpc(
        'list_booking_messages',
        params: {'target_request_id': widget.requestId},
      );
      if (!mounted) return;
      final parsed = rows is List
          ? List<Map<String, dynamic>>.from(rows)
          : <Map<String, dynamic>>[];
      final hadMore = parsed.length > _messages.length;
      setState(() {
        _messages = parsed;
        _loading = false;
        _error = null;
      });
      if (initial || hadMore) _scrollToBottom();
    } catch (_) {
      if (!mounted) return;
      if (initial) {
        setState(() {
          _loading = false;
          _error = 'Could not load messages. Pull down or tap Retry.';
        });
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (_sending || text.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final rows = await widget.client.rpc(
        'send_booking_message',
        params: {'target_request_id': widget.requestId, 'message_body': text},
      );
      if (!mounted) return;
      _input.clear();
      if (rows is List && rows.isNotEmpty) {
        setState(() {
          _messages = [
            ..._messages,
            Map<String, dynamic>.from(rows.first as Map),
          ];
        });
        _scrollToBottom();
      } else {
        await _load(initial: false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not send message. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _formatTime(BuildContext context, String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final parsed = DateTime.tryParse(iso)?.toLocal();
    if (parsed == null) return '';
    return MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(parsed));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pickup = widget.pickupLocation?.trim();

    return Scaffold(
      appBar: ResidentAppBar(
        title: widget.counterpartName?.isNotEmpty == true
            ? widget.counterpartName!
            : 'Booking chat',
        titleWidget: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.counterpartName?.isNotEmpty == true
                  ? widget.counterpartName!
                  : 'Booking chat',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              widget.itemTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh messages',
            onPressed: _loading ? null : () => _load(initial: false),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (pickup != null && pickup.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: HulamSpace.md,
                  vertical: HulamSpace.xs + 2,
                ),
                color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Pickup: $pickup',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HulamSpace.md,
                  HulamSpace.sm,
                  HulamSpace.md,
                  0,
                ),
                child: HulamErrorBanner(message: _error!),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _messages.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(HulamSpace.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.chat_bubble_outline,
                              size: 42,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: HulamSpace.sm),
                            Text(
                              'Coordinate pickup and return here',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Only you and the other party on this booking can read these messages.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () => _load(initial: false),
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.all(HulamSpace.md),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final msg = _messages[index];
                          final isMine = msg['is_mine'] == true;
                          final sender = '${msg['sender_name'] ?? ''}';
                          final body = '${msg['body'] ?? ''}';
                          final time = _formatTime(
                            context,
                            msg['created_at'] as String?,
                          );
                          return Align(
                            alignment: isMine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width * 0.78,
                              ),
                              child: Container(
                                margin: const EdgeInsets.only(
                                  bottom: HulamSpace.sm,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: HulamSpace.md,
                                  vertical: HulamSpace.sm + 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isMine
                                      ? colors.primary
                                      : colors.surfaceContainerHighest,
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(16),
                                    topRight: const Radius.circular(16),
                                    bottomLeft: Radius.circular(
                                      isMine ? 16 : 4,
                                    ),
                                    bottomRight: Radius.circular(
                                      isMine ? 4 : 16,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: isMine
                                      ? CrossAxisAlignment.end
                                      : CrossAxisAlignment.start,
                                  children: [
                                    if (!isMine && sender.isNotEmpty) ...[
                                      Text(
                                        sender,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                    ],
                                    Text(
                                      body,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: isMine
                                                ? colors.onPrimary
                                                : colors.onSurface,
                                          ),
                                    ),
                                    if (time.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        time,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              fontSize: 10,
                                              color: isMine
                                                  ? colors.onPrimary.withValues(
                                                      alpha: 0.75,
                                                    )
                                                  : colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.md,
                HulamSpace.xs,
                HulamSpace.sm,
                HulamSpace.sm,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(
                  top: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: !_sending,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      maxLength: 1000,
                      buildCounter: (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                      decoration: const InputDecoration(
                        hintText: 'Write a message…',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'Send message',
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
