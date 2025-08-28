import './globals.css';
import type { Metadata } from 'next';
import { Inter } from 'next/font/google';
import { Providers } from './providers';
import Navigation from '../components/Navigation';

const inter = Inter({ subsets: ['latin'] });

export const metadata: Metadata = {
  title: '.hydro - Water Rights Domain Registry',
  description: '3D Interactive Water Rights Platform with AI Assistant - Tokenize and manage water rights as RWAs',
  keywords: 'water rights, RWA, tokenization, domains, blockchain, AI assistant',
  authors: [{ name: 'Digital Giant x MOG Sovereign Domains' }],
  openGraph: {
    title: '.hydro - Water Rights Domain Registry',
    description: '3D Interactive Water Rights Platform with AI Assistant',
    type: 'website',
    images: ['/og-hydro.png'],
  },
  twitter: {
    card: 'summary_large_image',
    title: '.hydro - Water Rights Domain Registry',
    description: '3D Interactive Water Rights Platform with AI Assistant',
    images: ['/og-hydro.png'],
  },
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="en">
      <body className={inter.className}>
        <Providers>
          <div className="relative min-h-screen">
            {/* Animated water bubbles background */}
            <div className="fixed inset-0 pointer-events-none z-0">
              {Array.from({ length: 15 }, (_, i) => (
                <div
                  key={i}
                  className="water-bubble"
                  style={{
                    width: `${Math.random() * 20 + 10}px`,
                    height: `${Math.random() * 20 + 10}px`,
                    left: `${Math.random() * 100}%`,
                    top: `${Math.random() * 100}%`,
                    animationDelay: `${Math.random() * 4}s`,
                    animationDuration: `${Math.random() * 3 + 3}s`,
                  }}
                />
              ))}
            </div>
            
            {/* Main content */}
            <div className="relative z-10">
              <Navigation />
              {children}
            </div>
          </div>
        </Providers>
      </body>
    </html>
  );
}