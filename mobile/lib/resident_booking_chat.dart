import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'listing_photos.dart';
import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';
import 'hulam_skeleton.dart';

const _itemCardPrefix = '[[HULAM_ITEM:';
const _itemCardSuffix = ']]';

/// Structured equipment item payload embedded in a booking chat message so
/// both borrower and owner automatically see a rich item card with photo,
/// status, rate, and pickup spot.
class ChatItemCardData {
  const ChatItemCardData({
    required this.listingId,
    required this.itemName,
    required this.status,
    required this.offer,
    this.pickup,
  });

  final int? listingId;
  final String itemName;
  final String status;
  final String offer;
  final String? pickup;

  String encode() =>
      '$_itemCardPrefix${jsonEncode({if (listingId != null) 'listing_id': listingId, 'item_name': itemName, 'status': status, 'offer': offer, if (pickup != null && pickup!.trim().isNotEmpty) 'pickup': pickup!.trim()})}$_itemCardSuffix';

  static ChatItemCardData? tryParse(String body) {
    final trimmed = body.trim();
    if (!trimmed.startsWith(_itemCardPrefix) ||
        !trimmed.endsWith(_itemCardSuffix)) {
      return null;
    }
    final rawJson = trimmed.substring(
      _itemCardPrefix.length,
      trimmed.length - _itemCardSuffix.length,
    );
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final name = (decoded['item_name'] as String?)?.trim();
      if (name == null || name.isEmpty) return null;
      return ChatItemCardData(
        listingId: (decoded['listing_id'] as num?)?.toInt(),
        itemName: name,
        status: (decoded['status'] as String?)?.trim().isNotEmpty == true
            ? (decoded['status'] as String).trim()
            : 'Active',
        offer: (decoded['offer'] as String?)?.trim().isNotEmpty == true
            ? (decoded['offer'] as String).trim()
            : 'Borrowing',
        pickup: (decoded['pickup'] as String?)?.trim(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Participant-only in-app chat for a single HULAM booking request.
/// Supports switching/sharing rich equipment item cards visible on both ends.
class BookingChatScreen extends StatefulWidget {
  const BookingChatScreen({
    super.key,
    required this.client,
    required this.requestId,
    required this.itemTitle,
    this.listingId,
    this.bookingStatus,
    this.offerSummary,
    this.counterpartName,
    this.pickupLocation,
  });

  final SupabaseClient client;
  final int requestId;
  final int? listingId;
  final String itemTitle;
  final String? bookingStatus;
  final String? offerSummary;
  final String? counterpartName;
  final String? pickupLocation;

  @override
  State<BookingChatScreen> createState() => _BookingChatScreenState();
}

class _BookingChatScreenState extends State<BookingChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final Map<int, Future<String?>> _photoFutures = {};
  Timer? _pollTimer;
  List<Map<String, dynamic>> _messages = const [];
  bool _loading = true;
  bool _loadingInFlight = false;
  int _loadGeneration = 0;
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

  Future<String?> _photoFor(int? listingId) {
    if (listingId == null) return Future.value(null);
    return _photoFutures.putIfAbsent(
      listingId,
      () => loadListingCoverPhotoUrl(widget.client, listingId),
    );
  }

  bool get _isNearBottom {
    if (!_scroll.hasClients) return true;
    final pos = _scroll.position;
    return pos.maxScrollExtent - pos.pixels < 80;
  }

  Future<void> _load({required bool initial, bool force = false}) async {
    if (!initial && !force && _loadingInFlight) return;
    _loadingInFlight = true;
    final generation = _loadGeneration;
    final wasNearBottom = _isNearBottom;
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
      if (!mounted || generation != _loadGeneration) return;
      final parsed = rows is List
          ? List<Map<String, dynamic>>.from(rows)
          : <Map<String, dynamic>>[];
      final hadMore = parsed.length > _messages.length;
      setState(() {
        _messages = parsed;
        _loading = false;
        _error = null;
      });
      if (initial || (hadMore && wasNearBottom)) _scrollToBottom();
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      if (initial) {
        setState(() {
          _loading = false;
          _error = 'Could not load messages. Pull down or tap Refresh.';
        });
      }
    } finally {
      _loadingInFlight = false;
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

  Future<void> _sendText([String? overrideBody]) async {
    final text = (overrideBody ?? _input.text).trim();
    if (_sending || text.isEmpty) return;
    _loadGeneration++;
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
      if (overrideBody == null) _input.clear();
      if (rows is List && rows.isNotEmpty) {
        setState(() {
          _messages = [
            ..._messages,
            Map<String, dynamic>.from(rows.first as Map),
          ];
        });
        _scrollToBottom();
      } else {
        await _load(initial: false, force: true);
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

  static String _statusLabelForDirectRow(Map<String, dynamic> row) {
    final txStatus = row['transaction_status'] as String?;
    final reqStatus = (row['request_status'] as String?) ?? 'pending';
    final dueAt = row['return_due_at'] as String?;
    if (txStatus == 'released' &&
        dueAt != null &&
        DateTime.tryParse(dueAt)?.isBefore(DateTime.now()) == true) {
      return 'Overdue';
    }
    return switch (txStatus) {
      'awaiting_release' => 'Awaiting pickup',
      'released' => 'Released',
      'returned' => 'Returned',
      _ => switch (reqStatus) {
        'approved' => 'Approved',
        'declined' => 'Declined',
        'cancelled' => 'Cancelled',
        'expired' => 'Expired',
        _ => 'Pending',
      },
    };
  }

  Future<List<ChatItemCardData>> _loadSwitchableItems() async {
    final items = <ChatItemCardData>[];
    try {
      final rows = await widget.client.rpc(
        'list_direct_booking_items',
        params: {'target_request_id': widget.requestId},
      );
      if (rows is List) {
        for (final raw in rows) {
          if (raw is! Map) continue;
          final row = Map<String, dynamic>.from(raw);
          final id = (row['listing_id'] as num?)?.toInt();
          final reqId = (row['request_id'] as num?)?.toInt();
          final isRent = row['request_type'] == 'rent';
          final fee = row['agreed_rental_fee'] as num?;
          final offer = isRent && fee != null
              ? 'Rental · ₱${fee.toStringAsFixed(fee % 1 == 0 ? 0 : 2)} · #$reqId'
              : '${isRent ? 'Rental' : 'Borrowing'} · #$reqId';
          items.add(
            ChatItemCardData(
              listingId: id,
              itemName: '${row['item_name'] ?? 'Equipment'}',
              status: _statusLabelForDirectRow(row),
              offer: offer,
              pickup: (row['pickup_location'] as String?)?.trim(),
            ),
          );
        }
      }
    } catch (_) {
      // Fallback to current booking item if RPC is unavailable.
    }

    if (items.isEmpty) {
      items.add(
        ChatItemCardData(
          listingId: widget.listingId,
          itemName: widget.itemTitle,
          status: widget.bookingStatus ?? 'Active',
          offer: widget.offerSummary ?? 'Current booking',
          pickup: widget.pickupLocation,
        ),
      );
    }
    return items;
  }

  Future<void> _openSwitchItemSheet() async {
    if (_sending) return;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final futureItems = _loadSwitchableItems();

    final picked = await showModalBottomSheet<ChatItemCardData>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          minChildSize: 0.35,
          maxChildSize: 0.85,
          builder: (_, controller) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HulamSpace.lg,
                  0,
                  HulamSpace.lg,
                  HulamSpace.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Switch transaction item',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Only direct bookings between you and your neighbor are shown here.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: FutureBuilder<List<ChatItemCardData>>(
                  future: futureItems,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const HulamSkeletonList(
                        style: HulamSkeletonStyle.row,
                        label: 'Loading items',
                      );
                    }
                    final list = snapshot.data ?? const [];
                    if (list.isEmpty) {
                      return const Center(
                        child: Text('No equipment items available to share.'),
                      );
                    }
                    return ListView.separated(
                      controller: controller,
                      padding: const EdgeInsets.all(HulamSpace.md),
                      itemCount: list.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: HulamSpace.xs),
                      itemBuilder: (context, index) {
                        final item = list[index];
                        return InkWell(
                          borderRadius: BorderRadius.circular(HulamRadius.md),
                          onTap: () => Navigator.of(sheetContext).pop(item),
                          child: Container(
                            padding: const EdgeInsets.all(HulamSpace.sm + 2),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(
                                HulamRadius.md,
                              ),
                              border: Border.all(
                                color: index == 0
                                    ? colors.primary.withValues(alpha: 0.45)
                                    : colors.outlineVariant.withValues(
                                        alpha: 0.7,
                                      ),
                              ),
                            ),
                            child: Row(
                              children: [
                                _ItemThumbnail(
                                  photoFuture: _photoFor(item.listingId),
                                  size: 56,
                                ),
                                const SizedBox(width: HulamSpace.sm + 2),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.itemName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item.offer,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colors.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      if (item.pickup != null &&
                                          item.pickup!.isNotEmpty)
                                        Text(
                                          'Pickup: ${item.pickup}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: HulamSpace.xs),
                                HulamStatusChip(
                                  label: item.status,
                                  tone: _toneForStatus(item.status),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (picked != null && mounted) {
      await _sendText(picked.encode());
    }
  }

  static HulamTone _toneForStatus(String status) {
    final lower = status.toLowerCase();
    if (lower.contains('overdue') ||
        lower.contains('declined') ||
        lower.contains('cancel') ||
        lower.contains('hidden')) {
      return HulamTone.danger;
    }
    if (lower.contains('available') ||
        lower.contains('active') ||
        lower.contains('approved') ||
        lower.contains('returned')) {
      return HulamTone.success;
    }
    if (lower.contains('released') || lower.contains('pickup')) {
      return HulamTone.info;
    }
    return HulamTone.attention;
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
    final pinnedStatus = widget.bookingStatus ?? 'Active';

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
            // Pinned current booking item context bar
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: HulamSpace.md,
                vertical: HulamSpace.sm,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(
                  bottom: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
              child: Row(
                children: [
                  _ItemThumbnail(
                    photoFuture: _photoFor(widget.listingId),
                    size: 44,
                  ),
                  const SizedBox(width: HulamSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.itemTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (pickup != null && pickup.isNotEmpty)
                          Text(
                            'Pickup: $pickup',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          )
                        else if (widget.offerSummary != null)
                          Text(
                            widget.offerSummary!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: HulamSpace.xs),
                  HulamStatusChip(
                    label: pinnedStatus,
                    tone: _toneForStatus(pinnedStatus),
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
                  ? const HulamSkeletonList(
                      style: HulamSkeletonStyle.chat,
                      count: 6,
                      label: 'Loading messages',
                    )
                  : _messages.isEmpty
                  ? RefreshIndicator(
                      onRefresh: () => _load(initial: false, force: true),
                      child: LayoutBuilder(
                        builder: (context, constraints) =>
                            SingleChildScrollView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: constraints.maxHeight,
                                ),
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(
                                      HulamSpace.xl,
                                    ),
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
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Tap + below to share or switch which item you are talking about.',
                                          textAlign: TextAlign.center,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () => _load(initial: false, force: true),
                      child: ListView.builder(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(HulamSpace.md),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final msg = _messages[index];
                          final isMine = msg['is_mine'] == true;
                          final sender = '${msg['sender_name'] ?? ''}';
                          final speaker = isMine
                              ? 'You'
                              : (sender.isNotEmpty ? sender : 'Neighbor');
                          final body = '${msg['body'] ?? ''}';
                          final time = _formatTime(
                            context,
                            msg['created_at'] as String?,
                          );
                          final itemCard = ChatItemCardData.tryParse(body);

                          if (itemCard != null) {
                            final itemLabel = time.isNotEmpty
                                ? '$speaker shared ${itemCard.itemName}, ${itemCard.offer}, ${itemCard.status}, $time'
                                : '$speaker shared ${itemCard.itemName}, ${itemCard.offer}, ${itemCard.status}';
                            return Semantics(
                              container: true,
                              label: itemLabel,
                              excludeSemantics: true,
                              child: Align(
                                alignment: isMine
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth:
                                        MediaQuery.sizeOf(context).width * 0.84,
                                  ),
                                  child: Container(
                                    margin: const EdgeInsets.only(
                                      bottom: HulamSpace.sm,
                                    ),
                                    padding: const EdgeInsets.all(
                                      HulamSpace.sm + 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.surface,
                                      borderRadius: BorderRadius.circular(
                                        HulamRadius.md,
                                      ),
                                      border: Border.all(
                                        color: colors.primary.withValues(
                                          alpha: 0.35,
                                        ),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.swap_horiz_rounded,
                                              size: 14,
                                              color: colors.primary,
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                isMine
                                                    ? 'You shared an item'
                                                    : '${sender.isNotEmpty ? sender : 'Neighbor'} shared an item',
                                                style: theme
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      color: colors.primary,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                            ),
                                            if (time.isNotEmpty)
                                              Text(
                                                time,
                                                style: theme
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      fontSize: 10,
                                                      color: colors
                                                          .onSurfaceVariant,
                                                    ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(
                                          height: HulamSpace.xs + 2,
                                        ),
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _ItemThumbnail(
                                              photoFuture: _photoFor(
                                                itemCard.listingId,
                                              ),
                                              size: 64,
                                            ),
                                            const SizedBox(
                                              width: HulamSpace.sm + 2,
                                            ),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    itemCard.itemName,
                                                    style: theme
                                                        .textTheme
                                                        .titleSmall
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    itemCard.offer,
                                                    style: theme
                                                        .textTheme
                                                        .bodySmall
                                                        ?.copyWith(
                                                          color: colors.primary,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                  if (itemCard.pickup != null &&
                                                      itemCard
                                                          .pickup!
                                                          .isNotEmpty)
                                                    Text(
                                                      'Pickup: ${itemCard.pickup}',
                                                      style: theme
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            color: colors
                                                                .onSurfaceVariant,
                                                          ),
                                                    ),
                                                  const SizedBox(height: 6),
                                                  HulamStatusChip(
                                                    label: itemCard.status,
                                                    tone: _toneForStatus(
                                                      itemCard.status,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }

                          final bubbleLabel = time.isNotEmpty
                              ? '$speaker: $body, $time'
                              : '$speaker: $body';
                          return Semantics(
                            container: true,
                            label: bubbleLabel,
                            excludeSemantics: true,
                            child: Align(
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
                                                    ? colors.onPrimary
                                                          .withValues(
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
                            ),
                          );
                        },
                      ),
                    ),
            ),
            // Quick-reply chips for 1-tap pickup/return coordination
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: HulamSpace.md,
                vertical: 4,
              ),
              child: Row(
                children: [
                  for (final reply in const [
                    'On my way for pickup',
                    'Ready at the pickup spot',
                    'Returning the item now',
                    'Thank you!',
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: HulamSpace.xs),
                      child: ActionChip(
                        label: Text(reply),
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        onPressed: _sending ? null : () => _sendText(reply),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.xs,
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
                  IconButton(
                    tooltip: 'Switch or share an item',
                    onPressed: _sending ? null : _openSwitchItemSheet,
                    icon: const Icon(Icons.add_circle_outline_rounded),
                    color: colors.primary,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: !_sending,
                      minLines: 1,
                      maxLines: 4,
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
                      onSubmitted: (_) => _sendText(),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'Send message',
                    onPressed: _sending ? null : () => _sendText(),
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

class _ItemThumbnail extends StatelessWidget {
  const _ItemThumbnail({required this.photoFuture, required this.size});

  final Future<String?> photoFuture;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(HulamRadius.sm),
        child: Container(
          width: size,
          height: size,
          color: colors.surfaceContainerHighest,
          child: FutureBuilder<String?>(
            future: photoFuture,
            builder: (context, snapshot) {
              final url = snapshot.data;
              if (url == null || url.isEmpty) {
                return Icon(
                  Icons.handyman_outlined,
                  size: size * 0.45,
                  color: colors.onSurfaceVariant,
                );
              }
              return Image.network(
                url,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : const HulamSkeletonImage(),
                errorBuilder: (_, _, _) => Icon(
                  Icons.handyman_outlined,
                  size: size * 0.45,
                  color: colors.onSurfaceVariant,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
