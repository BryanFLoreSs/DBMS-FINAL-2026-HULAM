# Native push notifications

Every HULAM notification already lands in `public.notifications` (booking requests, approvals, release and return updates, chat messages, listing reviews, ID verification, promotions, announcements). Each new row is now also sent to the recipient's phone as a system notification through Firebase Cloud Messaging (FCM). FCM is free.

The code ships switched off. Until the steps below are done, the app runs as before: Firebase initialization fails quietly, no device tokens are saved, and the database trigger skips the push.

## How it works

1. After sign-in, the app asks for notification permission and saves the device's FCM token with `register_push_device_token`. Sign-out removes the token with `unregister_push_device_token`.
2. `trg_dispatch_push_notification` runs after each insert into `notifications` and posts the new `notification_id` to the `send-push` Edge Function through `pg_net`.
3. `send-push` finds the recipients' tokens (one user, or every active admin, moderator or resident for broadcasts), sends through FCM HTTP v1, and deletes tokens that FCM reports as unregistered.
4. Tapping the notification opens the screen its quick action points to (schedule, chat, requests and so on), or the notification center when it has no quick action.

| Piece | File |
| --- | --- |
| Token table, RPCs, dispatch trigger | `supabase/migrations/20261210000000_push_device_tokens.sql` |
| SQL tests | `supabase/tests/push_device_tokens.sql` |
| Sender | `supabase/functions/send-push/index.ts` |
| App service | `mobile/lib/hulam_push.dart` |

## 1. Create the Firebase project

1. In the [Firebase console](https://console.firebase.google.com/), create a project (Google Analytics is not needed).
2. Add an **Android app** with package name `com.hulam.hulam`. Download `google-services.json` to `mobile/android/app/google-services.json`.
3. For iOS (optional, see below), add an **Apple app** with the Runner bundle ID. Download `GoogleService-Info.plist`, then add it to the Runner target in Xcode (drag it into `Runner/` with "Copy items if needed" and the Runner target ticked).
4. Under **Project settings → Service accounts**, select **Generate new private key**. Store this JSON as a secret (step 3). Never commit it.

Gradle applies the Google Services plugin only when `google-services.json` exists, so builds without it still work.

`google-services.json` and `GoogleService-Info.plist` are git-ignored: keep them local and never commit them. In Google Cloud Console → **APIs & Services → Credentials**, restrict the Android API key to the `com.hulam.hulam` package and your signing SHA-1, and to the Firebase APIs the app uses.

## 2. Apply the migration

Apply `20261210000000_push_device_tokens.sql` the same way as the other migrations. It enables `pg_net` where it is available.

## 3. Deploy the Edge Function

```bash
supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat path/to/service-account.json)"
```

```bash
supabase secrets set PUSH_WEBHOOK_SECRET="$(openssl rand -hex 32)"
```

```bash
supabase functions deploy send-push --no-verify-jwt
```

`--no-verify-jwt` is needed because the database calls the function without a user session. The function rejects any request that does not carry `PUSH_WEBHOOK_SECRET`.

## 4. Point the database at the function

In the SQL editor, store the function URL and the same secret value in Vault:

```sql
select vault.create_secret('https://<project-ref>.supabase.co/functions/v1/send-push', 'hulam_push_function_url');
select vault.create_secret('<same value as PUSH_WEBHOOK_SECRET>', 'hulam_push_webhook_secret');
```

To turn push off again, delete either secret. Notifications keep working in the app.

## 5. Test

1. Run the app on an Android phone or emulator with Google Play services, sign in, and allow notifications.
2. Check that a token was saved: `select user_id, platform, updated_at from push_device_tokens;`
3. Put the app in the background and trigger an event from a second account, such as a booking request or a chat message. The notification should appear within a few seconds.
4. If nothing arrives, check **Edge Functions → send-push → Logs**, and `select * from net._http_response order by created desc limit 5;` for the trigger's calls.

## iOS

Apple only delivers push to apps signed with a paid Apple Developer account ($99/year). Without one, iOS registration fails quietly and the in-app notification center still works. With one:

1. In the Apple Developer portal, create an **APNs Authentication Key** (.p8) and upload it under Firebase **Project settings → Cloud Messaging → Apple app configuration**.
2. In Xcode, Runner target → **Signing & Capabilities**: add **Push Notifications**. **Background Modes → Remote notifications** is already set in `Info.plist`.
3. Test on a real iPhone. The iOS Simulator cannot receive remote push.
