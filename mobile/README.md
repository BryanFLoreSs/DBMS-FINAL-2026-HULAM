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

## Build the Android demo APK

1. Keep the Supabase JSON from the previous section outside Git
   (for example `~/.config/hulam/hulam-prod.json`).
2. For a properly signed build, create an upload keystore once and keep its
   password safe:

   ```sh
   keytool -genkey -v -keystore ~/hulam-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

   Then create `android/key.properties` (ignored by Git):

   ```properties
   storePassword=YOUR_PASSWORD
   keyPassword=YOUR_PASSWORD
   keyAlias=upload
   storeFile=/absolute/path/to/hulam-upload.jks
   ```

   Without `key.properties`, release builds are signed with the debug key.
   That is fine for installing the demo on your own phones.
3. Build:

   ```sh
   flutter build apk --release --dart-define-from-file=/path/to/hulam-prod.json
   ```

   The APK is at `build/app/outputs/flutter-apk/app-release.apk`. A build
   without `--dart-define-from-file` opens only the sample preview, so do not
   share one.
