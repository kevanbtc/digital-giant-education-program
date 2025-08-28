'use client';

import { useState, useEffect } from 'react';
import { motion } from 'framer-motion';
import { ConnectKitButton } from 'connectkit';
import { 
  MagnifyingGlassIcon,
  AdjustmentsHorizontalIcon,
  WaveIcon,
  ChartBarIcon,
  GlobeAltIcon 
} from '@heroicons/react/24/outline';

interface WaterRightsDomain {
  name: string;
  type: string;
  price: string;
  priceUSD: number;
  allocation: string;
  location: string;
  scarcity: 'Ultra Rare' | 'Rare' | 'Limited' | 'Premium' | 'Standard' | 'Available';
  description: string;
  features: string[];
}

const sampleDomains: WaterRightsDomain[] = [
  {
    name: 'vortexspring.hydro',
    type: 'Spring Source Rights',
    price: '$500,000',
    priceUSD: 500000,
    allocation: '1,000,000 GPD',
    location: 'Florida Aquifer System',
    scarcity: 'Ultra Rare',
    description: 'Premium spring source with exceptional flow rates and mineral content',
    features: ['99.9% purity', 'Natural artesian flow', 'FDA approved', 'Zero treatment required']
  },
  {
    name: 'clearriver.hydro',
    type: 'Surface Water Rights',
    price: '$250,000',
    priceUSD: 250000,
    allocation: '500,000 GPD',
    location: 'Colorado River Basin',
    scarcity: 'Rare',
    description: 'Senior water rights with priority allocation dating to 1885',
    features: ['Senior rights', 'Priority allocation', 'Transferable', 'Agricultural certified']
  },
  {
    name: 'deepwell.hydro',
    type: 'Groundwater Rights',
    price: '$100,000',
    priceUSD: 100000,
    allocation: '250,000 GPD',
    location: 'Ogallala Aquifer',
    scarcity: 'Limited',
    description: 'Deep aquifer access with sustainable extraction permits',
    features: ['Sustainable yield', 'Modern infrastructure', 'Municipal grade', 'EPA compliant']
  },
  {
    name: 'purification.hydro',
    type: 'Treatment Facilities',
    price: '$50,000',
    priceUSD: 50000,
    allocation: '100,000 GPD',
    location: 'California Central Valley',
    scarcity: 'Premium',
    description: 'Advanced treatment facility with reverse osmosis and UV sterilization',
    features: ['RO system', 'UV sterilization', 'Automated monitoring', 'NSF certified']
  },
  {
    name: 'distribution.hydro',
    type: 'Distribution Networks',
    price: '$25,000',
    priceUSD: 25000,
    allocation: '50,000 GPD',
    location: 'Texas Hill Country',
    scarcity: 'Standard',
    description: 'Regional distribution network with multiple connection points',
    features: ['Multi-point access', 'Pressure regulation', 'Smart metering', 'Emergency backup']
  },
  {
    name: 'research.hydro',
    type: 'Research Stations',
    price: '$10,000',
    priceUSD: 10000,
    allocation: '10,000 GPD',
    location: 'Great Lakes Region',
    scarcity: 'Available',
    description: 'Research and monitoring station with data collection capabilities',
    features: ['Real-time monitoring', 'Data analytics', 'Quality testing', 'Research access']
  }
];

