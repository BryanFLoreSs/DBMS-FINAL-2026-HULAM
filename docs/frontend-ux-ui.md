# HULAM Frontend UX/UI

HULAM helps residents of Barangay 10, Malaybalay City find equipment, request dates, and track pickup and return. The Flutter preview uses the Stitch design as its visual reference and connects the borrower and owner screens around the same sample request.

| Screen | What the resident can do |
| --- | --- |
| Explore | Search the sample catalog and filter by borrowing or rental. |
| Equipment details | Check the photo, owner, offer, and dates. |
| Request dates | Choose a date range, review the rental estimate where applicable, and submit the request. |
| Borrower status | See the owner's decision and follow pickup and return. |
| Owner request review | Approve or decline the request. A conflict with an owner-blocked date prevents approval. |
| Owner handoff and return | Record release and return times. The borrower can see those records in My requests. |

## Visual design

The preview uses forest green for primary actions, pale sage for the background and navigation, and warm amber for status messages that need attention. Cards have 24 px corners. Buttons and inputs have 16 px corners. Tool photos are cropped from the supplied Stitch reference.

The app applies a subtle backdrop blur to the top bar, bottom navigation, and fixed request actions. Cards, date fields, prices, and booking records use opaque surfaces so that text stays readable. The bars use opaque sage when the device requests high contrast or reduced animation.

## Preview the flow

From the `mobile` directory, run `flutter pub get` and `flutter run`. Open the cordless drill, select dates, and submit a request. Open **Owner** to approve it, mark it released, and mark it returned. Open **My requests** after each action to check the matching borrower status.

The preview uses one booking in memory and resets when the app restarts. The Owner tab represents the other side of the demo booking. Authentication, listing management, persistence, and overlap checks across real users belong to the backend integration. Residents arrange pickup, return, and payment directly.
