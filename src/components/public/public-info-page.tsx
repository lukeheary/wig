import type { ReactNode } from "react";
import Link from "next/link";
import { ArrowLeft, ArrowUpRight } from "lucide-react";
import { WigLogo } from "@/components/ui/wig-logo";
import styles from "./public-info-page.module.css";

const pages = [
  { href: "/support", label: "Support" },
  { href: "/privacy", label: "Privacy" },
  { href: "/community-guidelines", label: "Community guidelines" },
];

export function PublicInfoPage({ currentPath, children }: {
  currentPath: string;
  children: ReactNode;
}) {
  return (
    <div className={styles.page}>
      <a href="#content" className={styles.skipLink}>Skip to content</a>
      <header className={styles.header}>
        <nav className={styles.topNav} aria-label="Main navigation">
          <WigLogo href="/" className="size-12 md:size-14" />
          <Link href="/" className={styles.backLink}>
            <ArrowLeft size={15} aria-hidden="true" /> Back to WIG
          </Link>
        </nav>
      </header>
      <div className={styles.layout}>
        <aside className={styles.sidebar}>
          <p className={styles.eyebrow}>Here to help</p>
          <nav aria-label="Help and information" className={styles.pageNav}>
            {pages.map(({ href, label }) => (
              <Link key={href} href={href} aria-current={currentPath === href ? "page" : undefined}>
                {label}<ArrowUpRight size={15} aria-hidden="true" />
              </Link>
            ))}
          </nav>
        </aside>
        <main id="content" className={styles.content}>{children}</main>
      </div>
      <footer className={styles.footer}>
        <span>© {new Date().getFullYear()} WIG</span>
        <Link href="/">Discover events &amp; see who is going <ArrowUpRight size={14} aria-hidden="true" /></Link>
      </footer>
    </div>
  );
}
