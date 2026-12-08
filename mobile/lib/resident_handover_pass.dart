import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'hulam_formatters.dart';
import 'pickup_map.dart';
import 'resident_booking_chat.dart';
import 'resident_borrower_indicators.dart';
import 'resident_borrower_rating_card.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';
import 'resident_wallet.dart';
import 'return_proof_photos.dart';

/// Parsed view model for a HULAM booking handover, derived purely from the
/// existing `equipment_requests` and `equipment_transactions` rows.
class HandoverPassData {
  const HandoverPassData({
    required this.requestId,
    this.listingId,
    required this.itemName,
    required this.reference,
    required this.offerType,
    required this.isOwner,
    required this.startDate,
    required this.endDate,
    required this.statusLabel,
    required this.requestStatus,
    required this.transactionStatus,
    required this.depositConfirmedAt,
    required this.releasedAt,
    required this.returnDueAt,
    required this.returnedAt,
    required this.isOverdue,
    this.counterpartName,
    this.pickupLocation,
    this.pickupLat,
    this.pickupLng,
    this.agreedRentalFee,
    this.depositAmount,
    this.serviceFee,
    this.paymentStatus,
    this.paymentMethod,
    this.paymongoCheckoutUrl,
    this.borrowerAvgRating,
    this.borrowerRatingCount = 0,
    this.bookingRating,
    this.earlyReturnRequestedAt,
    this.earlyReturnNote,
    this.borrowerReturnPhotoPath,
    this.lenderReturnPhotoPath,
    this.discountPercent = 0,
    this.originalDepositAmount,
    this.originalRentalFee,
    this.trustPointsUsed = 0,
    this.depositIsRefundable = true,
  });

