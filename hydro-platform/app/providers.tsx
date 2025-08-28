'use client';

import { WagmiConfig, createConfig } from 'wagmi';
import { polygon } from 'wagmi/chains';
import { ConnectKitProvider, getDefaultConfig } from 'connectkit';
import { createContext, useContext, useState, ReactNode } from 'react';

// Create wagmi config
const config = createConfig(
  getDefaultConfig({
    appName: '.hydro - Water Rights Registry',
    appDescription: '3D Interactive Water Rights Platform with AI Assistant',
    appUrl: 'https://hydro.domains',
    appIcon: '/hydro-icon.png',
    walletConnectProjectId: process.env.NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID || '',
    chains: [polygon],
  })
);

// AI Assistant Context
interface AIAssistantContextType {
  isOpen: boolean;
  setIsOpen: (open: boolean) => void;
  messages: Array<{ role: 'user' | 'assistant'; content: string; timestamp: Date }>;
  addMessage: (role: 'user' | 'assistant', content: string) => void;
  isLoading: boolean;
  setIsLoading: (loading: boolean) => void;
}

const AIAssistantContext = createContext<AIAssistantContextType | undefined>(undefined);

export function useAIAssistant() {
  const context = useContext(AIAssistantContext);
  if (!context) {
    throw new Error('useAIAssistant must be used within AIAssistantProvider');
  }
  return context;
}

function AIAssistantProvider({ children }: { children: ReactNode }) {
  const [isOpen, setIsOpen] = useState(false);
  const [messages, setMessages] = useState<Array<{ role: 'user' | 'assistant'; content: string; timestamp: Date }>>([
    {
      role: 'assistant',
      content: 'Hello! I\'m your AI assistant specialized in water rights and RWA (Real World Assets) systems. I can help you understand water tokenization, navigate the .hydro domain registry, and provide insights on water rights valuation. How can I assist you today?',
      timestamp: new Date()
    }
  ]);
  const [isLoading, setIsLoading] = useState(false);

  const addMessage = (role: 'user' | 'assistant', content: string) => {
    setMessages(prev => [...prev, { role, content, timestamp: new Date() }]);
  };

  return (
    <AIAssistantContext.Provider
      value={{
        isOpen,
        setIsOpen,
        messages,
        addMessage,
        isLoading,
        setIsLoading,
      }}
    >
      {children}
    </AIAssistantContext.Provider>
  );
}

export function Providers({ children }: { children: ReactNode }) {
  return (
    <WagmiConfig config={config}>
      <ConnectKitProvider
        theme="midnight"
        customTheme={{
          '--ck-connectbutton-background': 'rgba(255, 255, 255, 0.1)',
          '--ck-connectbutton-hover-background': 'rgba(255, 255, 255, 0.2)',
          '--ck-connectbutton-border-radius': '16px',
          '--ck-modal-background': 'rgba(14, 165, 233, 0.95)',
          '--ck-body-background': 'rgba(14, 165, 233, 0.1)',
          '--ck-border-radius': '16px',
        }}
      >
        <AIAssistantProvider>
          {children}
        </AIAssistantProvider>
      </ConnectKitProvider>
    </WagmiConfig>
  );
}