# HULAM Frontend UX/UI

HULAM helps residents of Barangay 10, Malaybalay City find equipment, request dates, and track pickup and return. The Flutter preview connects the borrower and owner screens around the same sample request. The current mobile design uses the equipment photos from the original Stitch reference.

| Screen | What the resident can do |
| --- | --- |
| Explore | Search the sample catalog and filter by borrowing or rental. |
| Equipment details | Check the photo, owner, offer, and dates. |
| Request dates | Choose a date range, review the rental estimate where applicable, and submit the request. |
| Borrower status | See the owner's decision and follow pickup and return. |
| Owner request review | Approve or decline the request. A conflict with an owner-blocked date prevents approval. |
| Owner handoff and return | Record release and return times. The borrower can see those records in My requests. |

## Current resident app design

The resident preview opens with a collage of equipment photos and one action to enter the sample account. Explore shows the service area above the search field. Borrow and Rent filters sit beside All, with a live result count above the catalog. Cards show an equipment photo, offer or daily rate, name, and owner. The catalog uses one column on phones and two columns from 620 logical pixels. Borrowers can return directly to Explore from an empty requests screen. Booking activity shows pickup and return timestamps beside their corresponding events.

- Use [`resident_theme.dart`](../mobile/lib/resident_theme.dart) for the palette and component themes. The canvas is light gray-green, cards and fields are white, and forest green marks primary actions. Pale green highlights selected navigation and filters. Sage marks offers and other status labels, with amber reserved for statuses that need attention.
- Use the shared 20 px card radius and 16 px button and field radius. Use the themed title sizes and keep layouts readable on narrow phones.
- Use [`ResidentAppBar`](../mobile/lib/resident_app_bar.dart) for resident headers and `ResidentBarSurface` for navigation or fixed booking actions. Both use opaque surfaces. Let the scaffold reserve space for fixed bars.
- Keep booking statuses visible as text. Keep the three navigation labels Explore, My requests, and Owner.
- When changing a resident screen, verify it at phone width and run the resident booking and owner-overlap widget tests. Update this guide if the shared design changes.

## Preview the flow

From the `mobile` directory, run `flutter pub get` and `flutter run`. Open the cordless drill, select dates, and submit a request. Open **Owner** to approve it, mark it released, and mark it returned. Open **My requests** after each action to check the matching borrower status.

The preview uses one booking in memory and resets when the app restarts. The Owner tab represents the other side of the demo booking. Authentication, listing management, persistence, and overlap checks across real users belong to the backend integration. Residents arrange pickup, return, and payment directly.
