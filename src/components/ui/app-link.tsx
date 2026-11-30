"use client";

import NextLink from "next/link";
import { useRouter } from "next/navigation";
import type { ComponentProps, FocusEvent, MouseEvent, TouchEvent } from "react";

type Props = ComponentProps<typeof NextLink>;

/**
 * The app's link (perf phase 2, owner's request 2026-11-29). Next.js prefetches every link
 * that scrolls into view; on a page with many links (Reports: 21) each prefetch is one
 * more request through the middleware (and its get_me()) on a weak line. This link does
 * not prefetch on view; it prefetches when the pointer comes over it, it gets keyboard
 * focus or a finger touches it, which still starts loading before the click. A page that
 * really wants the old behaviour passes `prefetch` itself.
 */
export default function Link({ prefetch, onMouseEnter, onFocus, onTouchStart, href, ...rest }: Props) {
  const router = useRouter();
  const target = typeof href === "string" ? href : null;
  const warm = () => {
    if (target && target.startsWith("/") && !target.startsWith("//")) router.prefetch(target);
  };
  return (
    <NextLink
      href={href}
      prefetch={prefetch ?? false}
      onMouseEnter={(event: MouseEvent<HTMLAnchorElement>) => {
        warm();
        onMouseEnter?.(event);
      }}
      onFocus={(event: FocusEvent<HTMLAnchorElement>) => {
        warm();
        onFocus?.(event);
      }}
      onTouchStart={(event: TouchEvent<HTMLAnchorElement>) => {
        warm();
        onTouchStart?.(event);
      }}
      {...rest}
    />
  );
}
