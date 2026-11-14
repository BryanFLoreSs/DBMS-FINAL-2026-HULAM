# HULAM workflow wireframes

## Resident navigation

```text
Sign in → Explore ───────→ Equipment details → Request dates
             │                                   │
             ├─ My requests ←────────────────────┘
             │    └─ Request status → Pickup and return timeline
             └─ Owner
                  ├─ My listings → Add or edit → Photos / Block dates
                  └─ Incoming requests → Review → Release / Return
```

| Screen | Wireframe blocks | States to review |
| --- | --- | --- |
| Sign in (#29) | HULAM, email, password, sign-in button | Submitting, invalid credentials, session expired, connection failure |
| Explore and details (#31) | Search, offer and category filters, availability dates, result cards, details with owner and dates | Loading, no results, unavailable dates, retry |
| Request dates (#31) | Item, borrow or rent, date range, cost if applicable, submit | Invalid date range, availability changed, pending confirmation |
| My requests (#31, #33) | Requests list, decision, date range, due date, activity timeline | Empty, pending, declined, awaiting pickup, released, returned, overdue if approved |
| My listings (#30) | Listings list, add/edit form, offer and rate, photo controls, blocked dates | Saving, missing required fields, failed upload, reservation conflict |
| Incoming requests (#32) | Requester, item, requested dates, approve and decline | No requests, decision saved, shared day or owner-block conflict |
| Handover (#33, #43) | Item and borrower, due date, deposit state, release and return controls | Deposit pending → release disabled. Deposit confirmed → release available. Released → return available. The group still needs to approve when the gate applies and how deposits are confirmed and refunded. |

### Owner handover · Issue #43

From **Owner → Incoming requests → Release / Return**, open an approved request that requires a deposit. Both sketches show the same sample booking before pickup.

```text
┌─────────────────────────────┐   ┌─────────────────────────────┐
│ Handover                    │   │ Handover                    │
│ Cordless drill              │   │ Cordless drill              │
│ Borrower: Ana Reyes         │   │ Borrower: Ana Reyes         │
│ Booking: Nov 18–19          │   │ Booking: Nov 18–19          │
│                             │   │                             │
│ Deposit pending             │   │ Deposit confirmed           │
│ Waiting for confirmation.   │   │ Ready for pickup.           │
│                             │   │                             │
│ [ Release ]  Disabled       │   │ [ Release ]  Enabled        │
└─────────────────────────────┘   └─────────────────────────────┘
```

The team still needs to decide which bookings require a deposit, the deposit amount and payment method, who confirms receipt, and the refund rules.

## Administrator navigation

```text
Admin sign in → Dashboard
                 ├─ Accounts → Account details → Set status
                 ├─ Listings → Listing details → Record review
                 └─ Transactions → Transaction details → Read timeline
```

| Screen | Wireframe blocks | States to review |
| --- | --- | --- |
| Admin entry (#34) | Email, password, sign in | Invalid credentials, access denied, session expired |
| Accounts (#34) | Search, name, role, status, account detail, status action | Loading, no matches, save failure |
| Listing reviews (#34) | Listing, owner, photos, review history, review form | Empty queue, review saved, save failure |
| Transactions (#34) | Filters, item, participants, state, due date, activity | Empty results, released, returned, overdue if approved |

Use the six existing resident references for screen layout and the [completion checklist](project-completion-checklist.md) for open decisions on publication, date boundaries, and overdue returns. Group review and linking these wireframes on GitHub remain pending.