export default function RegistryPage() {
  const [searchTerm, setSearchTerm] = useState('');
  const [selectedType, setSelectedType] = useState('All Types');
  const [priceRange, setPriceRange] = useState('All Prices');
  const [sortBy, setSortBy] = useState('Price: High to Low');
  const [filteredDomains, setFilteredDomains] = useState(sampleDomains);

  const waterTypes = ['All Types', 'Spring Source Rights', 'Surface Water Rights', 'Groundwater Rights', 'Treatment Facilities', 'Distribution Networks', 'Research Stations'];
  const priceRanges = ['All Prices', 'Under $25K', '$25K - $100K', '$100K - $250K', 'Over $250K'];
  const sortOptions = ['Price: High to Low', 'Price: Low to High', 'Name: A-Z', 'Allocation: High to Low'];

  useEffect(() => {
    let filtered = sampleDomains.filter(domain => {
      const matchesSearch = domain.name.toLowerCase().includes(searchTerm.toLowerCase()) ||
                           domain.type.toLowerCase().includes(searchTerm.toLowerCase()) ||
                           domain.location.toLowerCase().includes(searchTerm.toLowerCase());
      
      const matchesType = selectedType === 'All Types' || domain.type === selectedType;
      
      let matchesPrice = true;
      if (priceRange !== 'All Prices') {
        const price = domain.priceUSD;
        switch (priceRange) {
          case 'Under $25K': matchesPrice = price < 25000; break;
          case '$25K - $100K': matchesPrice = price >= 25000 && price <= 100000; break;
          case '$100K - $250K': matchesPrice = price >= 100000 && price <= 250000; break;
          case 'Over $250K': matchesPrice = price > 250000; break;
        }
      }
      
      return matchesSearch && matchesType && matchesPrice;
    });

    // Sort filtered domains
    switch (sortBy) {
      case 'Price: High to Low':
        filtered.sort((a, b) => b.priceUSD - a.priceUSD);
        break;
      case 'Price: Low to High':
        filtered.sort((a, b) => a.priceUSD - b.priceUSD);
        break;
      case 'Name: A-Z':
        filtered.sort((a, b) => a.name.localeCompare(b.name));
        break;
      case 'Allocation: High to Low':
        filtered.sort((a, b) => parseInt(a.allocation.replace(/[^0-9]/g, '')) - parseInt(b.allocation.replace(/[^0-9]/g, '')));
        break;
    }

    setFilteredDomains(filtered);
  }, [searchTerm, selectedType, priceRange, sortBy]);

  return (
    <div className="min-h-screen pt-8 pb-20">
      <div className="container mx-auto px-6">
        {/* Header */}
        <div className="text-center mb-12">
          <motion.h1
            initial={{ opacity: 0, y: 30 }}
            animate={{ opacity: 1, y: 0 }}
            className="text-5xl font-bold text-water-shimmer mb-4"
          >
            .hydro Registry
          </motion.h1>
          <p className="text-xl text-white/80 mb-8">
            Discover and register premium water rights domains
          </p>
        </div>

        {/* Search and Filters */}
        <div className="glass-panel p-6 mb-8">
          <div className="grid md:grid-cols-2 lg:grid-cols-5 gap-4">
            {/* Search */}
            <div className="lg:col-span-2 relative">
              <MagnifyingGlassIcon className="w-5 h-5 text-white/60 absolute left-3 top-1/2 transform -translate-y-1/2" />
              <input
                type="text"
                placeholder="Search domains..."
                value={searchTerm}
                onChange={(e) => setSearchTerm(e.target.value)}
                className="w-full pl-10 pr-4 py-3 bg-white/10 border border-white/20 rounded-lg text-white placeholder-white/60 focus:outline-none focus:border-water-cyan-400"
              />
            </div>
            
            {/* Type Filter */}
            <select
              value={selectedType}
              onChange={(e) => setSelectedType(e.target.value)}
              className="px-4 py-3 bg-white/10 border border-white/20 rounded-lg text-white focus:outline-none focus:border-water-cyan-400"
            >
              {waterTypes.map(type => (
                <option key={type} value={type} className="bg-hydro-blue-800">{type}</option>
              ))}
            </select>
            
            {/* Price Filter */}
            <select
              value={priceRange}
              onChange={(e) => setPriceRange(e.target.value)}
              className="px-4 py-3 bg-white/10 border border-white/20 rounded-lg text-white focus:outline-none focus:border-water-cyan-400"
            >
              {priceRanges.map(range => (
                <option key={range} value={range} className="bg-hydro-blue-800">{range}</option>
              ))}
            </select>
            
            {/* Sort */}
            <select
              value={sortBy}
              onChange={(e) => setSortBy(e.target.value)}
              className="px-4 py-3 bg-white/10 border border-white/20 rounded-lg text-white focus:outline-none focus:border-water-cyan-400"
            >
              {sortOptions.map(option => (
                <option key={option} value={option} className="bg-hydro-blue-800">{option}</option>
              ))}
            </select>
          </div>
        </div>

        {/* Results Count */}
        <div className="mb-6">
          <p className="text-white/80">
            Showing {filteredDomains.length} of {sampleDomains.length} domains
          </p>
        </div>

        {/* Domain Cards */}
        <div className="grid md:grid-cols-2 lg:grid-cols-3 gap-8">
          {filteredDomains.map((domain, index) => (
            <motion.div
              key={domain.name}
              initial={{ opacity: 0, y: 50 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.5, delay: index * 0.1 }}
              className="domain-card group"
            >
              {/* Domain Header */}
              <div className="flex justify-between items-start mb-4">
                <div>
                  <h3 className="text-xl font-bold text-white mb-1 group-hover:text-water-cyan-300 transition-colors">
                    {domain.name}
                  </h3>
                  <p className="text-water-cyan-200 text-sm">{domain.type}</p>
                </div>
                <span className={`text-xs px-2 py-1 rounded-full ${
                  domain.scarcity === 'Ultra Rare' ? 'bg-purple-500/20 text-purple-300' :
                  domain.scarcity === 'Rare' ? 'bg-yellow-500/20 text-yellow-300' :
                  domain.scarcity === 'Limited' ? 'bg-orange-500/20 text-orange-300' :
                  domain.scarcity === 'Premium' ? 'bg-blue-500/20 text-blue-300' :
                  domain.scarcity === 'Standard' ? 'bg-green-500/20 text-green-300' :
                  'bg-gray-500/20 text-gray-300'
                }`}>
                  {domain.scarcity}
                </span>
              </div>

              {/* Price */}
              <div className="text-3xl font-bold text-water-cyan-400 mb-4">
                {domain.price}
              </div>

              {/* Details */}
              <div className="space-y-3 mb-6">
                <div className="flex items-center text-white/80">
                  <WaveIcon className="w-4 h-4 mr-2 text-water-cyan-400" />
                  <span className="text-sm">{domain.allocation}</span>
                </div>
                <div className="flex items-center text-white/80">
                  <GlobeAltIcon className="w-4 h-4 mr-2 text-water-cyan-400" />
                  <span className="text-sm">{domain.location}</span>
                </div>
              </div>

              {/* Description */}
              <p className="text-white/70 text-sm mb-4 leading-relaxed">
                {domain.description}
              </p>

              {/* Features */}
              <div className="mb-6">
                <h4 className="text-white font-semibold mb-2 text-sm">Key Features:</h4>
                <div className="flex flex-wrap gap-1">
                  {domain.features.map(feature => (
                    <span 
                      key={feature}
                      className="text-xs bg-white/10 text-white/80 px-2 py-1 rounded"
                    >
                      {feature}
                    </span>
                  ))}
                </div>
              </div>

              {/* Actions */}
              <div className="space-y-2">
                <ConnectKitButton.Custom>
                  {({ isConnected, show }) => (
                    <button
                      onClick={show}
                      className="w-full glass-button text-white py-3 font-semibold group-hover:bg-white/20 transition-all ai-glow"
                    >
                      {isConnected ? 'Register Domain' : 'Connect to Register'}
                    </button>
                  )}
                </ConnectKitButton.Custom>
                <button className="w-full glass-button text-white py-2 text-sm hover:bg-white/15 transition-all">
                  View Details
                </button>
              </div>
            </motion.div>
          ))}
        </div>

        {/* No Results */}
        {filteredDomains.length === 0 && (
          <div className="text-center py-20">
            <div className="glass-panel p-12 max-w-md mx-auto">
              <WaveIcon className="w-16 h-16 text-water-cyan-400 mx-auto mb-4" />
              <h3 className="text-xl font-semibold text-white mb-2">No domains found</h3>
              <p className="text-white/70">Try adjusting your search criteria</p>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}