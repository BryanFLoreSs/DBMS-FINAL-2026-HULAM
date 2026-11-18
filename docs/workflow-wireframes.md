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

### Resident screen sketches · Issue #44

In this sample, Ana Reyes requests a cordless drill from Marco Santos for November 18–19. The same booking follows both residents through the flow.

```text
SIGN IN (#29)                  EXPLORE (#31)
HULAM                          [ Search: cordless drill ]
[ Email                  ]     [ Borrow ] [ Rent ] [ Dates ]
[ Password               ]     1 result
[ Sign in ]                    Cordless drill · Marco Santos
Error: Check your credentials.  [ View listing ]
On success → Explore            Explore | My requests | Owner

LISTING DETAILS (#31)          REQUEST DATES (#31)
Cordless drill · Marco Santos   Cordless drill
Available: Nov 18–19           [ Nov 18 ] → [ Nov 19 ]
[ Request dates ]              [ Submit request ]
                                On success → My requests

MY REQUESTS (#31, #33)
Cordless drill · Nov 18–19
Pending → Approved · Awaiting pickup
[ View pickup and return timeline ]
```

```text
MY LISTINGS (#30)              ADD / EDIT LISTING (#30)
Cordless drill · Active        [ Name: Cordless drill ]
[ Add listing ] [ Edit ]       [ Description ] [ Offer ] [ Rate ]
                                [ Save ] [ Photos ] [ Block dates ]

MANAGE PHOTOS (#30)             BLOCK DATES (#30)
Cordless drill                 [ Start ] → [ End ]
[ Photo preview ]              [ Save unavailable dates ]
[ Add photo ] [ Remove photo ]  Conflict: Dates overlap a reservation.

INCOMING REQUESTS (#32)         REVIEW REQUEST (#32)
Ana Reyes · Cordless drill      Ana Reyes · Cordless drill
Nov 18–19 · Pending             Nov 18–19
[ Review ]                      [ Decline ] [ Approve ]
                                Approved → Release / Return
                                Conflict → Dates already reserved.

TRANSACTION DETAILS (#33)
Cordless drill · Ana Reyes · Nov 18–19
Deposit confirmed → [ Release ]
Released · Due Nov 19 → [ Record return ]
Returned → Show recorded return time
```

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

### Administrator screen sketches · Issue #44

```text
ADMIN SIGN IN (#34)             DASHBOARD (#34)
[ Email                   ]    [ Accounts ] [ Listings ] [ Transactions ]
[ Password                ]
[ Sign in ]

ACCOUNTS (#34)                  LISTING REVIEWS (#34)
[ Search: Ana Reyes ]          Cordless drill · Marco Santos
Ana Reyes · Active             [ Photo ] [ Review history ]
[ Account details ]            [ Review notes ] [ Record review ]
[ Set account status ]

TRANSACTION MONITORING (#34)
[ Filter by state ]
Cordless drill · Marco Santos → Ana Reyes
Nov 18–19 · Due Nov 19 · Returned
[ View activity timeline ]
```

## Decisions for team review · Issue #46

The [Day 2 plan](../day-02/DBMS_Day02_Requirements_and_Planning.md#information-requiring-group-confirmation) leaves the following rules open. The cordless drill scenario uses sample data to illustrate the screens.

| Open decision | Screens affected | Questions for the team |
| --- | --- | --- |
| Listing visibility | Explore, My listings, Listing reviews | Which listings can residents find in Explore? Does a new listing or a material edit need administrator review before it appears in search? |
| Booking dates | Listing details, Request dates, Block dates, Review request | Do both the start and end dates count as reserved? Are same-day requests allowed? What happens if an owner tries to block dates that already have a reservation? |
| Overdue returns | My requests, Transaction details, Transaction monitoring | What time and time zone define the return deadline? When should an overdue status appear, and what happens if the next pickup is due while the equipment is still out? |

During review, follow the [resident navigation](#resident-navigation) and [administrator navigation](#administrator-navigation), then walk through the sample booking from search to return. Record the team's decisions against the Day 2 plan and confirm whether they require changes to the sketches. See the [completion checklist](project-completion-checklist.md) for related decisions. Team review and the final link on GitHub are pending.

## Confirmed implementation decisions — November 18, 2026

Bryan approved admin review before publication, inclusive booking dates, same-day requests, and prevention of self-bookings. Approval creates the transaction. The owner confirms deposit receipt before pickup. The return deadline is 11:59 PM Asia/Manila on the final booked day. Released equipment is overdue after that deadline. Early return frees dates after the return day.

The administrator dashboard uses React with Vite and Vercel hosting. Equipment photos use private Supabase Storage with owner write access and reviewed-listing read access.

Rental pricing is a daily peso rate multiplied by the inclusive number of booked days, as approved by Bryan. Approval stores the agreed fee so subsequent listing rate changes do not alter the transaction.