  factory HandoverPassData.fromRow(
    Map<String, dynamic> request, {
    required bool isOwner,
    DateTime? now,
  }) {
    final transaction = switch (request['equipment_transactions']) {
      [final Map<String, dynamic> row] => row,
      final Map<String, dynamic> row => row,
      _ => null,
    };
    final txStatus = transaction?['transaction_status'] as String?;
    final reqStatus = (request['request_status'] as String?) ?? 'pending';
    final statusLabel = switch (txStatus) {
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
    final offerType = request['request_type'] == 'rent'
        ? 'Rental'
        : 'Borrowing';
    final requestId = request['request_id'] as int;
    final itemName = switch (request['equipment_listings']) {
      {'item_name': final String name} => name,
      _ => null,
    };
    final pickupLocation = switch (request['equipment_listings']) {
      {'pickup_location': final String loc} when loc.trim().isNotEmpty =>
        loc.trim(),
      _ => null,
    };
    final listingMap = request['equipment_listings'] is Map<String, dynamic>
        ? request['equipment_listings'] as Map<String, dynamic>
        : null;
    final pickupCoords = listingMap != null
        ? PickupCoordinates.fromRow(listingMap)
        : null;
    final returnDueAt = transaction?['return_due_at'] as String?;
    final parsedReturnDueAt = returnDueAt != null
        ? DateTime.tryParse(returnDueAt)
        : null;
    final isOverdue =
        txStatus == 'released' &&
        parsedReturnDueAt != null &&
        parsedReturnDueAt.isBefore(now ?? DateTime.now());

    return HandoverPassData(
      requestId: requestId,
      listingId: request['listing_id'] as int?,
      itemName: itemName,
      reference: '$offerType request #$requestId',
      offerType: offerType,
      isOwner: isOwner,
      startDate: request['requested_start_date'] as String,
      endDate: request['requested_end_date'] as String,
      statusLabel: statusLabel,
      requestStatus: reqStatus,
      transactionStatus: txStatus,
      depositConfirmedAt: transaction?['deposit_confirmed_at'] as String?,
      releasedAt: transaction?['released_at'] as String?,
      returnDueAt: returnDueAt,
      returnedAt: transaction?['returned_at'] as String?,
      isOverdue: isOverdue,
      counterpartName: request['counterpart_name'] as String?,
      pickupLocation: pickupLocation,
      pickupLat: pickupCoords?.lat,
      pickupLng: pickupCoords?.lng,
      agreedRentalFee: transaction?['agreed_rental_fee'] as num?,
      depositAmount: transaction?['deposit_amount'] as num?,
      serviceFee: transaction?['service_fee'] as num?,
      paymentStatus: transaction?['payment_status'] as String?,
      paymentMethod: transaction?['payment_method'] as String?,
      paymongoCheckoutUrl: transaction?['paymongo_checkout_url'] as String?,
      borrowerAvgRating: request['borrower_avg_rating'] as num?,
      borrowerRatingCount: (request['borrower_rating_count'] as int?) ?? 0,
      bookingRating: request['booking_rating'] as int?,
      earlyReturnRequestedAt:
          transaction?['early_return_requested_at'] as String?,
      earlyReturnNote: (transaction?['early_return_note'] as String?)?.trim(),
      borrowerReturnPhotoPath:
          (transaction?['borrower_return_photo_path'] as String?)?.trim(),
      lenderReturnPhotoPath:
          (transaction?['lender_return_photo_path'] as String?)?.trim(),
      discountPercent: (transaction?['discount_percent'] as num?)?.toInt() ?? 0,
      originalDepositAmount: transaction?['original_deposit_amount'] as num?,
      originalRentalFee: transaction?['original_rental_fee'] as num?,
      trustPointsUsed:
          (transaction?['trust_points_used'] as num?)?.toInt() ?? 0,
      depositIsRefundable:
          (transaction?['deposit_is_refundable'] as bool?) ?? true,
    );
  }

  final int requestId;
  final int? listingId;
  final String? itemName;
  final String reference;
  final String offerType;
  final bool isOwner;
  final String startDate;
  final String endDate;
  final String statusLabel;
  final String requestStatus;
  final String? transactionStatus;
  final String? depositConfirmedAt;
  final String? releasedAt;
  final String? returnDueAt;
  final String? returnedAt;
  final bool isOverdue;
  final String? counterpartName;
  final String? pickupLocation;
  final double? pickupLat;
  final double? pickupLng;

  PickupCoordinates? get pickupCoordinates =>
      pickupLat != null && pickupLng != null
      ? PickupCoordinates(lat: pickupLat!, lng: pickupLng!)
      : null;
  final num? agreedRentalFee;
  final num? depositAmount;
  final num? serviceFee;
  final String? paymentStatus;
  final String? paymentMethod;
  final String? paymongoCheckoutUrl;
  final num? borrowerAvgRating;
  final int borrowerRatingCount;
  final int? bookingRating;
  final String? earlyReturnRequestedAt;
  final String? earlyReturnNote;
  final String? borrowerReturnPhotoPath;
  final String? lenderReturnPhotoPath;
  final int discountPercent;
  final num? originalDepositAmount;
  final num? originalRentalFee;
  final int trustPointsUsed;
  final bool depositIsRefundable;

  String? get formattedBorrowerRating {
    final avg = borrowerAvgRating;
    if (avg == null || borrowerRatingCount <= 0) return null;
    return '★ ${avg.toStringAsFixed(1)} ($borrowerRatingCount)';
  }

  String get displayTitle => itemName ?? reference;
  String get roleLabel => isOwner ? 'Lending' : 'Borrowing';
  bool get isDeclined => statusLabel == 'Declined';
  bool get isCancelled => statusLabel == 'Cancelled';
  bool get isExpired => statusLabel == 'Expired';
  bool get isReturned => statusLabel == 'Returned';

  /// Declined, cancelled or expired: the request never became a handover.
  bool get isClosed => isDeclined || isCancelled || isExpired;
  bool get isHistory => isClosed || isReturned;

  num get effectiveDeposit => depositAmount ?? 100;

  String get formattedDeposit => formatPeso(effectiveDeposit);

  num get computedServiceFee {
    if (serviceFee != null) return serviceFee!;
    final fee = agreedRentalFee;
    if (offerType == 'Rental' && fee != null && fee > 0) {
      final fivePercent = (fee * 0.05 * 100).round() / 100;
      return fivePercent < 10 ? 10 : fivePercent;
    }
    return 0;
  }

  num? get totalPayable {
    if (transactionStatus == null) return null;
    if (offerType == 'Rental') {
      return effectiveDeposit + (agreedRentalFee ?? 0) + computedServiceFee;
    }
    return effectiveDeposit;
  }

  bool get canPayViaPaymongo =>
      !isOwner &&
      transactionStatus == 'awaiting_release' &&
      depositConfirmedAt == null &&
      paymentStatus != 'paid' &&
      (totalPayable ?? 0) > 0;

  String? get formattedAgreedFee {
    final fee = agreedRentalFee;
    if (fee == null) return null;
    return formatPeso(fee);
  }

  String get formattedServiceFee => formatPeso(computedServiceFee);

  String? get formattedTotalPayable {
    final total = totalPayable;
    if (total == null) return null;
    return formatPeso(total);
  }

  String? get counterpartLabel {
    final name = counterpartName?.trim();
    if (name == null || name.isEmpty) return null;
    return isOwner ? 'Borrower: $name' : 'Owner: $name';
  }

  /// Current handover step (1..4). 5 means completed (all 4 notches done).
  int get currentStep {
    if (isReturned) return 5;
    if (isClosed) return 1;
    if (transactionStatus == 'released') return 4;
    if (transactionStatus == 'awaiting_release') {
      return depositConfirmedAt == null ? 2 : 3;
    }
    return 1;
  }

  bool get isAwaitingDeposit =>
      transactionStatus == 'awaiting_release' && depositConfirmedAt == null;

  bool get isReadyToRelease =>
      transactionStatus == 'awaiting_release' && depositConfirmedAt != null;

  /// Plain-language next action shown at the bottom of each booking card.
  String get nextActionHint {
    if (isOverdue) {
      return isOwner
          ? 'Overdue · Tap to mark returned'
          : 'Overdue · Return item now';
    }
    if (isReturned) {
      return isOwner && bookingRating == null
          ? 'Returned · Tap to rate borrower'
          : 'View booking summary';
    }
    if (isClosed) return 'View booking summary';
    if (isAwaitingDeposit) {
      return isOwner
          ? 'Waiting for borrower’s GCash deposit'
          : 'Tap to pay ${formattedTotalPayable ?? formattedDeposit} via GCash';
    }
    if (isReadyToRelease) {
      return isOwner
          ? 'Deposit paid · Tap to release item'
          : 'Deposit paid · Ready for pickup';
    }
    if (transactionStatus == 'released') {
      if (earlyReturnRequestedAt != null) {
        return isOwner
            ? 'Early return requested · Tap to confirm return'
            : 'Early return requested · Waiting for owner';
      }
      return isOwner
          ? 'Borrowed · Tap when returned'
          : 'In your care · View return details';
    }
    return isOwner ? 'Tap to review & approve' : 'Waiting for owner approval';
  }

  bool get isYourTurn {
    if (isHistory) return false;
    if (isAwaitingDeposit) return !isOwner;
    return isOwner &&
        (statusLabel == 'Pending' ||
            statusLabel == 'Approved' ||
            isReadyToRelease ||
            transactionStatus == 'released');
  }

  bool get canDecline => isOwner && statusLabel == 'Pending';
  bool get canCancel => !isOwner && statusLabel == 'Pending';

  (String label, String rpcAction)? get ownerPrimaryAction {
    if (!isOwner) return null;
    return switch (statusLabel) {
      'Pending' || 'Approved' => ('Approve request', 'approve'),
      'Awaiting pickup' =>
        depositConfirmedAt == null ? null : ('Release item now', 'release'),
      'Released' => ('Confirm item returned', 'return'),
      _ => null,
    };
  }

  HulamTone get statusTone {
    if (isOverdue || isDeclined) return HulamTone.danger;
    if (isCancelled || isExpired) return HulamTone.neutral;
    if (isReturned) return HulamTone.success;
    if (isYourTurn) return HulamTone.attention;
    return HulamTone.info;
  }

  String get turnBannerTitle {
    if (isOverdue) return 'Overdue · Past return deadline';
    if (isReturned) return 'Completed · Returned';
    if (isDeclined) return 'Closed · Request declined';
    if (isCancelled) return 'Closed · Request cancelled';
    if (isExpired) return 'Closed · Request expired';
    if (isAwaitingDeposit) {
      return isOwner
          ? 'Waiting on borrower · Step 2 of 4'
          : 'Action needed · Step 2 of 4';
    }
    if (isOwner) return 'Action needed · Step $currentStep of 4';
    return 'Waiting on owner · Step $currentStep of 4';
  }

  String get activeStepHeading {
    if (isOverdue) {
      return isOwner ? 'Item is overdue for return' : 'Return is overdue';
    }
    if (isReturned) return 'Handover completed';
    if (isDeclined) return 'Request declined';
    if (isCancelled) return 'Request cancelled';
    if (isExpired) return 'Request expired';
    return switch (currentStep) {
      1 =>
        isOwner ? 'Approve or decline request' : 'Waiting for owner approval',
      2 =>
        isOwner
            ? 'Awaiting PayMongo GCash deposit'
            : 'Pay deposit via PayMongo GCash',
      3 => isOwner ? 'Release item for pickup' : 'Ready for pickup',
      _ => isOwner ? 'Track return' : 'Item in your care',
    };
  }

  String get activeStepBody {
    if (isOverdue) {
      return isOwner
          ? 'Past the 11:59 PM deadline. Follow up with your neighbor and mark it returned once back in hand so your calendar frees up.'
          : 'Past the 11:59 PM deadline. Return the item to the owner as soon as possible so they can close this booking.';
    }
    if (isReturned) {
      if (!depositIsRefundable && trustPointsUsed > 0) {
        return 'This equipment has been returned and any remaining dates are free again. The deposit was covered using $trustPointsUsed Trust Points (non-refundable).';
      }
      return 'This equipment has been returned and any remaining dates are free again. The refundable deposit ($formattedDeposit) is cleared for return settlement to your On-App Balance.';
    }
    if (isDeclined) {
      return 'This request was declined. You can browse other available Barangay 10 listings anytime.';
    }
    if (isCancelled) {
      return 'This request was cancelled before approval. You can submit a new request anytime.';
    }
    if (isExpired) {
      return 'The owner didn’t respond before the start date, so this request expired. You can request new dates anytime.';
    }
    return switch (currentStep) {
      1 =>
        isOwner
            ? 'Approving reserves these dates and opens the PayMongo GCash deposit step.'
            : 'Your request has been sent. Once the owner approves, you can settle the deposit via PayMongo GCash.',
      2 =>
        isOwner
            ? (offerType == 'Rental'
                  ? 'Waiting for the borrower to pay the refundable deposit and rental fee via PayMongo GCash. Pickup unlocks automatically once paid.'
                  : 'Waiting for the borrower to pay the refundable deposit via PayMongo GCash. Pickup unlocks automatically once paid.')
            : (offerType == 'Rental'
                  ? 'Pay the refundable deposit and rental fee via PayMongo GCash below. Pickup unlocks automatically once confirmed.'
                  : 'Pay the refundable security deposit via PayMongo GCash below. Pickup unlocks automatically once confirmed.'),
      3 =>
        isOwner
            ? 'Deposit is confirmed. Tap below once you hand the item over for pickup.'
            : 'Deposit is confirmed. Meet the owner in person so they can record item release.',
      _ =>
        isOwner
            ? 'Tap below as soon as the item is returned. Returning early frees remaining dates.'
            : 'Return the item before 11:59 PM on the last booked day. The owner will mark it returned here.',
    };
  }
}

/// Full Field Pass hero screen for completing or tracking a booking handover.
class ResidentHandoverPassScreen extends StatefulWidget {
  const ResidentHandoverPassScreen({
    super.key,
    required this.client,
    required this.initialData,
  });

