/// Shared formatting and Supabase projection helpers used across resident
/// borrowing, handover pass, request history, and admin views.
library;

/// Formats a Philippine Peso amount without trailing `.00` for whole numbers.
String formatPeso(num amount) =>
    '₱${amount.toStringAsFixed(amount % 1 == 0 ? 0 : 2)}';

/// Canonical PostgREST select projection for booking + transaction + listing
/// handover rows so Activity Queue and Handover Pass never drift out of sync.
const String kHandoverRequestSelect =
    'request_id, listing_id, request_type, request_status, '
    'requested_start_date, requested_end_date, '
    'equipment_transactions(transaction_status, released_at, return_due_at, '
    'returned_at, deposit_confirmed_at, agreed_rental_fee, deposit_amount, '
    'service_fee, payment_status, payment_method, paymongo_checkout_url, '
    'early_return_requested_at, early_return_note, '
    'borrower_return_photo_path, lender_return_photo_path, '
    'discount_percent, original_deposit_amount, original_rental_fee, '
    'trust_points_used, deposit_is_refundable), '
    'equipment_listings(item_name, pickup_location, pickup_lat, pickup_lng)';
