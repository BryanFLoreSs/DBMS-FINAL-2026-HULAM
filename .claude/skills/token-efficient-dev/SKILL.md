---
name: token-efficient-dev
description: Minimize unnecessary context and token consumption during Flutter, Dart, and Supabase development. Use when exploring projects, debugging, researching packages, implementing features, or managing long sessions.
---

# Token Efficient Development

## Core principles
- Use the minimum context needed to complete the task.
- Never read the entire project unless explicitly requested.
- Inspect project structure before opening files.
- Search for specific symbols before reading large files.
- Read only relevant file sections.
- Avoid repeating information already established.
- Never re-fetch documentation unnecessarily.
- Avoid dumping entire terminal outputs.
- Summarize lengthy tool results into actionable findings.
- Do not repeat unchanged code in responses.

## Flutter and Dart
- Inspect pubspec.yaml before researching dependencies.
- Use targeted searches with rg.
- Read relevant widgets, providers, services, and models only.
- Run dart format on changed files.
- Run flutter analyze and report relevant diagnostics.
- Avoid unnecessary dependency research.

## Supabase
- Inspect only the relevant database schema and policies.
- Query specific tables and columns.
- Avoid dumping entire database records.
- Never retrieve sensitive user information unnecessarily.
- Never expose secrets or service_role credentials.
- Do not perform destructive database operations without approval.

## Documentation
- Use Context7 when current package documentation is needed.
- Search for the exact API or feature.
- Avoid repeatedly loading the same documentation.
- Prefer official documentation.

## Terminal output
- Prefer concise commands.
- Filter long outputs using grep, rg, head, or tail.
- Do not dump generated files or build directories.
- Avoid unnecessary verbose debug logs.

## Context management
- Use /context to inspect context usage.
- Use /compact when a task becomes lengthy.
- Preserve implementation decisions, modified files, errors, and remaining tasks when compacting.
- Use /clear when switching to an unrelated task.
- Maintain useful project knowledge through auto memory.

## Coding behavior
- Do not sacrifice code quality or security to save tokens.
- Do not skip required tests.
- Avoid unnecessary explanations.
- Provide concise implementation summaries.
