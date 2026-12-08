# HULAM Frontend UX/UI

HULAM helps residents of Barangay 10, Malaybalay City find equipment, request dates, and track pickup and return. The Flutter preview connects the borrower and owner screens around the same sample request. The current mobile design uses the equipment photos from the original Stitch reference.

| Screen | What the resident can do |
| --- | --- |
| Resident entry | Open the sample account from the welcome screen. |
| Explore | Search names and descriptions. Filter by category, offer type, and available dates. |
| Equipment details | Check the photo, owner, offer, and dates. |
| Request dates | Choose a date range (owner-blocked and reserved days are greyed out, and a range cannot cross them), review the rental estimate where applicable, and submit the request. |
| Borrower status | See the owner's decision and follow pickup and return. |
| My listings | Create or edit a sample listing, choose a bundled photo, and manage blocked dates. |
| Owner request review | Approve or decline the request. Owner-blocked dates and overlapping active reservations prevent approval. |
| Owner handoff and return | Confirm the deposit, then record release and return times. The borrower can see those records in My requests. |

## Current resident app design

The resident preview opens with a collage of equipment photos and one action to enter the sample account. Explore opens with a soft sage-gradient atmospheric hero and an overlapping floating pill search bar above a mint-sage availability banner and a wrapping `HulamFilterBar` (`Free`, `Rent`, date presets, and category menu). On phones each preview card is a compact row with a square photo, name, owner, and offer, while the live catalog uses an elevated rounded grid with floating offer pills; from 620 logical pixels the preview catalog also uses two columns with the photo on top. The whole card opens the equipment details. Borrowers can return directly to Explore from an empty requests screen. Booking activity shows pickup and return timestamps beside their corresponding events.

- Use [`resident_theme.dart`](../mobile/lib/resident_theme.dart) for the palette and component themes. The canvas is light gray-green, cards and fields are white, and forest green marks primary actions. Status-bucket views (Requests, Inbox, My listings, Mobile Admin) use the single-row `HulamSegmentedNav` with compact count badges, while multi-facet filters (Explore, Schedule, and contextual alert chips like `Overdue`, `Pay due`, `Rejected`) use `HulamFilterBar` + `HulamFilterChip` with solid primary active fill and `onPrimary` text; pale green highlights selected navigation. Sage marks offers and other status labels, with amber reserved for statuses that need attention.
- Use the shared 20 px card radius and 16 px button and field radius. Use the themed title sizes and keep layouts readable on narrow phones.
- Use `ResidentBrandMark` for the HULAM "H" mark. It matches the launcher icon.
- Use [`ResidentAppBar`](../mobile/lib/resident_app_bar.dart) for resident headers and `ResidentBarSurface` for navigation or fixed booking actions. Both use opaque surfaces. Let the scaffold reserve space for fixed bars.
- Keep booking statuses visible as text. Keep the three navigation labels Explore, My requests, and Owner.
- When changing a resident screen, verify it at phone width and run the resident booking and owner-overlap widget tests. Update this guide if the shared design changes.

## Preview the flow

From the `mobile` directory, run `flutter pub get` and `flutter run`. Choose **Enter resident preview**, open the cordless drill, request dates, and submit a request. Open **Owner** to approve it, confirm the deposit, mark it released, and mark it returned. Open **My requests** to check the matching borrower status.

To try an overlap, create a listing under **Owner → My listings**. Return to Owner, expand the listing, and approve Marco's sample request. Select Ernesto's request for the same listing. Its approval action is disabled because the reservation includes one of the same dates.

The preview uses sample accounts, bundled photos, and in-memory data that resets on restart. Supabase authentication, device photo uploads, persistent records, and server-side checks across real users are separate from the Flutter demo. Residents arrange pickup, return, and payment directly.