  final SupabaseClient client;
  final HandoverPassData initialData;

  @override
  State<ResidentHandoverPassScreen> createState() =>
      _ResidentHandoverPassScreenState();
}

class _ResidentHandoverPassScreenState extends State<ResidentHandoverPassScreen>
    with WidgetsBindingObserver {
  late HandoverPassData _data = widget.initialData;
  String? _activeAction;
  String? _errorMessage;
  bool _changed = false;
  bool _awaitingPaymongoReturn = false;
  int? _submittedRating;
  String? _submittedComment;
  int _selectedStars = 5;
  final _ratingCommentController = TextEditingController();
  bool _submittingRating = false;
  String? _ratingError;
  ResidentWalletSummary? _wallet;

  bool get _busy => _activeAction != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _submittedRating = _data.bookingRating;
    _loadWallet();
    if (_data.isReturned) {
      _loadExistingRating();
    }
  }

  Future<void> _loadWallet() async {
    final wallet = await fetchResidentWalletSummary(widget.client);
    if (!mounted) return;
    setState(() => _wallet = wallet);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ratingCommentController.dispose();
    super.dispose();
  }

  Future<void> _loadExistingRating() async {
    try {
      final rows = await widget.client.rpc<PostgrestList>(
        'get_booking_borrower_rating',
        params: {'target_request_id': _data.requestId},
      );
      if (!mounted || rows.isEmpty) return;
      final row = rows.first;
      final rating = row['rating'];
      if (rating is int) {
        setState(() {
          _submittedRating = rating;
          _submittedComment = (row['comment'] as String?)?.trim();
        });
      }
    } catch (_) {
      // Graceful fallback when mock or offline environment omits RPC.
    }
  }

