# HULAM administration

Run `npm ci` and `npm run dev` in this directory. Copy `.env.example` to `.env.local` and supply the development Supabase URL and publishable key. Apply the repository migrations first. Sign in with an active administrator account.

Administrators can activate or deactivate residents, submit listing reviews, and monitor transactions, deposits, pickup, return, and overdue records. Authorization is enforced by database policies and operations.

For Vercel, select `admin-web` as the root directory, Vite as the framework, `npm run build` as the build command, and `dist` as the output directory. Configure both variables from `.env.example` in the deployment environment. Run `npm run build` for local production validation.
