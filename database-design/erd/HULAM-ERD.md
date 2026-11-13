# HULAM — Entity Relationship Diagram (ERD)

**Project:** HULAM: Web and Mobile Tool and Equipment Rental and Borrowing System  
**Location:** Barangay 10, Malaybalay City, Bukidnon  
**Database:** PostgreSQL  
**Diagram tool:** [dbdiagram.io](https://dbdiagram.io)

## 1. Overview

This document describes the Entity Relationship Diagram (ERD) for HULAM, a system in which residents use an Android application to list, rent, or borrow tools and equipment, while authorized administrators use a web dashboard to manage accounts, review listings, and monitor transactions.

The database design models user accounts, equipment listings and categories, listing photos, owner-blocked dates, rental/borrowing requests, approved transactions, administrator listing reviews, and a shared equipment calendar.

## 2. ERD diagram and online reference

**Interactive dbdiagram link:** [View the HULAM ERD](PASTE_YOUR_DBDIAGRAM_SHARE_LINK_HERE)  
*Replace the placeholder above with the actual shareable dbdiagram.io project URL.*

**Diagram image:** Add the exported image at `hulam-erd.png` in the same folder as this README to display it below.

![HULAM Entity Relationship Diagram](hulam-erd.png)

## 3. Database entities

| Table | Purpose |
| --- | --- |
| `user_accounts` | Resident and administrator accounts |
| `equipment_categories` | Categories for equipment listings |
| `equipment_listings` | Individual items offered for borrowing, rental, or both |
| `listing_photos` | References to photos of listed items |
| `equipment_availability` | Periods blocked by item owners |
| `equipment_requests` | Requests to borrow or rent listed equipment |
| `equipment_transactions` | Release and return records for approved requests |
| `listing_reviews` | Administrator reviews of listings, not customer ratings |
| `equipment_calendar` | Occupied date ranges from approved requests or owner-blocked periods |

## 4. Relationships and business rules

- Each listing belongs to a user account (owner), and may optionally have an equipment category.
- A listing can have multiple photos, owner-blocked periods, requests, and administrator review records.
- Each equipment request identifies the listing and the resident requesting it. An approved request may be associated with at most one transaction.
- The equipment calendar records either an approved request reservation or an owner-blocked period for a listing.
- PostgreSQL exclusion constraints prevent overlapping reservations for the same listing and prevent reservations from overlapping owner-blocked periods; owner-blocked periods may overlap one another.
- The calendar uses PostgreSQL `daterange` and requires `btree_gist`. The current design does not declare a primary key on `equipment_calendar`.
- The current SQL does not automatically make listing visibility depend on administrator review outcomes, and does not yet enforce all release/due-date rules. These limitations are preserved in the source notes below.

## 5. DBML source code

The following is the **complete DBML source provided for this ERD**, including table definitions, field constraints, notes, indexes, and relationships. Copy it into [dbdiagram.io](https://dbdiagram.io) to view or edit the diagram.

```dbml
Project HULAM {
  database_type: 'PostgreSQL'
  Note: '''
    HULAM: Web and Mobile Tool and Equipment Rental and Borrowing System
    Barangay 10, Malaybalay City, Bukidnon.

    Residents use the Android application.
    Authorized administrators use the web dashboard.

    
  '''
}

// =====================================================
// 1. USER ACCOUNTS
// =====================================================

Table user_accounts {
  user_id bigint [pk, increment, not null, note: 'SQL: GENERATED ALWAYS AS IDENTITY']
  full_name text [not null, note: 'Must not be blank after trimming']
  email text [not null, note: 'Must be trimmed and nonempty; unique regardless of letter case']
  password_hash text [not null, note: 'Stores the password hash; must not be blank']
  account_role text [not null, default: 'resident', note: 'Allowed: resident, administrator']
  account_status text [not null, default: 'active', note: 'Allowed: active, inactive']
  registered_at timestamptz [not null, default: `CURRENT_TIMESTAMP`]

  indexes {
    (`lower(email)`) [unique, name: 'user_accounts_email_unique']
  }

  Note: '''
    A resident may own equipment and request equipment from others.
    Administrator accounts manage accounts, review listings,
    and monitor transactions.
  '''
}

// =====================================================
// 2. EQUIPMENT CATEGORIES
// =====================================================

Table equipment_categories {
  category_id bigint [pk, increment, not null, note: 'SQL: GENERATED ALWAYS AS IDENTITY']
  category_name text [not null, note: 'Must not be blank after trimming']
  description text
  category_status text [not null, default: 'active', note: 'Allowed: active, inactive']

  indexes {
    (`lower(btrim(category_name))`) [unique, name: 'equipment_categories_name_unique']
  }
}

// =====================================================
// 3. EQUIPMENT LISTINGS
// =====================================================

Table equipment_listings {
  listing_id bigint [pk, increment, not null, note: 'SQL: GENERATED ALWAYS AS IDENTITY']
  owner_id bigint [not null, note: 'FK: resident who owns the item']
  category_id bigint [note: 'Nullable FK: category assignment is optional']
  item_name text [not null, note: 'Must not be blank after trimming']
  description text [not null, note: 'Must not be blank after trimming']
  offer_type text [not null, note: 'Allowed: borrow, rent, both']
  rental_rate numeric(12,2) [note: 'NULL for borrowing-only listings; positive and not NaN for rent or both']
  rate_unit text [note: 'NULL for borrowing-only listings; nonblank for rent or both']
  listing_status text [not null, default: 'active', note: 'Allowed: active, inactive']
  posted_at timestamptz [not null, default: `CURRENT_TIMESTAMP`]

  indexes {
    owner_id [name: 'equipment_listings_owner_idx']
    category_id [name: 'equipment_listings_category_idx']
  }

  Note: '''
    Each listing represents one physical item.

    Rental terms:
    - borrow: rental_rate and rate_unit must both be NULL.
    - rent or both: rental_rate must be positive and not NaN,
      and rate_unit must be nonblank.

    Listing review history is stored in listing_reviews.
    The current SQL does not automatically make listing visibility
    depend on the review outcome.
  '''
}

// =====================================================
// 4. LISTING PHOTOS
// =====================================================

Table listing_photos {
  photo_id bigint [pk, increment, not null, note: 'SQL: GENERATED ALWAYS AS IDENTITY']
  listing_id bigint [not null]
  image_location text [not null, note: 'Nonblank file path or storage reference']
  display_order integer [not null, note: 'Must be zero or greater']

  indexes {
    (listing_id, display_order) [unique, note: 'SQL constraint is DEFERRABLE INITIALLY IMMEDIATE']
  }

  Note: 'Stores photo references rather than image binary data.'
}

// =====================================================
// 5. EQUIPMENT AVAILABILITY
// =====================================================

Table equipment_availability {
  availability_id bigint [pk, increment, not null, note: 'SQL: GENERATED ALWAYS AS IDENTITY']
  listing_id bigint [not null]
  blocked_start_date date [not null]
  blocked_end_date date [not null]

  indexes {
    listing_id [name: 'equipment_availability_listing_idx']
  }

  Note: '''
    Records owner-blocked periods, not available periods.

    Both dates must be finite.
    blocked_start_date must be on or before blocked_end_date.
    Both endpoints count as occupied dates.

    A trigger maintains the corresponding equipment_calendar entry.
  '''
}

// =====================================================
// 6. EQUIPMENT REQUESTS
// =====================================================

Table equipment_requests {
  request_id bigint [pk, increment, not null, note: 'SQL: GENERATED ALWAYS AS IDENTITY']
  listing_id bigint [not null]
  requester_id bigint [not null]
  request_type text [not null, note: 'Allowed: borrow, rent']
  requested_start_date date [not null]
  requested_end_date date [not null]
  submitted_at timestamptz [not null, default: `CURRENT_TIMESTAMP`]
  request_status text [not null, default: 'pending', note: 'Allowed: pending, approved, declined']
  decided_at timestamptz [note: 'NULL while pending; required for approved or declined requests']

  indexes {
    listing_id [name: 'equipment_requests_listing_idx']
    requester_id [name: 'equipment_requests_requester_idx']
    (request_id, request_status, request_type) [unique, note: 'Referenced by the transaction composite foreign key']
  }

  Note: '''
    Both requested dates must be finite.
    requested_start_date must be on or before requested_end_date.

    For pending requests, decided_at must be NULL.
    For approved or declined requests, decided_at must be present
    and must not precede submitted_at.

    For pending and approved requests, the trigger checks:
    - The listing is active.
    - The requester is not the owner.
    - The request type matches the listing offer type.

    Approved requests create equipment_calendar reservations.
    Pending and declined requests do not reserve dates.
  '''
}

// =====================================================
// 7. EQUIPMENT TRANSACTIONS
// =====================================================

Table equipment_transactions {
  transaction_id bigint [pk, increment, not null, note: 'SQL: GENERATED ALWAYS AS IDENTITY']
  request_id bigint [not null, unique, note: 'At most one transaction per request']
  request_status text [not null, note: 'SQL generated stored column: always approved; part of composite FK']
  request_type text [not null, note: 'Part of composite FK; must match the approved request']
  released_at timestamptz
  return_due_at timestamptz [not null]
  returned_at timestamptz
  transaction_status text [not null, default: 'awaiting_release', note: 'Allowed through CHECK: awaiting_release, released, returned']
  agreed_rental_fee numeric(12,2) [note: 'NULL for borrow; positive and not NaN for rent']

  Note: '''
    Composite FK references:
    equipment_requests(request_id, request_status, request_type).

    This requires an approved request with the same request type.
    request_id is unique, allowing at most one transaction per request.

    Transaction states:
    - awaiting_release: released_at and returned_at are NULL.
    - released: released_at is present and returned_at is NULL.
    - returned: both timestamps are present and
      returned_at is not earlier than released_at.

    The current SQL does not yet enforce:
    - return_due_at being later than released_at.
    - Preventing another release while an item remains unreturned.
  '''
}

// =====================================================
// 8. LISTING REVIEWS
// =====================================================

Table listing_reviews {
  review_id bigint [pk, increment, not null, note: 'SQL: GENERATED ALWAYS AS IDENTITY']
  listing_id bigint [not null]
  administrator_id bigint [not null]
  review_outcome text [not null, note: 'Allowed: approved, rejected']
  notes text
  reviewed_at timestamptz [not null, default: `CURRENT_TIMESTAMP`]

  indexes {
    listing_id [name: 'listing_reviews_listing_idx']
    administrator_id [name: 'listing_reviews_administrator_idx']
  }

  Note: '''
    Stores administrator listing reviews, not customer ratings.
    A listing may have multiple review records.

    A trigger checks that administrator_id belongs to an account
    with the administrator role when the reviewer is assigned.
  '''
}

// =====================================================
// 9. EQUIPMENT CALENDAR
// =====================================================

Table equipment_calendar {
  listing_id bigint [not null]
  occupied_dates daterange [not null, note: 'Inclusive source dates are converted to a PostgreSQL date range']
  request_id bigint [unique, note: 'Nullable FK: source approved request']
  availability_id bigint [unique, note: 'Nullable FK: source owner-blocked period']
  is_reservation boolean [not null, note: 'SQL generated stored column: request_id IS NOT NULL']

  Note: '''
    No primary key is declared in the current SQL schema.

    Exactly one source must be present:
    - request_id for an approved reservation, OR
    - availability_id for an owner-blocked period.

    Unique source identifiers allow at most one calendar entry
    per request or availability record.

    PostgreSQL exclusion constraints enforce:
    - Approved reservations for the same listing cannot overlap.
    - Reservations cannot overlap owner-blocked periods.
    - Owner-blocked periods may overlap each other.

    Maintained by request and availability synchronization triggers.
    Requires the PostgreSQL btree_gist extension.
  '''
}

// =====================================================
// FOREIGN KEYS / RELATIONSHIPS
// =====================================================

// Listing owner and optional category
Ref listing_owner: equipment_listings.owner_id > user_accounts.user_id
Ref listing_category: equipment_listings.category_id > equipment_categories.category_id

// Listing photos and owner-blocked dates
Ref listing_photo: listing_photos.listing_id > equipment_listings.listing_id [delete: cascade]
Ref listing_availability: equipment_availability.listing_id > equipment_listings.listing_id [delete: cascade]

// Requests
Ref request_listing: equipment_requests.listing_id > equipment_listings.listing_id
Ref request_resident: equipment_requests.requester_id > user_accounts.user_id

// Actual composite FK from the SQL schema.
// Unique transaction request_id limits each request to one transaction.
Ref approved_request_transaction: equipment_requests.(request_id, request_status, request_type) - equipment_transactions.(request_id, request_status, request_type)

// Administrator reviews
Ref review_listing: listing_reviews.listing_id > equipment_listings.listing_id
Ref review_administrator: listing_reviews.administrator_id > user_accounts.user_id

// Shared equipment calendar
Ref calendar_listing: equipment_calendar.listing_id > equipment_listings.listing_id [delete: cascade]
Ref calendar_request: equipment_requests.request_id - equipment_calendar.request_id [delete: cascade]
Ref calendar_availability: equipment_availability.availability_id - equipment_calendar.availability_id [delete: cascade]
```

## 6. Documentation and maintenance

When the database structure changes, update this DBML source, re-export `hulam-erd.png`, and update the shared diagram. The DBML describes the logical schema and documents PostgreSQL-specific constraints and triggers in notes; it is not a replacement for the full executable PostgreSQL SQL schema.
