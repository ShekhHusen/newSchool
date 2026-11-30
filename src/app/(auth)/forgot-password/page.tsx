import { ForgotPasswordForm } from "./forgot-password-form";

/** Forgot password (DESIGN §11): one field, one neutral reply. */
export default function ForgotPasswordPage() {
  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-lg font-semibold text-ink">Forgot password</h1>
      <ForgotPasswordForm />
    </div>
  );
}
