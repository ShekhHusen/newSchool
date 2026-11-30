import { GraduationCap } from "lucide-react";
import { AUTH_MESSAGES } from "@/modules/auth/messages";
import { loginSchoolName } from "@/modules/auth/server/auth-db";
import { loginLogoUrl } from "@/modules/organization/server/school";
import { LoginForm } from "./login-form";

export const dynamic = "force-dynamic";

const NOTICES: Record<string, string> = {
  expired: AUTH_MESSAGES.sessionExpired,
  idle: AUTH_MESSAGES.idle,
  inactive: AUTH_MESSAGES.inactive,
  link: AUTH_MESSAGES.resetLinkFailed,
  signedout: "You are signed out.",
  locked: AUTH_MESSAGES.locked,
};

/** Login (DESIGN §11): school logo (T1.4) and name. */
export default async function LoginPage({
  searchParams,
}: {
  searchParams: Promise<{ next?: string; reason?: string }>;
}) {
  const { next, reason } = await searchParams;
  const [schoolName, logoUrl] = await Promise.all([loginSchoolName(), loginLogoUrl()]);
  return (
    <div className="flex flex-col gap-4">
      <div className="flex items-center gap-2">
        {logoUrl ? (
          // eslint-disable-next-line @next/next/no-img-element -- short-lived signed URL; next/image would cache it.
          <img src={logoUrl} alt="" className="size-10 object-contain" />
        ) : (
          <GraduationCap className="size-6 text-primary" aria-hidden />
        )}
        <h1 className="text-lg font-semibold text-ink">{schoolName}</h1>
      </div>
      {reason && NOTICES[reason] && (
        <p role="status" className="rounded bg-bg px-3 py-2 text-sm text-ink">
          {NOTICES[reason]}
        </p>
      )}
      <LoginForm next={next ?? null} />
    </div>
  );
}
