# LakayGoPay — Leaked Password Protection rollout

## Current Production constraint

The Supabase organization hosting `lakaygopay-web` is currently on the **Free** plan. Supabase documents Leaked Password Protection as available on **Pro and above**. The project setting cannot be enabled from SQL migrations or application code.

Official reference: https://supabase.com/docs/guides/auth/password-security

## Safe activation procedure

1. Confirm the organization owner has approved any Pro-plan cost before upgrading. Do not upgrade automatically.
2. After the plan is eligible, open Supabase Dashboard → Authentication → Sign In / Providers → Email → Password security.
3. Enable **Leaked Password Protection** (HaveIBeenPwned Pwned Passwords check).
4. Do not simultaneously change minimum password length or character-composition rules; keep this rollout isolated.
5. Test a new signup, a password change/reset, and a known-compromised test password in a non-production project first.
6. Verify the Auth response rejects the compromised password with the expected weak-password error, while a strong test password succeeds.
7. Only then enable the setting for Production and monitor signup/password-reset failures. Do not alter user passwords or invalidate sessions as part of this change.

## Not done

- No plan upgrade was performed.
- No Auth setting was changed.
- No user credential, session, or password record was modified.
- This document is a rollout runbook, not evidence that protection is enabled.
