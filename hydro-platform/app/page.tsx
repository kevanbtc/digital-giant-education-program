'use client';

import { motion } from 'framer-motion';
import { ConnectKitButton } from 'connectkit';
import WaterScene from '../components/WaterScene';
import AIAssistant from '../components/AIAssistant';
import { 
  GlobeAltIcon, 
  ChartBarIcon, 
  ShieldCheckIcon, 
  CubeTransparentIcon,
  WaveIcon,
  BanknotesIcon 
} from '@heroicons/react/24/outline';

const features = [
  {
    icon: WaveIcon,
    title: 'Water Rights Tokenization',
    description: 'Convert physical water rights into tradeable digital assets with full legal compliance.',
    price: '$2,500 - $500,000',
  },
  {
    icon: GlobeAltIcon,
    title: 'Domain Resolution',
    description: 'Decentralized naming system for water facilities and rights management.',
    price: '$500 - $50,000',
  },
  {
    icon: ChartBarIcon,
    title: 'RWA Valuation',
    description: 'AI-powered valuation of water assets using market data and flow analysis.',
    price: 'Real-time pricing',
  },
  {
    icon: ShieldCheckIcon,
    title: 'Compliance Engine',
    description: 'Automated regulatory compliance for water rights transfers and trading.',
    price: 'Built-in',
  },
  {
    icon: CubeTransparentIcon,
    title: 'ERC-6551 Vaults',
    description: 'Programmable vault accounts for each domain with smart contract capabilities.',
    price: 'Included',
  },
  {
    icon: BanknotesIcon,
    title: 'Stablecoin Payments',
    description: 'USDC/USDT payments with atomic settlement and affiliate program.',
    price: '5-10% commission',
  },
];

const waterTypes = [
  { name: 'Spring Source Rights', price: '$500K', scarcity: 'Ultra Rare' },
  { name: 'Surface Water Rights', price: '$250K', scarcity: 'Rare' },
  { name: 'Groundwater Rights', price: '$100K', scarcity: 'Limited' },
  { name: 'Treatment Facilities', price: '$50K', scarcity: 'Premium' },
  { name: 'Distribution Networks', price: '$25K', scarcity: 'Standard' },
  { name: 'Research Stations', price: '$10K', scarcity: 'Available' },
];

