# HULAM | Day 13 Progress Log

**Database Management Systems · Group HULAM** · Monday, November 23, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 12](../day-12/DBMS_Day12_Rest_and_Review.md). It was written on December 5 from the Git history and merged pull requests.

## Summary

Merged the marketplace visual refresh across both the Flutter resident app and the React admin dashboard, introducing a shared design system, reusable UI primitives, and animated sign-in feedback.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Mobile design system | Introduced shared theme tokens and reusable marketplace components (`resident_theme.dart`, `resident_ui.dart`) and refreshed `resident_borrowing.dart`, `resident_owner_listings.dart`, `resident_request_history.dart`, `resident_auth.dart`, `resident_app_bar.dart`, and `resident_preview.dart`. | Bryan Flores |
| Sign-in feedback | Added animated sign-in feedback and validation polish across the mobile authentication screen and admin web sign-in flow. | Bryan Flores |
| Admin web styling | Updated `admin-web/index.html`, `admin-web/src/main.jsx`, and `admin-web/src/style.css` to align with the refreshed HULAM marketplace palette and layout. | Bryan Flores |
| Mobile tests | Added theme tests (`resident_theme_test.dart`) and expanded `resident_auth_test.dart` and `resident_borrow_details_test.dart`. | Bryan Flores |

## Pull requests merged

- [#81](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/81) Redesign HULAM as a marketplace with animated sign-in feedback

## Next

- Build the Field Pass handover screen and segmented Activity Queue for resident bookings.
