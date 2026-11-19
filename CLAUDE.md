
# Flutter + Dart + Supabase Engineering Rules

## Development standards
- Use the latest stable Flutter and Dart SDK compatible with the project.
- Follow official Flutter and Dart conventions.
- Prefer clean, modular, maintainable architecture.
- Keep widgets small and reusable.
- Separate UI, business logic, and data access.
- Avoid unnecessary dependencies.

## Flutter development
- Use null safety.
- Prefer const constructors where possible.
- Handle loading, empty, success, and error states.
- Support different screen sizes.
- Follow accessibility guidelines.
- Avoid unnecessary widget rebuilds.
- Use proper lifecycle and async handling.

## Supabase integration
- Use supabase_flutter.
- Keep Supabase initialization centralized.
- Never expose service_role keys in the mobile application.
- Use publishable keys for client-side initialization.
- Enforce Row Level Security (RLS).
- Never assume frontend authorization is sufficient.
- Validate permissions at the database level.
- Use secure authentication and session handling.
- Never hardcode credentials or secrets.

## Database management
- Inspect the existing schema before modifying it.
- Create version-controlled SQL migrations.
- Review migration SQL before execution.
- Never modify production data without explicit approval.
- Test RLS policies with different user roles.
- Avoid destructive migrations unless explicitly approved.

## Testing and debugging
Before considering a feature complete:
1. Run dart format.
2. Run flutter analyze.
3. Run relevant unit tests.
4. Run widget tests where appropriate.
5. Test authentication and database operations.
6. Check Android and iOS compatibility.
7. Report any remaining errors.

## AI coding behavior
- Inspect existing project architecture before editing.
- Do not rewrite working code unnecessarily.
- Explain significant architectural decisions.
- Never invent package APIs.
- Consult current official documentation when uncertain.
- Ask before destructive operations.
- Never claim a test passed without actually running it.