  Future<void> _submitBorrowerRating() async {
    if (_submittingRating || _submittedRating != null) return;
    setState(() {
      _submittingRating = true;
      _ratingError = null;
    });
    final comment = _ratingCommentController.text.trim();
    try {
      await widget.client.rpc(
        'submit_borrower_rating',
        params: {
          'target_request_id': _data.requestId,
          'target_rating': _selectedStars,
          if (comment.isNotEmpty) 'target_comment': comment,
        },
      );
      if (!mounted) return;
      setState(() {
        _submittedRating = _selectedStars;
        _submittedComment = comment.isEmpty ? null : comment;
        _changed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Borrower rating submitted.')),
      );
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() {
        _ratingError = e.message.isNotEmpty
            ? e.message
            : 'Could not submit borrower rating. Try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _ratingError = 'Could not submit borrower rating. Try again.';
      });
    } finally {
      if (mounted) setState(() => _submittingRating = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _awaitingPaymongoReturn &&
        mounted &&
        !_busy) {
      _awaitingPaymongoReturn = false;
      _refresh();
    }
  }

  Future<HandoverPassData> _fetchPassData() async {
    final row = await widget.client
        .from('equipment_requests')
        .select(kHandoverRequestSelect)
        .eq('request_id', _data.requestId)
        .single();
    return HandoverPassData.fromRow({
      ...row,
      if (row['counterpart_name'] == null && _data.counterpartName != null)
        'counterpart_name': _data.counterpartName,
      if (row['borrower_avg_rating'] == null && _data.borrowerAvgRating != null)
        'borrower_avg_rating': _data.borrowerAvgRating,
      if (row['borrower_rating_count'] == null && _data.borrowerRatingCount > 0)
        'borrower_rating_count': _data.borrowerRatingCount,
      if (row['booking_rating'] == null && _data.bookingRating != null)
        'booking_rating': _data.bookingRating,
    }, isOwner: _data.isOwner);
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() {
      _activeAction = 'refresh';
      _errorMessage = null;
    });
    try {
      final refreshed = await _fetchPassData();
      await _loadWallet();
      if (!mounted) return;
      setState(() {
        _data = refreshed;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not refresh handover status. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _payWithPaymongo() async {
    if (_busy) return;
    setState(() {
      _activeAction = 'pay';
      _errorMessage = null;
    });
    try {
      final response = await widget.client.functions.invoke(
        'create-paymongo-checkout',
        body: {'request_id': _data.requestId},
      );
      final payload = response.data;
      final url = payload is Map ? payload['checkout_url'] as String? : null;
      if (url == null || url.isEmpty) {
        throw Exception('Missing checkout URL');
      }
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        if (!mounted) return;
        setState(() {
          _errorMessage = 'Could not open PayMongo GCash checkout in your browser. Please check that a browser is installed and try again.';
        });
        return;
      }
      _changed = true;
      _awaitingPaymongoReturn = true;
    } on FunctionException catch (e) {
      if (!mounted) return;
      final detail = e.details is Map ? e.details['error']?.toString() : null;
      setState(() {
        _errorMessage = detail != null && detail.isNotEmpty
            ? '$detail (HTTP ${e.status})'
            : 'Could not open PayMongo GCash checkout (HTTP ${e.status}). Try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not open PayMongo GCash checkout. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _advance(String action) async {
    if (_busy) return;
    setState(() {
      _activeAction = 'advance';
      _errorMessage = null;
    });
    try {
      await widget.client.rpc(
        'advance_equipment_request',
        params: {'target_request_id': _data.requestId, 'action': action},
      );
      _changed = true;
      final refreshed = await _fetchPassData();
      if (!mounted) return;
      setState(() {
        _data = refreshed;
      });
      final successMessage = switch (action) {
        'approve' => 'Request approved. Awaiting deposit before pickup.',
        'confirm_deposit' => 'Deposit confirmed. Ready to release.',
        'release' => 'Item marked released.',
        'return' => 'Return recorded.',
        _ => 'Action saved.',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(successMessage)));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not complete that step. Check your connection, dates, and deposit status, then try again.';
      });
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _settleWithWalletOrPoints({
    bool useTrustPoints = false,
    bool useWalletBalance = false,
  }) async {
    if (_busy) return;
    setState(() {
      _activeAction = 'settle';
      _errorMessage = null;
    });
    try {
      await widget.client.rpc(
        'settle_booking_payment',
        params: {
          'target_request_id': _data.requestId,
          'use_trust_points_for_deposit': useTrustPoints,
          'use_wallet_balance': useWalletBalance,
        },
      );
      _changed = true;
      final refreshed = await _fetchPassData();
      await _loadWallet();
      if (!mounted) return;
      setState(() {
        _data = refreshed;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            useTrustPoints && !useWalletBalance
                ? 'Trust Points applied to non-refundable deposit.'
                : 'Booking payment settled.',
          ),
        ),
      );
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message.isNotEmpty
            ? e.message
            : 'Could not settle payment. Please try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not settle payment. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _showEarlyReturnSheet() async {
    if (_busy) return;
    String noteText = _data.earlyReturnNote ?? '';
    String? uploadedPhotoPath = _data.borrowerReturnPhotoPath;
    bool uploadingPhoto = false;
    String? sheetError;

    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final theme = Theme.of(sheetContext);
          final colors = theme.colorScheme;
          Future<void> pickPhoto(ImageSource source) async {
            if (uploadingPhoto) return;
            setSheetState(() {
              uploadingPhoto = true;
              sheetError = null;
            });
            try {
              final path = await pickAndUploadReturnProofPhoto(
                client: widget.client,
                requestId: _data.requestId,
                isOwner: false,
                source: source,
              );
              if (sheetContext.mounted) {
                setSheetState(() {
                  if (path != null) uploadedPhotoPath = path;
                  uploadingPhoto = false;
                });
              }
            } catch (_) {
              if (sheetContext.mounted) {
                setSheetState(() {
                  uploadingPhoto = false;
                  sheetError = 'Could not upload proof photo. Try again.';
                });
              }
            }
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                HulamSpace.lg,
                0,
                HulamSpace.lg,
                MediaQuery.viewInsetsOf(sheetContext).bottom + HulamSpace.lg,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Request early return',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: HulamSpace.xs),
                    Text(
                      'Let the lender know you are ready to return the item early. Only the lender can confirm the return.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: HulamSpace.md),
                    TextFormField(
                      initialValue: noteText,
                      maxLength: 300,
                      minLines: 2,
                      maxLines: 4,
                      onChanged: (value) => noteText = value,
                      decoration: const InputDecoration(
                        labelText: 'Return note (optional)',
                        hintText: 'e.g. Ready to drop off at Purok 3 today',
                      ),
                    ),
                    const SizedBox(height: HulamSpace.sm),
                    Text(
                      'Proof photo (optional)',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: HulamSpace.xs),
                    Wrap(
                      spacing: HulamSpace.sm,
                      runSpacing: HulamSpace.xs,
                      children: [
                        OutlinedButton.icon(
                          onPressed: uploadingPhoto
                              ? null
                              : () => pickPhoto(ImageSource.camera),
                          icon: const Icon(
                            Icons.photo_camera_outlined,
                            size: 18,
                          ),
                          label: const Text('Take photo'),
                        ),
                        OutlinedButton.icon(
                          onPressed: uploadingPhoto
                              ? null
                              : () => pickPhoto(ImageSource.gallery),
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                          ),
                          label: const Text('Gallery'),
                        ),
                      ],
                    ),
                    if (uploadedPhotoPath != null &&
                        uploadedPhotoPath!.isNotEmpty) ...[
                      const SizedBox(height: HulamSpace.xs),
                      Text(
                        'Proof photo attached.',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    if (sheetError != null) ...[
                      const SizedBox(height: HulamSpace.xs),
                      Text(
                        sheetError!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: HulamSpace.md),
                    FilledButton(
                      onPressed: uploadingPhoto
                          ? null
                          : () => Navigator.pop(sheetContext, true),
                      child: Text(
                        uploadingPhoto
                            ? 'Uploading photo…'
                            : 'Send early return request',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    final trimmedNote = noteText.trim();
    if (!mounted || submitted != true) return;

    setState(() {
      _activeAction = 'early_return';
      _errorMessage = null;
    });
    try {
      await widget.client.rpc(
        'request_early_return',
        params: {
          'target_request_id': _data.requestId,
          if (trimmedNote.isNotEmpty) 'note': trimmedNote,
          if (uploadedPhotoPath != null && uploadedPhotoPath!.isNotEmpty)
            'proof_photo_path': uploadedPhotoPath,
        },
      );
      _changed = true;
      final refreshed = await _fetchPassData();
      if (!mounted) return;
      setState(() => _data = refreshed);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Early return request sent to lender.')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not send early return request. Try again.';
      });
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _showConfirmReturnSheet() async {
    if (_busy) return;
    String? uploadedPhotoPath = _data.lenderReturnPhotoPath;
    bool uploadingPhoto = false;
    String? sheetError;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final theme = Theme.of(sheetContext);
          final colors = theme.colorScheme;
          Future<void> pickPhoto(ImageSource source) async {
            if (uploadingPhoto) return;
            setSheetState(() {
              uploadingPhoto = true;
              sheetError = null;
            });
            try {
              final path = await pickAndUploadReturnProofPhoto(
                client: widget.client,
                requestId: _data.requestId,
                isOwner: true,
                source: source,
              );
              if (sheetContext.mounted) {
                setSheetState(() {
                  if (path != null) uploadedPhotoPath = path;
                  uploadingPhoto = false;
                });
              }
            } catch (_) {
              if (sheetContext.mounted) {
                setSheetState(() {
                  uploadingPhoto = false;
                  sheetError = 'Could not upload proof photo. Try again.';
                });
              }
            }
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.lg,
                0,
                HulamSpace.lg,
                HulamSpace.lg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Confirm item returned',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: HulamSpace.xs),
                  Text(
                    'Confirm you received the item in good condition. Remaining booked dates will be freed immediately.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: HulamSpace.md),
                  Text(
                    'Return proof photo (optional)',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: HulamSpace.xs),
                  Wrap(
                    spacing: HulamSpace.sm,
                    runSpacing: HulamSpace.xs,
                    children: [
                      OutlinedButton.icon(
                        onPressed: uploadingPhoto
                            ? null
                            : () => pickPhoto(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('Take photo'),
                      ),
                      OutlinedButton.icon(
                        onPressed: uploadingPhoto
                            ? null
                            : () => pickPhoto(ImageSource.gallery),
                        icon: const Icon(
                          Icons.photo_library_outlined,
                          size: 18,
                        ),
                        label: const Text('Gallery'),
                      ),
                    ],
                  ),
                  if (uploadedPhotoPath != null &&
                      uploadedPhotoPath!.isNotEmpty) ...[
                    const SizedBox(height: HulamSpace.xs),
                    Text(
                      'Proof photo attached.',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (sheetError != null) ...[
                    const SizedBox(height: HulamSpace.xs),
                    Text(
                      sheetError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: HulamSpace.md),
                  FilledButton(
                    onPressed: uploadingPhoto
                        ? null
                        : () => Navigator.pop(sheetContext, true),
                    child: Text(
                      uploadingPhoto
                          ? 'Uploading photo…'
                          : 'Confirm item returned',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (!mounted || confirmed != true) return;
    setState(() {
      _activeAction = 'advance';
      _errorMessage = null;
    });
    try {
      await widget.client.rpc(
        'confirm_equipment_return',
        params: {
          'target_request_id': _data.requestId,
          if (uploadedPhotoPath != null && uploadedPhotoPath!.isNotEmpty)
            'proof_photo_path': uploadedPhotoPath,
        },
      );
      _changed = true;
      final refreshed = await _fetchPassData();
      await _loadWallet();
      if (!mounted) return;
      setState(() => _data = refreshed);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Return confirmed.')));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Could not confirm return. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _confirmTerminalAction({
    required String title,
    required String content,
    required String confirmLabel,
    required String rpcName,
    required String errorMessage,
  }) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep request'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _activeAction = 'terminal';
      _errorMessage = null;
    });
    try {
      await widget.client.rpc(
        rpcName,
        params: {'target_request_id': _data.requestId},
      );
      _changed = true;
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = errorMessage;
        _activeAction = null;
      });
    }
  }

  Future<void> _decline() => _confirmTerminalAction(
    title: 'Decline this request?',
    content: 'Your neighbor will see that this request was declined.',
    confirmLabel: 'Decline',
    rpcName: 'decline_equipment_request',
    errorMessage: 'Could not decline the request. Please try again.',
  );

  Future<void> _cancel() => _confirmTerminalAction(
    title: 'Cancel this request?',
    content: 'Your pending request will be cancelled before owner approval.',
    confirmLabel: 'Cancel request',
    rpcName: 'cancel_equipment_request',
    errorMessage: 'Could not cancel the request. Please try again.',
  );

  String _formatDate(BuildContext context, String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    return MaterialLocalizations.of(context).formatMediumDate(parsed);
  }

  String _formatTimestamp(BuildContext context, String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final loc = MaterialLocalizations.of(context);
    final localTime = parsed.toLocal();
    final time = loc.formatTimeOfDay(
      TimeOfDay.fromDateTime(localTime),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${loc.formatMediumDate(localTime)} · $time';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final data = _data;
    final primaryAction = data.ownerPrimaryAction;
    final tone = data.statusTone;
    final topBg = status.background[tone]!;
    final topFg = status.foreground[tone]!;
    final completedSteps = <(String, String)>[
      if (!data.isClosed && data.currentStep > 1)
        ('1. Request approved', 'Approved'),
      if (!data.isClosed && data.currentStep > 2)
        (
          data.paymentStatus == 'paid'
              ? switch (data.paymentMethod) {
                  'trust_points' => '2. Trust Points deposit settled',
                  'wallet' => '2. Paid via On-App Balance',
                  'trust_points_and_wallet' =>
                    '2. Paid via Trust Points & On-App Balance',
                  _ => '2. PayMongo GCash deposit paid',
                }
              : '2. In-person deposit confirmed',
          data.depositConfirmedAt != null
              ? _formatTimestamp(context, data.depositConfirmedAt!)
              : 'Confirmed',
        ),
      if (!data.isClosed && data.currentStep > 3)
        (
          '3. Item released',
          data.releasedAt != null
              ? _formatTimestamp(context, data.releasedAt!)
              : 'Released',
        ),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) {
          Navigator.pop(context, _changed);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: forest,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                // High-Contrast Field Pass Header
                Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [forest, forestDeep],
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(
                    HulamSpace.lg,
                    HulamSpace.xs,
                    HulamSpace.lg,
                    HulamSpace.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TextButton.icon(
                            onPressed: _busy
                                ? null
                                : () => Navigator.pop(context, _changed),
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xffd7e8df),
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                            ),
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              size: 18,
                            ),
                            label: const Text('Back'),
                          ),
                          const Spacer(),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: HulamSpace.md,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.24),
                                ),
                              ),
                              child: Text(
                                data.roleLabel.toLowerCase() ==
                                        data.offerType.toLowerCase()
                                    ? data.roleLabel
                                    : '${data.roleLabel} · ${data.offerType}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: HulamSpace.sm),
                      Semantics(
                        header: true,
                        child: Text(
                          data.displayTitle,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (data.counterpartLabel
                          case final String counterpart) ...[
                        const SizedBox(height: HulamSpace.xs),
                        Wrap(
                          spacing: HulamSpace.sm,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              counterpart,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: const Color(0xffc7ddd1),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (data.isOwner)
                              BorrowerTrustBadge(
                                onDark: true,
                                summary: BorrowerTrustSummary(
                                  averageRating: data.borrowerAvgRating
                                      ?.toDouble(),
                                  ratingCount: data.borrowerRatingCount,
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (data.pickupLocation case final String pickup) ...[
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Icon(
                                Icons.location_on_outlined,
                                size: 14,
                                color: Color(0xffc7ddd1),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                'Pickup: $pickup',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: const Color(0xffc7ddd1),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: HulamSpace.md),
                      if (MediaQuery.textScalerOf(context).scale(1) >= 1.5)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _HeaderMetaCard(
                              label: 'Booked dates',
                              value: data.startDate == data.endDate
                                  ? _formatDate(context, data.startDate)
                                  : '${_formatDate(context, data.startDate)} – ${_formatDate(context, data.endDate)}',
                            ),
                            const SizedBox(height: HulamSpace.sm),
                            _HeaderMetaCard(
                              label: data.formattedAgreedFee != null
                                  ? 'Agreed fee'
                                  : 'Reference',
                              value: data.formattedAgreedFee ?? data.reference,
                            ),
                          ],
                        )
                      else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 6,
                              child: _HeaderMetaCard(
                                label: 'Booked dates',
                                value: data.startDate == data.endDate
                                    ? _formatDate(context, data.startDate)
                                    : '${_formatDate(context, data.startDate)} – ${_formatDate(context, data.endDate)}',
                              ),
                            ),
                            const SizedBox(width: HulamSpace.sm),
                            Expanded(
                              flex: 5,
                              child: _HeaderMetaCard(
                                label: data.formattedAgreedFee != null
                                    ? 'Agreed fee'
                                    : 'Reference',
                                value:
                                    data.formattedAgreedFee ?? data.reference,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                // Sheet body with strict 1 → 2 → 3 → 4 chronological flow
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: theme.scaffoldBackgroundColor,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: RefreshIndicator(
                        onRefresh: _refresh,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(
                            HulamSpace.lg,
                            HulamSpace.lg,
                            HulamSpace.lg,
                            HulamSpace.xl,
                          ),
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 46),
                              child: OutlinedButton.icon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => BookingChatScreen(
                                      client: widget.client,
                                      requestId: data.requestId,
                                      listingId: data.listingId,
                                      itemTitle: data.displayTitle,
                                      bookingStatus: data.isOverdue
                                          ? 'Overdue'
                                          : data.statusLabel,
                                      offerSummary:
                                          data.formattedAgreedFee != null
                                          ? '${data.offerType} · ${data.formattedAgreedFee}'
                                          : data.offerType,
                                      counterpartName: data.counterpartName,
                                      pickupLocation: data.pickupLocation,
                                    ),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.chat_bubble_outline,
                                  size: 18,
                                ),
                                label: Text(
                                  data.isOwner
                                      ? 'Message borrower'
                                      : 'Message owner',
                                ),
                              ),
                            ),
                            const SizedBox(height: HulamSpace.md),
                            if (data.pickupCoordinates case final coords?
                                when !data.isClosed &&
                                    (data.isOwner ||
                                        (data.requestStatus == 'approved' &&
                                            !data.isReturned))) ...[
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: data.isOwner
                                    ? OutlinedButton.icon(
                                        onPressed: () => Navigator.of(context)
                                            .push(
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    PickupDirectionsScreen(
                                                      pickup: coords,
                                                      itemTitle:
                                                          data.displayTitle,
                                                      pickupLandmark:
                                                          data.pickupLocation,
                                                      isOwnerPreview: true,
                                                    ),
                                              ),
                                            ),
                                        icon: const Icon(
                                          Icons.pin_drop_outlined,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'View pickup pin on map',
                                        ),
                                      )
                                    : FilledButton.tonalIcon(
                                        onPressed: () {
                                          final nav = Navigator.of(context);
                                          nav.push(
                                            MaterialPageRoute(
                                              builder: (_) => PickupDirectionsScreen(
                                                pickup: coords,
                                                itemTitle: data.displayTitle,
                                                pickupLandmark:
                                                    data.pickupLocation,
                                                onMessageOwner: () => nav.push(
                                                  MaterialPageRoute(
                                                    builder: (_) => BookingChatScreen(
                                                      client: widget.client,
                                                      requestId: data.requestId,
                                                      listingId: data.listingId,
                                                      itemTitle:
                                                          data.displayTitle,
                                                      bookingStatus:
                                                          data.isOverdue
                                                          ? 'Overdue'
                                                          : data.statusLabel,
                                                      offerSummary:
                                                          data.formattedAgreedFee !=
                                                              null
                                                          ? '${data.offerType} · ${data.formattedAgreedFee}'
                                                          : data.offerType,
                                                      counterpartName:
                                                          data.counterpartName,
                                                      pickupLocation:
                                                          data.pickupLocation,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.directions_rounded,
                                          size: 20,
                                        ),
                                        label: const Text(
                                          'Show directions to pickup (Live GPS)',
                                        ),
                                      ),
                              ),
                              const SizedBox(height: HulamSpace.md),
                            ],
                            if (completedSteps.isNotEmpty) ...[
                              _CompletedStepsCard(steps: completedSteps),
                              const SizedBox(height: HulamSpace.md),
                            ],

                            // Active Step + Fused Lock Bridge Card
                            Container(
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(
                                  HulamRadius.lg,
                                ),
                                border: Border.all(
                                  color: data.isOverdue
                                      ? status.foreground[HulamTone.danger]!
                                      : colors.outlineVariant.withValues(
                                          alpha: 0.75,
                                        ),
                                  width: 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Semantics(
                                    liveRegion: true,
                                    child: Container(
                                      width: double.infinity,
                                      color: topBg,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: HulamSpace.lg,
                                        vertical: HulamSpace.sm + 2,
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            data.isOverdue
                                                ? Icons.warning_amber_rounded
                                                : HulamStatusChip.defaultIcon(
                                                    tone,
                                                  ),
                                            size: 16,
                                            color: topFg,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              data.turnBannerTitle,
                                              style: theme.textTheme.labelMedium
                                                  ?.copyWith(
                                                    color: topFg,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(
                                      HulamSpace.lg,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Semantics(
                                          header: true,
                                          child: Text(
                                            data.activeStepHeading,
                                            style: theme.textTheme.titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(
                                          height: HulamSpace.xs + 2,
                                        ),
                                        Text(
                                          data.activeStepBody,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                        if (data.returnDueAt
                                            case final String due) ...[
                                          const SizedBox(height: HulamSpace.sm),
                                          Text(
                                            'Return due ${_formatTimestamp(context, due)}',
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  color: data.isOverdue
                                                      ? status
                                                            .foreground[HulamTone
                                                            .danger]
                                                      : colors.onSurfaceVariant,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ],
                                        if (data.returnedAt
                                            case final String returned) ...[
                                          const SizedBox(height: HulamSpace.xs),
                                          Text(
                                            'Returned ${_formatTimestamp(context, returned)}',
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  color:
                                                      status
                                                          .foreground[HulamTone
                                                          .success],
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ],
                                        if (_errorMessage
                                            case final String err) ...[
                                          const SizedBox(height: HulamSpace.md),
                                          Semantics(
                                            liveRegion: true,
                                            child: Container(
                                              width: double.infinity,
                                              padding: const EdgeInsets.all(
                                                HulamSpace.md,
                                              ),
                                              decoration: BoxDecoration(
                                                color:
                                                    status.background[HulamTone
                                                        .danger],
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      HulamRadius.sm,
                                                    ),
                                              ),
                                              child: Text(
                                                err,
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(
                                                      color:
                                                          status
                                                              .foreground[HulamTone
                                                              .danger],
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ],
                                        if (data.totalPayable != null) ...[
                                          const SizedBox(height: HulamSpace.sm),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(
                                              HulamSpace.md,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.surfaceContainerLow,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    HulamRadius.md,
                                                  ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Icon(
                                                      Icons
                                                          .account_balance_wallet_outlined,
                                                      size: 16,
                                                      color: colors.primary,
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Expanded(
                                                      child: Text(
                                                        data.paymentStatus !=
                                                                    'paid' &&
                                                                data.depositConfirmedAt !=
                                                                    null
                                                            ? 'Deposit & Fee Summary'
                                                            : (data.paymentMethod ==
                                                                      'trust_points' ||
                                                                  data.paymentMethod ==
                                                                      'wallet' ||
                                                                  data.paymentMethod ==
                                                                      'trust_points_and_wallet' ||
                                                                  data.trustPointsUsed >
                                                                      0)
                                                            ? 'Deposit & Fee Breakdown'
                                                            : 'PayMongo GCash Breakdown',
                                                        style: theme
                                                            .textTheme
                                                            .labelMedium
                                                            ?.copyWith(
                                                              color: colors
                                                                  .primary,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(
                                                  height: HulamSpace.xs,
                                                ),
                                                Text(
                                                  data.offerType == 'Rental' &&
                                                          data.agreedRentalFee !=
                                                              null
                                                      ? (!data.depositIsRefundable &&
                                                                data.trustPointsUsed >
                                                                    0
                                                            ? 'Deposit covered (${data.trustPointsUsed} Trust Points, non-refundable) · Rental ${data.formattedAgreedFee!} · Platform fee ${data.formattedServiceFee} (5%, min ₱10)'
                                                            : 'Deposit ${data.formattedDeposit} · Rental ${data.formattedAgreedFee!} · Platform fee ${data.formattedServiceFee} (5%, min ₱10)')
                                                      : data.depositIsRefundable
                                                      ? 'Refundable deposit ${data.formattedDeposit} · Free borrow'
                                                      : 'Deposit covered with ${data.trustPointsUsed} Trust Points (non-refundable) · Free borrow',
                                                  style: theme
                                                      .textTheme
                                                      .bodySmall
                                                      ?.copyWith(
                                                        color: colors
                                                            .onSurfaceVariant,
                                                        fontFeatures: const [
                                                          FontFeature.tabularFigures(),
                                                        ],
                                                      ),
                                                ),
                                                if (data.discountPercent >
                                                    0) ...[
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    '${data.discountPercent}% tier discount applied to deposit & rental fee',
                                                    style: theme
                                                        .textTheme
                                                        .labelSmall
                                                        ?.copyWith(
                                                          color: colors.primary,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                  ),
                                                ],
                                                const Divider(height: 12),
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .spaceBetween,
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        data.paymentStatus !=
                                                                    'paid' &&
                                                                data.depositConfirmedAt !=
                                                                    null
                                                            ? 'Total'
                                                            : (data.paymentMethod ==
                                                                      'trust_points' ||
                                                                  data.paymentMethod ==
                                                                      'wallet' ||
                                                                  data.paymentMethod ==
                                                                      'trust_points_and_wallet')
                                                            ? 'Total settled'
                                                            : 'Total (PayMongo GCash)',
                                                        style: theme
                                                            .textTheme
                                                            .labelMedium
                                                            ?.copyWith(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                      ),
                                                    ),
                                                    const SizedBox(
                                                      width: HulamSpace.sm,
                                                    ),
                                                    Text(
                                                      data.formattedTotalPayable!,
                                                      style: theme
                                                          .textTheme
                                                          .labelLarge
                                                          ?.copyWith(
                                                            color:
                                                                colors.primary,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            fontFeatures: const [
                                                              FontFeature.tabularFigures(),
                                                            ],
                                                          ),
                                                    ),
                                                  ],
                                                ),
                                                if (data.paymentStatus ==
                                                        'paid' ||
                                                    data.paymentStatus ==
                                                        'pending' ||
                                                    data.paymentStatus ==
                                                        'failed') ...[
                                                  const SizedBox(
                                                    height: HulamSpace.xs + 2,
                                                  ),
                                                  HulamStatusChip(
                                                    label: switch (data
                                                        .paymentStatus) {
                                                      'paid' => switch (data
                                                          .paymentMethod) {
                                                        'trust_points' => 'Trust Points deposit settled',
                                                        'wallet' ||
                                                        'trust_points_and_wallet' => 'On-App Balance payment settled',
                                                        _ => 'GCash payment settled',
                                                      },
                                                      'failed' => 'GCash payment failed — try again',
                                                      _ =>
                                                        'GCash payment pending',
                                                    },
                                                    tone: switch (data
                                                        .paymentStatus) {
                                                      'paid' =>
                                                        HulamTone.success,
                                                      'failed' =>
                                                        HulamTone.danger,
                                                      _ => HulamTone.attention,
                                                    },
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ],
                                        if (data.canPayViaPaymongo) ...[
                                          if (_wallet case final wallet?) ...[
                                            const SizedBox(
                                              height: HulamSpace.md,
                                            ),
                                            Container(
                                              width: double.infinity,
                                              padding: const EdgeInsets.all(
                                                HulamSpace.sm + 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color:
                                                    colors.surfaceContainerLow,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      HulamRadius.md,
                                                    ),
                                              ),
                                              child: Text(
                                                data.effectiveDeposit > 0 &&
                                                        data.trustPointsUsed ==
                                                            0 &&
                                                        wallet.trustPoints <
                                                            data.effectiveDeposit
                                                                .ceil()
                                                    ? 'Your On-App Balance: ${wallet.formattedBalance} · Trust Points: ${wallet.trustPoints} pts (need ${data.effectiveDeposit.ceil()} pts for deposit)'
                                                    : 'Your On-App Balance: ${wallet.formattedBalance} · Trust Points: ${wallet.trustPoints} pts',
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(
                                                      color: colors
                                                          .onSurfaceVariant,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                            ),
                                          ],
                                          if (_wallet != null &&
                                              data.effectiveDeposit > 0 &&
                                              data.trustPointsUsed == 0 &&
                                              _wallet!.trustPoints >=
                                                  data.effectiveDeposit
                                                      .ceil()) ...[
                                            const SizedBox(
                                              height: HulamSpace.md,
                                            ),
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                minWidth: double.infinity,
                                                minHeight: 48,
                                              ),
                                              child: OutlinedButton.icon(
                                                onPressed: _busy
                                                    ? null
                                                    : () =>
                                                          _settleWithWalletOrPoints(
                                                            useTrustPoints:
                                                                true,
                                                          ),
                                                icon: const Icon(
                                                  Icons.stars_rounded,
                                                ),
                                                label: Text(
                                                  'Use ${data.effectiveDeposit.ceil()} Trust Points for deposit (non-refundable)',
                                                ),
                                              ),
                                            ),
                                          ],
                                          if (_wallet != null &&
                                              (data.totalPayable ?? 0) > 0 &&
                                              _wallet!.balancePhp >=
                                                  (data.totalPayable ?? 0)) ...[
                                            const SizedBox(
                                              height: HulamSpace.sm,
                                            ),
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                minWidth: double.infinity,
                                                minHeight: 48,
                                              ),
                                              child: FilledButton.tonalIcon(
                                                onPressed: _busy
                                                    ? null
                                                    : () =>
                                                          _settleWithWalletOrPoints(
                                                            useWalletBalance:
                                                                true,
                                                          ),
                                                icon: const Icon(
                                                  Icons
                                                      .account_balance_wallet_outlined,
                                                ),
                                                label: Text(
                                                  'Pay ${data.formattedTotalPayable ?? ''} via On-App Balance',
                                                ),
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: HulamSpace.md),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: double.infinity,
                                              minHeight: 48,
                                            ),
                                            child: FilledButton.icon(
                                              onPressed: _busy
                                                  ? null
                                                  : _payWithPaymongo,
                                              icon: const Icon(
                                                Icons.payment_outlined,
                                              ),
                                              label: Text(
                                                _activeAction == 'pay'
                                                    ? 'Opening PayMongo GCash…'
                                                    : 'Pay ${data.formattedTotalPayable ?? ''} via GCash (PayMongo)',
                                              ),
                                            ),
                                          ),
                                        ],
                                        if (data.transactionStatus ==
                                                'released' &&
                                            data.earlyReturnRequestedAt !=
                                                null) ...[
                                          const SizedBox(height: HulamSpace.md),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(
                                              HulamSpace.md,
                                            ),
                                            decoration: BoxDecoration(
                                              color: status
                                                  .background[HulamTone.info],
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    HulamRadius.md,
                                                  ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Icon(
                                                      Icons
                                                          .assignment_return_outlined,
                                                      size: 18,
                                                      color:
                                                          status
                                                              .foreground[HulamTone
                                                              .info],
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      'Early return requested',
                                                      style: theme
                                                          .textTheme
                                                          .labelLarge
                                                          ?.copyWith(
                                                            color:
                                                                status
                                                                    .foreground[HulamTone
                                                                    .info],
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  _formatTimestamp(
                                                    context,
                                                    data.earlyReturnRequestedAt!,
                                                  ),
                                                  style: theme
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color: colors
                                                            .onSurfaceVariant,
                                                      ),
                                                ),
                                                if (data.earlyReturnNote
                                                    case final String note
                                                    when note.isNotEmpty) ...[
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    note,
                                                    style: theme
                                                        .textTheme
                                                        .bodySmall,
                                                  ),
                                                ],
                                                if (data.borrowerReturnPhotoPath
                                                    case final String photoPath
                                                    when photoPath
                                                        .isNotEmpty) ...[
                                                  const SizedBox(
                                                    height: HulamSpace.sm,
                                                  ),
                                                  ReturnProofPhotoCard(
                                                    client: widget.client,
                                                    objectPath: photoPath,
                                                    label:
                                                        'Borrower return proof',
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ],
                                        if (data.isReturned &&
                                            ((data
                                                        .borrowerReturnPhotoPath
                                                        ?.isNotEmpty ??
                                                    false) ||
                                                (data
                                                        .lenderReturnPhotoPath
                                                        ?.isNotEmpty ??
                                                    false))) ...[
                                          const SizedBox(height: HulamSpace.md),
                                          if (data.borrowerReturnPhotoPath
                                              case final String bPhoto
                                              when bPhoto.isNotEmpty) ...[
                                            ReturnProofPhotoCard(
                                              client: widget.client,
                                              objectPath: bPhoto,
                                              label: 'Borrower return proof',
                                            ),
                                            const SizedBox(
                                              height: HulamSpace.xs,
                                            ),
                                          ],
                                          if (data.lenderReturnPhotoPath
                                              case final String lPhoto
                                              when lPhoto.isNotEmpty)
                                            ReturnProofPhotoCard(
                                              client: widget.client,
                                              objectPath: lPhoto,
                                              label: 'Lender return proof',
                                            ),
                                        ],
                                        if (data.transactionStatus ==
                                                'released' &&
                                            !data.isOwner) ...[
                                          const SizedBox(height: HulamSpace.md),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: double.infinity,
                                              minHeight: 48,
                                            ),
                                            child: FilledButton.tonalIcon(
                                              onPressed: _busy
                                                  ? null
                                                  : _showEarlyReturnSheet,
                                              icon: const Icon(
                                                Icons
                                                    .assignment_return_outlined,
                                              ),
                                              label: Text(
                                                data.earlyReturnRequestedAt !=
                                                        null
                                                    ? 'Update early return request'
                                                    : 'Request early return',
                                              ),
                                            ),
                                          ),
                                        ],
                                        if (primaryAction case (
                                          final label,
                                          final action,
                                        )) ...[
                                          const SizedBox(height: HulamSpace.lg),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: double.infinity,
                                              minHeight: 52,
                                            ),
                                            child: FilledButton(
                                              onPressed: _busy
                                                  ? null
                                                  : () => action == 'return'
                                                        ? _showConfirmReturnSheet()
                                                        : _advance(action),
                                              child: Text(
                                                _activeAction == 'advance'
                                                    ? 'Saving…'
                                                    : label,
                                              ),
                                            ),
                                          ),
                                        ] else if (!data.isHistory) ...[
                                          const SizedBox(height: HulamSpace.lg),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: double.infinity,
                                              minHeight: 48,
                                            ),
                                            child: OutlinedButton.icon(
                                              onPressed: _busy
                                                  ? null
                                                  : _refresh,
                                              icon: const Icon(
                                                Icons.refresh_rounded,
                                                size: 18,
                                              ),
                                              label: Text(
                                                _activeAction == 'refresh'
                                                    ? 'Refreshing…'
                                                    : 'Refresh handover status',
                                              ),
                                            ),
                                          ),
                                        ],
                                        if (data.canDecline) ...[
                                          const SizedBox(height: HulamSpace.sm),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: double.infinity,
                                              minHeight: 48,
                                            ),
                                            child: OutlinedButton(
                                              onPressed: _busy
                                                  ? null
                                                  : _decline,
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor:
                                                    status.foreground[HulamTone
                                                        .danger],
                                              ),
                                              child: const Text(
                                                'Decline request',
                                              ),
                                            ),
                                          ),
                                        ],
                                        if (data.canCancel) ...[
                                          const SizedBox(height: HulamSpace.sm),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: double.infinity,
                                              minHeight: 48,
                                            ),
                                            child: OutlinedButton(
                                              onPressed: _busy ? null : _cancel,
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor:
                                                    status.foreground[HulamTone
                                                        .danger],
                                              ),
                                              child: const Text(
                                                'Cancel request',
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  // Fused Lock Bridge for Step 2 (Deposit → Locked Release)
                                  if (data.isAwaitingDeposit)
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: HulamSpace.lg,
                                        vertical: HulamSpace.md,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surfaceContainerLow,
                                        border: Border(
                                          top: BorderSide(
                                            color: colors.outlineVariant,
                                          ),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.lock_outline_rounded,
                                            size: 18,
                                            color: colors.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: HulamSpace.sm),
                                          Expanded(
                                            child: Text(
                                              '3. Release item is locked until the borrower settles the deposit via PayMongo GCash.',
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        colors.onSurfaceVariant,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),

                            // Borrower rating card after item is returned
                            if (data.isReturned &&
                                (_submittedRating != null || data.isOwner)) ...[
                              const SizedBox(height: HulamSpace.md),
                              BorrowerRatingCard(
                                isOwner: data.isOwner,
                                submittedRating: _submittedRating,
                                submittedComment: _submittedComment,
                                selectedStars: _selectedStars,
                                commentController: _ratingCommentController,
                                submitting: _submittingRating,
                                errorMessage: _ratingError,
                                onSelectStars: (stars) =>
                                    setState(() => _selectedStars = stars),
                                onSubmit: _submitBorrowerRating,
                              ),
                            ],

                            // Upcoming steps below the active card
                            if (!data.isClosed) ...[
                              if (data.currentStep < 2) ...[
                                const SizedBox(height: HulamSpace.md),
                                _UpcomingStepTile(
                                  stepNumber: 2,
                                  title: data.offerType == 'Rental'
                                      ? '2. Pay deposit & rental via PayMongo GCash'
                                      : '2. Pay refundable deposit via PayMongo GCash',
                                  subtitle: 'Unlocks after owner approval so pickup can be scheduled.',
                                ),
                              ],
                              if (data.currentStep < 3) ...[
                                const SizedBox(height: HulamSpace.sm),
                                const _UpcomingStepTile(
                                  stepNumber: 3,
                                  title: '3. Release & pick up item',
                                  subtitle: 'Owner hands over the equipment and records release time.',
                                ),
                              ],
                              if (data.currentStep < 4) ...[
                                const SizedBox(height: HulamSpace.sm),
                                const _UpcomingStepTile(
                                  stepNumber: 4,
                                  title: '4. Mark returned',
                                  subtitle: 'Due 11:59 PM on the last booked day. Early return frees remaining dates.',
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderMetaCard extends StatelessWidget {
  const _HeaderMetaCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: HulamSpace.md,
      vertical: HulamSpace.sm,
    ),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(HulamRadius.md),
      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: const Color(0xffc2dacd)),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

class _CompletedStepsCard extends StatelessWidget {
  const _CompletedStepsCard({required this.steps});

  final List<(String title, String subtitle)> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        children: [
          for (final (index, (title, subtitle)) in steps.indexed) ...[
            if (index > 0)
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.65),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HulamSpace.md + 2,
                vertical: HulamSpace.sm + 2,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stackSubtitle =
                      MediaQuery.textScalerOf(context).scale(1) >= 1.35 ||
                      constraints.maxWidth < 320;
                  final checkBadge = Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: status.background[HulamTone.success],
                      borderRadius: BorderRadius.circular(HulamRadius.sm),
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: status.foreground[HulamTone.success],
                    ),
                  );
                  final titleText = Text(
                    title,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  );
                  final subtitleText = Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  );
                  if (stackSubtitle) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        checkBadge,
                        const SizedBox(width: HulamSpace.sm + 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              titleText,
                              const SizedBox(height: 2),
                              subtitleText,
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      checkBadge,
                      const SizedBox(width: HulamSpace.sm + 2),
                      Expanded(child: titleText),
                      const SizedBox(width: HulamSpace.sm),
                      subtitleText,
                    ],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UpcomingStepTile extends StatelessWidget {
  const _UpcomingStepTile({
    required this.stepNumber,
    required this.title,
    required this.subtitle,
  });

  final int stepNumber;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(HulamSpace.md + 2),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(HulamRadius.sm),
            ),
            child: Text(
              '$stepNumber',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: HulamSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
