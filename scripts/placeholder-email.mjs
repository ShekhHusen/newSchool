// Same format as placeholderEmail() in src/modules/auth/identifier.ts (D-074); a test
// keeps the two equal. Scripts run in plain Node and cannot import the TypeScript file.
export function placeholderEmail(username, schoolId) {
  const school = schoolId.replace(/-/g, "").toLowerCase().slice(0, 12);
  return `${username.trim().toLowerCase()}.${school}@no-email.schoolflow.invalid`;
}
