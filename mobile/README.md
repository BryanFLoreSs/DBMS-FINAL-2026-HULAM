# HULAM Mobile App

Start with the [Android setup and run commands](../README.md#run-the-android-app).
The app starts at [`lib/main.dart`](lib/main.dart). Tap **Enter resident preview**
to use the sample catalog and listing editor.

- [`lib/`](lib/) contains the Dart app code.
- [`assets/equipment/`](assets/equipment/) contains the sample equipment photos.
- [`test/`](test/) contains the Flutter tests.

## Connect the resident sign-in screen

Create a local JSON file outside Git with `SUPABASE_URL` and
`SUPABASE_PUBLISHABLE_KEY` from the development project's Connect panel.
Run `flutter run --dart-define-from-file=/path/to/hulam-dev.json` on Android.
The configured build opens the Supabase sign-in and account creation screen.
Enable email sign-ups and keep email confirmation enabled in the development project.
Confirm the email, then sign in. The first sign-in creates the resident profile
for a confirmed address. Existing accounts without an Auth link still need to be
linked by the project owner.
In **My listings**, choose **Add listing** to offer equipment for borrowing.
After an administrator approves the listing, another resident can find it in
**Explore**, choose dates (including a single day), and send a borrowing request.
Both date endpoints count when checking availability. Submitted requests appear in
**My requests**.
An active resident can also view and edit
their listing details, remove existing date blocks, see incoming requests,
and open their own request history. Owners can decline pending requests.
These flows require the corresponding Supabase migrations. Builds without configuration
open the standalone sample preview.
