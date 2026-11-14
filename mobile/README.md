# HULAM Android App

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
The configured build opens the Supabase sign-in screen. An active, linked resident can view and edit
their listing details, remove existing date blocks, see incoming requests,
and open their own request history. Owners can decline pending requests.
These flows require the corresponding Supabase migrations. Builds without configuration
open the standalone sample preview.