export default function HomePage() {
  return (
    <div className="min-h-screen">
      {/* Hero Section */}
      <section className="relative pt-20 pb-32 overflow-hidden">
        <div className="container mx-auto px-6 relative z-10">
          <div className="text-center mb-12">
            <motion.h1
              initial={{ opacity: 0, y: 50 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.8 }}
              className="text-6xl md:text-8xl font-bold text-water-shimmer mb-6"
            >
              .hydro
            </motion.h1>
            
            <motion.p
              initial={{ opacity: 0, y: 30 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.8, delay: 0.2 }}
              className="text-xl md:text-2xl text-white/90 mb-8 max-w-3xl mx-auto"
            >
              The premier 3D interactive platform for water rights tokenization and domain management.
              Powered by AI and built for the future of RWA systems.
            </motion.p>
            
            <motion.div
              initial={{ opacity: 0, scale: 0.8 }}
              animate={{ opacity: 1, scale: 1 }}
              transition={{ duration: 0.8, delay: 0.4 }}
              className="flex flex-col md:flex-row gap-4 justify-center items-center"
            >
              <ConnectKitButton.Custom>
                {({ isConnected, show, truncatedAddress, ensName }) => (
                  <button
                    onClick={show}
                    className="glass-button text-white font-semibold px-8 py-4 text-lg"
                  >
                    {isConnected ? (ensName ?? truncatedAddress) : 'Connect Wallet'}
                  </button>
                )}
              </ConnectKitButton.Custom>
              
              <button className="glass-button text-white font-semibold px-8 py-4 text-lg">
                Explore Registry
              </button>
            </motion.div>
          </div>

          {/* 3D Water Scene */}
          <motion.div
            initial={{ opacity: 0, scale: 0.8 }}
            animate={{ opacity: 1, scale: 1 }}
            transition={{ duration: 1, delay: 0.6 }}
            className="max-w-4xl mx-auto"
          >
            <WaterScene />
          </motion.div>
        </div>
      </section>

      {/* Features Section */}
      <section className="py-20 relative">
        <div className="container mx-auto px-6">
          <motion.h2
            initial={{ opacity: 0, y: 30 }}
            whileInView={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6 }}
            className="text-4xl md:text-5xl font-bold text-center text-white mb-16"
          >
            Revolutionary Water Rights Platform
          </motion.h2>
          
          <div className="grid md:grid-cols-2 lg:grid-cols-3 gap-8">
            {features.map((feature, index) => (
              <motion.div
                key={feature.title}
                initial={{ opacity: 0, y: 50 }}
                whileInView={{ opacity: 1, y: 0 }}
                transition={{ duration: 0.6, delay: index * 0.1 }}
                className="domain-card group"
              >
                <div className="flex items-center mb-4">
                  <feature.icon className="w-8 h-8 text-water-cyan-400 mr-3 group-hover:scale-110 transition-transform" />
                  <h3 className="text-xl font-semibold text-white">{feature.title}</h3>
                </div>
                <p className="text-white/80 mb-4">{feature.description}</p>
                <div className="text-water-cyan-300 font-semibold">{feature.price}</div>
              </motion.div>
            ))}
          </div>
        </div>
      </section>

      {/* Water Rights Types */}
      <section className="py-20 relative">
        <div className="container mx-auto px-6">
          <motion.h2
            initial={{ opacity: 0, y: 30 }}
            whileInView={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6 }}
            className="text-4xl md:text-5xl font-bold text-center text-white mb-16"
          >
            Premium Water Rights Domains
          </motion.h2>
          
          <div className="grid md:grid-cols-2 lg:grid-cols-3 gap-6 max-w-6xl mx-auto">
            {waterTypes.map((type, index) => (
              <motion.div
                key={type.name}
                initial={{ opacity: 0, scale: 0.8 }}
                whileInView={{ opacity: 1, scale: 1 }}
                transition={{ duration: 0.5, delay: index * 0.1 }}
                className="glass-panel p-6 hover:bg-white/15 transition-all duration-300 group cursor-pointer water-flow-bg"
              >
                <div className="flex justify-between items-start mb-4">
                  <h3 className="text-lg font-semibold text-white group-hover:text-water-cyan-300 transition-colors">
                    {type.name}
                  </h3>
                  <span className={`text-xs px-2 py-1 rounded-full ${
                    type.scarcity === 'Ultra Rare' ? 'bg-purple-500/20 text-purple-300' :
                    type.scarcity === 'Rare' ? 'bg-yellow-500/20 text-yellow-300' :
                    type.scarcity === 'Limited' ? 'bg-orange-500/20 text-orange-300' :
                    type.scarcity === 'Premium' ? 'bg-blue-500/20 text-blue-300' :
                    type.scarcity === 'Standard' ? 'bg-green-500/20 text-green-300' :
                    'bg-gray-500/20 text-gray-300'
                  }`}>
                    {type.scarcity}
                  </span>
                </div>
                <div className="text-2xl font-bold text-water-cyan-400 mb-2">
                  {type.price}
                </div>
                <button className="w-full glass-button text-white py-2 group-hover:bg-white/20 transition-all">
                  Register Domain
                </button>
              </motion.div>
            ))}
          </div>
        </div>
      </section>

      {/* CTA Section */}
      <section className="py-20 relative">
        <div className="container mx-auto px-6 text-center">
          <motion.div
            initial={{ opacity: 0, y: 30 }}
            whileInView={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6 }}
            className="glass-panel p-12 max-w-4xl mx-auto"
          >
            <h2 className="text-4xl font-bold text-white mb-6">
              Ready to Tokenize Your Water Rights?
            </h2>
            <p className="text-xl text-white/80 mb-8">
              Join the future of water rights management with blockchain technology,
              AI assistance, and regulatory compliance built-in.
            </p>
            <div className="flex flex-col md:flex-row gap-4 justify-center">
              <button className="glass-button text-white font-semibold px-8 py-4 text-lg ai-glow">
                Start Registration
              </button>
              <button className="glass-button text-white font-semibold px-8 py-4 text-lg">
                View Documentation
              </button>
            </div>
          </motion.div>
        </div>
      </section>

      {/* AI Assistant */}
      <AIAssistant />
    </div>
  );
}