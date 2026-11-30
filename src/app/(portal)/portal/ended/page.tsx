export const metadata = { title: "Parent Portal · SchoolFlow" };

/** After sign-out or when the session ended. */
export default function Page() {
  return (
    <section className="mx-auto flex w-full max-w-sm flex-col gap-2 rounded border border-line bg-surface p-4">
      <h1 className="text-xl font-semibold">Parent Portal</h1>
      <p className="text-sm">
        You are signed out. Open the school&apos;s portal link to sign in again.
      </p>
    </section>
  );
}
