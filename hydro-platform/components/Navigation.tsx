'use client';

import { useState } from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { motion, AnimatePresence } from 'framer-motion';
import { ConnectKitButton } from 'connectkit';
import { 
  Bars3Icon, 
  XMarkIcon,
  HomeIcon,
  GlobeAltIcon,
  ChartBarIcon,
  BookOpenIcon,
  AcademicCapIcon,
  WaveIcon 
} from '@heroicons/react/24/outline';

const navigation = [
  { name: 'Home', href: '/', icon: HomeIcon },
  { name: 'Registry', href: '/registry', icon: GlobeAltIcon },
  { name: 'Learn', href: '/learn', icon: AcademicCapIcon },
  { name: 'Analytics', href: '/analytics', icon: ChartBarIcon },
  { name: 'Docs', href: '/docs', icon: BookOpenIcon },
];

export default function Navigation() {
  const [isOpen, setIsOpen] = useState(false);
  const pathname = usePathname();

  return (
    <nav className="fixed top-0 left-0 right-0 z-50 glass-panel border-0 rounded-none">
      <div className="container mx-auto px-6">
        <div className="flex items-center justify-between h-16">
          {/* Logo */}
          <Link href="/" className="flex items-center space-x-2 group">
            <WaveIcon className="w-8 h-8 text-water-cyan-400 group-hover:scale-110 transition-transform" />
            <span className="text-xl font-bold text-water-shimmer">.hydro</span>
          </Link>

          {/* Desktop Navigation */}
          <div className="hidden md:flex items-center space-x-8">
            {navigation.map((item) => {
              const isActive = pathname === item.href;
              return (
                <Link
                  key={item.name}
                  href={item.href}
                  className={`flex items-center space-x-2 px-3 py-2 rounded-lg transition-all duration-300 ${
                    isActive 
                      ? 'text-water-cyan-400 bg-white/10' 
                      : 'text-white/80 hover:text-white hover:bg-white/10'
                  }`}
                >
                  <item.icon className="w-4 h-4" />
                  <span className="font-medium">{item.name}</span>
                  {isActive && (
                    <motion.div
                      layoutId="activeTab"
                      className="absolute bottom-0 left-0 right-0 h-0.5 bg-water-cyan-400"
                      initial={false}
                    />
                  )}
                </Link>
              );
            })}
          </div>

          {/* Desktop Connect Button */}
          <div className="hidden md:block">
            <ConnectKitButton.Custom>
              {({ isConnected, show, truncatedAddress, ensName }) => (
                <button
                  onClick={show}
                  className="glass-button text-white font-medium px-4 py-2"
                >
                  {isConnected ? (ensName ?? truncatedAddress) : 'Connect Wallet'}
                </button>
              )}
            </ConnectKitButton.Custom>
          </div>

          {/* Mobile Menu Button */}
          <button
            onClick={() => setIsOpen(!isOpen)}
            className="md:hidden glass-button p-2"
          >
            {isOpen ? (
              <XMarkIcon className="w-6 h-6 text-white" />
            ) : (
              <Bars3Icon className="w-6 h-6 text-white" />
            )}
          </button>
        </div>
      </div>

      {/* Mobile Navigation */}
      <AnimatePresence>
        {isOpen && (
          <motion.div
            initial={{ opacity: 0, height: 0 }}
            animate={{ opacity: 1, height: 'auto' }}
            exit={{ opacity: 0, height: 0 }}
            className="md:hidden border-t border-white/20 bg-hydro-blue-900/95 backdrop-blur-lg"
          >
            <div className="container mx-auto px-6 py-4 space-y-4">
              {navigation.map((item) => {
                const isActive = pathname === item.href;
                return (
                  <Link
                    key={item.name}
                    href={item.href}
                    onClick={() => setIsOpen(false)}
                    className={`flex items-center space-x-3 px-4 py-3 rounded-lg transition-all ${
                      isActive 
                        ? 'text-water-cyan-400 bg-white/10' 
                        : 'text-white/80 hover:text-white hover:bg-white/10'
                    }`}
                  >
                    <item.icon className="w-5 h-5" />
                    <span className="font-medium">{item.name}</span>
                  </Link>
                );
              })}
              
              {/* Mobile Connect Button */}
              <div className="pt-4 border-t border-white/20">
                <ConnectKitButton.Custom>
                  {({ isConnected, show, truncatedAddress, ensName }) => (
                    <button
                      onClick={() => {
                        show();
                        setIsOpen(false);
                      }}
                      className="w-full glass-button text-white font-medium py-3"
                    >
                      {isConnected ? (ensName ?? truncatedAddress) : 'Connect Wallet'}
                    </button>
                  )}
                </ConnectKitButton.Custom>
              </div>
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </nav>
  );
}