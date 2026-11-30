-- Phase 6 cleanup (G0a): drop the T5.3 portal functions that T5.4 replaced with a
-- p_allow_mock version. 20261224000000_phase5_hardening already dropped them on a fresh
-- database; "if exists" makes this a safe no-op there and removes any copy still left on a
-- database where an older build of that migration ran. The new versions stay untouched:
--   portal_school_by_code(text, boolean), portal_otp_request(text x5, boolean),
--   portal_otp_verify(text x5, boolean).
drop function if exists public.portal_otp_request(text, text, text, text, text);
drop function if exists public.portal_otp_verify(text, text, text, text, text);
drop function if exists public.portal_school_by_code(text);
