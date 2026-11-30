// User-facing auth messages (DESIGN §11). One line, the same for every wrong input.
export const AUTH_MESSAGES = {
  loginFailed: "Username, email or password is not correct.",
  locked: "Too many attempts. Try again in 15 minutes or ask the Owner.",
  /** D-153 soft account limit; the same text for real and unknown names. */
  wait: (seconds: number) =>
    `Too many attempts. Wait ${seconds} ${seconds === 1 ? "second" : "seconds"} and try again.`,
  forgotReply: "If this account has an email, a link was sent. Otherwise ask the Owner.",
  sessionExpired: "Your session has ended. Sign in again.",
  idle: "You were signed out after 60 minutes without use. Sign in again.",
  inactive: "This account cannot sign in. Ask the Owner.",
  resetLinkFailed:
    "This link is not valid any more. Ask for a new one on the same computer, or ask the Owner.",
  passwordChangeFirst: "Set your own password first.",
  passwordChanged: "Password saved.",
  twoFactorFirst: "Enter the code from your authenticator app first.",
  twoFactorWrong: "This code is not correct or has expired. Enter the new code from the app.",
} as const;
