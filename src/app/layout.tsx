import type { Metadata } from "next";
import { Manrope } from "next/font/google";
import { pt } from "@/shared/i18n/pt";
import "./globals.css";

const manrope = Manrope({ subsets: ["latin"], variable: "--font-manrope" });

export const metadata: Metadata = {
  title: { default: `${pt.brand} · ${pt.slogan}`, template: `%s · ${pt.brand}` },
  description: pt.description,
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="pt-AO" className={manrope.variable}>
      <body className="font-sans antialiased">{children}</body>
    </html>
  );
}
